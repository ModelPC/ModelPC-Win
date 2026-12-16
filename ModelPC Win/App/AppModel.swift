import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

enum RunState: Equatable {
    case preparing
    case running
    case stopping
}

struct AddOnJob: Equatable {
    var title: String
    var message: String
    var fraction: Double?
}

enum ActiveSheet: Identifiable {
    case settings(UUID)
    case log(UUID)
    case install(InstallSession)
    case store
    /// DirectX 12 (D3DMetal) ekleme adımları; Steam'den geldiyse Steam programının kimliği.
    case directX12(UUID?)

    var id: String {
        switch self {
        case .store: return "store"
        case .directX12: return "directx12"
        case .settings(let id): return "settings-\(id)"
        case .log(let id): return "log-\(id)"
        case .install(let session): return "install-\(session.id)"
        }
    }
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var programID: UUID?
    var offersLog = false
    var offersDirectX12 = false

    /// - Parameter system: oyunun klasöründe bulunan koruma; oyunun çalışmadığı zaten biliniyorsa nil.
    static func blockedByAntiCheat(game: String, system: String?, steamID: UUID) -> AlertItem {
        let advice = "Bu tür korumalar Windows çekirdeğine sürücü yükler; macOS'ta bu mümkün değildir. Ayarları değiştirmek sorunu çözmez. Korumayı atlatmaya çalışmayın, hesabınız kalıcı olarak yasaklanabilir.\n\nOyunu bir Windows bilgisayarda ya da destekliyorsa bir bulut oyun hizmetinde oynayabilirsiniz."
        if let system {
            return AlertItem(title: "“\(game)” açılamadı",
                             message: "Oyun art arda çöktü. Klasöründe \(system) hile koruması var; en olası neden bu.\n\n" + advice,
                             programID: steamID, offersLog: true)
        }
        return AlertItem(title: "“\(game)” ModelPC Win'de çalışmaz",
                         message: "Bu oyunun hile koruması Wine altında çalışmıyor; oyun bu yüzden açılmadan kapanıyor.\n\n" + advice,
                         programID: steamID)
    }

    /// Yalnızca DirectX 12 ile çalışan bir Steam oyunu açılırken çöktüğünde gösterilir.
    static func needsDirectX12(game: String, steamID: UUID) -> AlertItem {
        let reason = "Bu oyun yalnızca DirectX 12 ile çalışır. ModelPC Win'in şu anki grafik ayarı oyunun istediği DirectX 12 düzeyini sağlayamıyor; bu yüzden oyun açılırken kapanıyor."
        return AlertItem(title: "“\(game)” DirectX 12 istiyor",
                         message: SystemInfo.supportsD3DMetal
                             ? reason + "\n\nApple'ın D3DMetal bileşenini ekleyip deneyebilirsiniz. Bu destek deneyseldir; oyunun açılacağı garanti değildir."
                             : reason + "\n\nGereken D3DMetal bileşeni yalnızca Apple Silicon ve macOS 14 veya sonrasında çalıştığı için bu Mac'te bir çözümü yok.",
                         programID: steamID, offersDirectX12: SystemInfo.supportsD3DMetal)
    }
}

enum AppWindowTarget: Equatable {
    case main
    case desktop
}

/// Uygulamanın tüm durumunu tutan merkezi model.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // Kalıcı veriler
    @Published var programs: [WinProgram] = []
    @Published var environments: [UUID: WinEnvironment] = [:]
    /// Bağımsız Wine Sanal Masaüstü penceresi için kullanılan ortak Windows alanı.
    @Published var desktopEnvironmentID: UUID?

    // Çalışma anı durumu
    @Published var setupComplete: Bool
    @Published var runStates: [UUID: RunState] = [:]
    /// Açık bağımsız Wine Sanal Masaüstü oturumları (ortam kimliği → durum).
    @Published var activeWineDesktops: [UUID: RunState] = [:]
    @Published var preparingEnvironments: Set<UUID> = []
    @Published var addOnJobs: [UUID: AddOnJob] = [:]
    @Published var d3dMetalJob: String?
    @Published var d3dMetalInstalled: Bool
    @Published var dxmtJob: AddOnJob?
    @Published var dxmtInstalled: Bool
    @Published var icons: [UUID: NSImage] = [:]
    @Published var dockedPrograms: Set<UUID> = []
    /// Ana ekrandaki program çubuğuna sabitlenen programlar (soldan sağa).
    @Published var barPrograms: [UUID] = []

    // Arayüz
    @Published var selection: UUID?
    @Published private var modalWindow: AppWindowTarget = .main
    /// Sayfaların ve soruların açılacağı pencere.
    var activeWindow: AppWindowTarget {
        get { modalWindow }
        set {
            // Açık bir sayfa veya soru varken pencere değişirse sayfa öbür pencerede baştan açılır ve yazılanlar kaybolur.
            // Sayfanın penceresi görünmüyorsa taşınmasına izin ver; yoksa hiç görünmezdi.
            guard newValue != modalWindow, !(hasOpenModal && isWindowVisible(modalWindow)) else { return }
            modalWindow = newValue
        }
    }
    @Published var openDesktopRequest = 0
    @Published var sheet: ActiveSheet? {
        // Kurulum sürerken başka bir pencere (Ayarlar, Günlük) açılırsa kurulum yarıda kalır; kurulum penceresini koru.
        didSet {
            guard let old = oldValue, let new = sheet, new.id != old.id else { return }
            switch (old, new) {
            case (.install, _): sheet = old
            // Kaydedilmemiş ayarlar, öbür pencereden açılan bir sayfayla kaybolmasın.
            case (.settings, .settings), (.settings, .log), (.settings, .store): sheet = old
            default: return
            }
            focusWindow(activeWindow)
        }
    }
    @Published var alert: AlertItem? {
        // Tüm pencereler kapalıyken (ör. program Dock'tan açıldıysa) uyarı görünsün diye ana pencereyi aç.
        didSet {
            if alert != nil && !isAnyAppWindowVisible {
                activeWindow = .main
                showMainWindow()
            }
        }
    }
    @Published var installerChoice: URL?
    @Published var removalCandidate: WinProgram?

    var processes: [UUID: Process] = [:]
    var stopRequested: Set<UUID> = []
    var wineDesktopProcesses: [UUID: Process] = [:]
    var wineDesktopStopRequested: Set<UUID> = []
    /// Kendini güncelledikten sonra yeniden başlarken çöken programlar (ör. Steam) için yapılan otomatik yeniden başlatmalar.
    var updateRestarts: Set<UUID> = []
    /// Mağazadan süren indirmeler (mağaza programı kimliği → durum).
    @Published var storeJobs: [String: StoreJob] = [:]
    /// Windows alanları yeni konumuna taşınırken ilerleme (nil: taşıma yok).
    @Published var storageMove: StoreJob?
    var storeTasks: [String: Task<Void, Never>] = [:]
    var environmentTasks: [UUID: Task<Void, Error>] = [:]
    private var pendingURLs: [URL] = []
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        // Kapanmış bir sürecin girdisine yazmak SIGPIPE ile tüm uygulamayı kapatmasın.
        signal(SIGPIPE, SIG_IGN)
        AppPreferences.registerDefaults()
        AppPaths.createBaseFolders()
        setupComplete = WineInstaller.isInstalled && Rosetta.isInstalled()
        d3dMetalInstalled = D3DMetalInstaller.isInstalled
        dxmtInstalled = DXMTInstaller.isInstalled
        load()
        reloadIcons()
        refreshDockState()
        // @Published değişmeden önce yayın yapar; bu yüzden yeni değer doğrudan iletilir.
        Publishers.CombineLatest($runStates.map(\.count), $activeWineDesktops.map(\.count))
            .map(+)
            .removeDuplicates()
            .sink { [weak self] count in self?.updateDockBadge(runningCount: count) }
            .store(in: &cancellables)
    }

    // MARK: - Kalıcılık

    private struct LibraryFile: Codable {
        var version = 1
        var programs: [WinProgram]
        var environments: [WinEnvironment]
        /// Program çubuğu sırası. Eski kayıt dosyalarında yoktur.
        var bar: [UUID]?
        /// Bağımsız Wine Sanal Masaüstü penceresi için oluşturulan Windows alanı. Eski kayıt dosyalarında yoktur.
        var desktopEnvironmentID: UUID?
    }

    private func load() {
        guard let data = try? Data(contentsOf: AppPaths.libraryFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file: LibraryFile
        do {
            file = try decoder.decode(LibraryFile.self, from: data)
        } catch {
            // Okunamayan listeyi boş sanıp üzerine yazmak tüm programları kaybettirir: önce yedekle.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = AppPaths.root.appendingPathComponent("library-okunamadi-\(stamp).json")
            try? FileManager.default.copyItem(at: AppPaths.libraryFile, to: backup)
            alert = AlertItem(title: "Program listesi okunamadı",
                              message: "Kayıtlı program listeniz açılamadı. Eski liste silinmedi, şu dosyaya yedeklendi:\n\(backup.path)\n\nWindows alanlarınız ve kurulu programlarınız diskte duruyor.")
            return
        }
        programs = file.programs
        environments = Dictionary(uniqueKeysWithValues: file.environments.map { ($0.id, $0) })
        let known = Set(programs.map(\.id))
        barPrograms = (file.bar ?? []).filter(known.contains)
        if let deskID = file.desktopEnvironmentID, environments[deskID] != nil {
            desktopEnvironmentID = deskID
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let file = LibraryFile(programs: programs, environments: Array(environments.values),
                               bar: barPrograms, desktopEnvironmentID: desktopEnvironmentID)
        if let data = try? encoder.encode(file) {
            try? data.write(to: AppPaths.libraryFile, options: .atomic)
        }
    }

    // MARK: - Yardımcılar

    func program(_ id: UUID) -> WinProgram? { programs.first { $0.id == id } }

    func environment(for program: WinProgram) -> WinEnvironment? { environments[program.environmentID] }

    func updateProgram(_ id: UUID, _ change: (inout WinProgram) -> Void) {
        guard let index = programs.firstIndex(where: { $0.id == id }) else { return }
        let oldName = programs[index].name
        change(&programs[index])
        save()
        if programs[index].name != oldName { refreshLauncher(id) }
    }

    func isRunning(_ id: UUID) -> Bool { runStates[id] != nil }

    var selectedProgram: WinProgram? { selection.flatMap(program) }

    func programsSharingEnvironment(with program: WinProgram) -> [WinProgram] {
        programs.filter { $0.environmentID == program.environmentID && $0.id != program.id }
    }

    func showError(_ title: String, _ error: Error, programID: UUID? = nil, offersLog: Bool = false) {
        if error is CancellationError { return }
        alert = AlertItem(title: title, message: error.localizedDescription, programID: programID, offersLog: offersLog)
    }

    // MARK: - Simgeler

    func reloadIcons() {
        var result: [UUID: NSImage] = [:]
        for program in programs {
            if let image = NSImage(contentsOf: program.iconURL) { result[program.id] = image }
        }
        icons = result
    }

    func extractIcon(for program: WinProgram) {
        let id = program.id
        let executable = program.executableURL
        let destination = program.iconURL
        Task.detached(priority: .utility) {
            guard IconExtractor.extractIcon(from: executable, to: destination) else { return }
            await MainActor.run {
                if let image = NSImage(contentsOf: destination) { AppModel.shared.icons[id] = image }
            }
        }
    }

    // MARK: - Kurulum sihirbazı

    func finishSetup() {
        setupComplete = WineInstaller.isInstalled && Rosetta.isInstalled()
        d3dMetalInstalled = D3DMetalInstaller.isInstalled
        dxmtInstalled = DXMTInstaller.isInstalled
        if setupComplete, !pendingURLs.isEmpty {
            let urls = pendingURLs
            pendingURLs = []
            handleIncoming(urls: urls)
        }
    }

    // MARK: - Program ekleme

    /// Finder'dan "Birlikte aç", sürükle-bırak veya "Program Ekle" ile gelen dosyalar.
    func handleIncoming(urls: [URL]) {
        guard setupComplete else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        var rejected: [String] = []
        for url in urls {
            switch url.pathExtension.lowercased() {
            case "msi":
                startInstall(url)
            case "exe":
                if let existing = programs.first(where: { $0.executablePath == url.path }) {
                    selection = existing.id
                } else if AppPreferences.detectInstallers && Self.looksLikeInstaller(url) {
                    installerChoice = url
                } else {
                    addProgram(url)
                }
            default:
                rejected.append(url.lastPathComponent)
            }
        }
        if !rejected.isEmpty {
            alert = AlertItem(title: "Bu dosya eklenemiyor",
                              message: "Yalnızca Windows programları (.exe) ve Windows kurulum paketleri (.msi) eklenebilir.\n\n\(rejected.joined(separator: ", "))")
        }
    }

    /// Dosya adı veya içindeki kurulum aracı imzalarına bakarak kurulum dosyası olup olmadığını tahmin eder.
    static func looksLikeInstaller(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        if ["setup", "install", "kurulum", "installer"].contains(where: name.contains) { return true }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        let window = data.prefix(4 * 1024 * 1024)
        let signatures = ["Inno Setup", "Nullsoft.NSIS", "NullsoftInst", "InstallShield", ".wixburn", "WiX Toolset"]
        return signatures.contains { window.range(of: Data($0.utf8)) != nil }
    }

    func addProgram(_ url: URL) {
        let env = WinEnvironment()
        environments[env.id] = env
        let program = WinProgram(name: IconExtractor.displayName(for: url), executablePath: url.path, environmentID: env.id)
        programs.append(program)
        selection = program.id
        save()
        extractIcon(for: program)
        // Windows alanını şimdiden hazırla ki ilk çalıştırma hızlı olsun.
        Task { try? await self.ensureEnvironment(env.id) }
    }

    func presentAddPanel() {
        let panel = NSOpenPanel()
        panel.title = "Windows programı seçin"
        panel.prompt = "Ekle"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Self.windowsTypes
        if panel.runModal() == .OK { handleIncoming(urls: panel.urls) }
    }

    func presentInstallPanel() {
        let panel = NSOpenPanel()
        panel.title = "Kurulum dosyasını seçin (setup.exe veya .msi)"
        panel.prompt = "Kur"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Self.windowsTypes
        if panel.runModal() == .OK, let url = panel.url {
            guard setupComplete else { pendingURLs.append(url); return }
            startInstall(url)
        }
    }

    static var windowsTypes: [UTType] {
        [UTType("com.microsoft.windows-executable"), UTType("com.microsoft.msi-installer"),
         UTType(filenameExtension: "exe"), UTType(filenameExtension: "msi")].compactMap { $0 }
    }

    // MARK: - Windows alanı

    /// Ortam yoksa oluşturur. Aynı ortam için aynı anda birden fazla istek gelirse tek iş yapılır.
    func ensureEnvironment(_ id: UUID) async throws {
        guard let env = environments[id] else {
            throw AppError("Programın Windows alanı bulunamadı. Programı kaldırıp yeniden ekleyin.")
        }
        // Alanlar harici diskteyse ve disk takılı değilse, alanı yeniden oluşturmak yerine dur.
        guard StorageLocation.isAvailable else { throw AppError(StorageLocation.unavailableMessage) }
        guard storageMove == nil else { throw AppError("Windows alanları şu an yeni konumuna taşınıyor. Taşıma bitince tekrar deneyin.") }
        let systemReg = env.prefixURL.appendingPathComponent("system.reg").path
        if env.isReady && FileManager.default.fileExists(atPath: systemReg) {
            // Eski sürümlerin oluşturduğu alanlarda da Mac'in tamamını gösteren Z: sürücüsünü kaldır.
            DriveMap.removeBroadDrives(in: env)
            return
        }
        if let running = environmentTasks[id] {
            try await running.value
            return
        }
        let task = Task<Void, Error> { try await EnvironmentService.create(env) }
        environmentTasks[id] = task
        preparingEnvironments.insert(id)
        defer {
            environmentTasks[id] = nil
            preparingEnvironments.remove(id)
        }
        try await task.value
        environments[id]?.isReady = true
        environments[id]?.appliedSignature = nil
        save()
    }

    /// "C: sürücüsü"nü Finder'da açar.
    func revealDriveC(_ programID: UUID) {
        guard let program = program(programID), let env = environment(for: program) else { return }
        Task {
            do {
                try await ensureEnvironment(env.id)
                NSWorkspace.shared.open(env.driveC)
            } catch {
                showError("C: sürücüsü açılamadı", error)
            }
        }
    }

    // MARK: - Kaldırma

    func remove(_ programID: UUID) {
        guard let program = program(programID) else { return }
        Task {
            if isRunning(programID) {
                await stopAndWait(programID)
            }
            // Alan silinecekse önce o alandaki sanal masaüstünü kapat; kapanmadan dosyalarını silme.
            let sharedEnvironment = desktopEnvironmentID == program.environmentID
                || programs.contains { $0.id != programID && $0.environmentID == program.environmentID }
            if !sharedEnvironment, await !stopAndWaitWineDesktop(program.environmentID) {
                alert = AlertItem(title: "“\(program.name)” kaldırılamadı",
                                  message: "Programın Wine Sanal Masaüstü kapatılamadı. Masaüstünü kapatıp yeniden deneyin.")
                return
            }
            removeFromDock(programID)
            programs.removeAll { $0.id == programID }
            barPrograms.removeAll { $0 == programID }
            icons[programID] = nil
            if selection == programID { selection = nil }
            try? FileManager.default.removeItem(at: program.iconURL)
            try? FileManager.default.removeItem(at: program.logURL)

            let stillUsed = programs.contains { $0.environmentID == program.environmentID }
                || desktopEnvironmentID == program.environmentID
            if !stillUsed, let env = environments.removeValue(forKey: program.environmentID) {
                save()
                await EnvironmentService.delete(env)
            } else {
                save()
            }
        }
    }
}
