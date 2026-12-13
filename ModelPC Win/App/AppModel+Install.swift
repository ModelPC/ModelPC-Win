import Foundation
import AppKit

/// Bir kurulum dosyasının (setup.exe / .msi) kurulup sonucunun listeye eklenmesi.
@MainActor
final class InstallSession: ObservableObject, Identifiable {
    enum Phase: Equatable {
        case preparing
        case running
        case scanning
        case choosing
        case failed(String)
    }

    let id = UUID()
    let installerURL: URL
    let environmentID: UUID

    @Published var phase: Phase = .preparing
    @Published var candidates: [InstallScanner.Candidate] = []
    @Published var selected: Set<String> = []

    var startedAt = Date()
    var before: Set<String> = []
    private var doneContinuation: CheckedContinuation<Void, Never>?

    init(installerURL: URL, environmentID: UUID) {
        self.installerURL = installerURL
        self.environmentID = environmentID
    }

    var installerName: String { installerURL.lastPathComponent }

    /// Kurulumun bitmesini ya da kullanıcının "Kurulum bitti" demesini bekler.
    func waitUntilDone(_ work: Task<Void, Never>) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.doneContinuation = continuation
            Task { @MainActor in
                await work.value
                self.resumeIfWaiting()
            }
        }
    }

    /// Kurulum programı son ekranda takılı kaldıysa veya kurulan programı kendiliğinden açtıysa.
    func continueManually() { resumeIfWaiting() }

    private func resumeIfWaiting() {
        guard let continuation = doneContinuation else { return }
        doneContinuation = nil
        continuation.resume()
    }
}

extension AppModel {
    func startInstall(_ installer: URL) {
        if let problem = SystemInfo.diskSpaceProblem(needed: 5 * SystemInfo.gigabyte, for: "Program kurmak") {
            alert = AlertItem(title: "Diskte yer kalmadı", message: problem)
            return
        }
        let env = WinEnvironment()
        environments[env.id] = env
        save()
        let session = InstallSession(installerURL: installer, environmentID: env.id)
        sheet = .install(session)
        Task { await self.runInstall(session) }
    }

    private func runInstall(_ session: InstallSession) async {
        do {
            session.phase = .preparing
            try await ensureEnvironment(session.environmentID)
            guard let env = environments[session.environmentID] else { return }

            session.before = await Task.detached(priority: .userInitiated) { InstallScanner.snapshot(of: env) }.value
            session.startedAt = Date()
            session.phase = .running

            let installer = session.installerURL
            DriveMap.removeBroadDrives(in: env)
            try DriveMap.grantAccess(to: installer, in: env)
            let installerPath = AppPaths.windowsPath(for: installer, environment: env)
            let arguments: [String] = installer.pathExtension.lowercased() == "msi"
                ? ["msiexec", "/i", installerPath]
                : [installerPath]
            let engine = WineEngine.standard
            let log = AppPaths.logs.appendingPathComponent("kurulum-\(env.id.uuidString).log")
            try? FileManager.default.removeItem(at: log)

            let work = Task<Void, Never> {
                _ = try? await engine.run(arguments, in: env, logFile: log,
                                          currentDirectory: installer.deletingLastPathComponent())
                // Inno Setup gibi kurucular asıl işi alt süreçte yapar; hepsinin bitmesini bekle.
                await engine.waitUntilIdle(env)
            }
            await session.waitUntilDone(work)
            guard sheetSessionIsActive(session) else { return }

            session.phase = .scanning
            let before = session.before
            let since = session.startedAt
            let candidates = await Task.detached(priority: .userInitiated) {
                InstallScanner.candidates(in: env, before: before, since: since)
            }.value
            session.candidates = candidates

            var preselected = Set(candidates.filter { $0.fromShortcut && !$0.isLikelyHelper }.map(\.id))
            if preselected.isEmpty, let first = candidates.first(where: { !$0.isLikelyHelper }) {
                preselected = [first.id]
            }
            session.selected = preselected
            session.phase = .choosing
        } catch {
            session.phase = .failed(error.localizedDescription)
        }
    }

    private func sheetSessionIsActive(_ session: InstallSession) -> Bool {
        if case .install(let active) = sheet, active.id == session.id { return true }
        return false
    }

    /// Seçilen programları listeye ekler. Hepsi kurulumun yapıldığı aynı Windows alanını paylaşır.
    func finishInstall(_ session: InstallSession) {
        let chosen = session.candidates.filter { session.selected.contains($0.id) }
        guard !chosen.isEmpty else { return }
        var lastID: UUID?
        for candidate in chosen {
            let program = WinProgram(name: candidate.name, executablePath: candidate.url.path,
                                     environmentID: session.environmentID)
            programs.append(program)
            extractIcon(for: program)
            lastID = program.id
        }
        selection = lastID
        save()
        sheet = nil

        // Steam kurulumdan sonra kendiliğinden açılır, ama bu ilk pencere siyah kalır (gerekli ayarlar yok).
        // Kurulum alanındaki süreçleri kapatıp Steam'i ModelPC Win üzerinden düzgün yeniden başlat.
        if let steam = programs.last(where: { $0.environmentID == session.environmentID && SteamSupport.isSteam($0.executableURL) }),
           let env = environments[session.environmentID] {
            Task {
                await WineEngine.standard.killAll(env)
                self.run(steam.id)
            }
        }
    }

    /// Kurulan programı listede bulunamadıysa C: sürücüsünden elle seçtirir.
    func chooseInstalledProgramManually(_ session: InstallSession) {
        guard let env = environments[session.environmentID] else { return }
        let panel = NSOpenPanel()
        panel.title = "Kurulan programı seçin"
        panel.prompt = "Ekle"
        panel.directoryURL = env.driveC.appendingPathComponent("Program Files", isDirectory: true)
        panel.allowedContentTypes = Self.windowsTypes
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where url.pathExtension.lowercased() == "exe" {
            if !session.candidates.contains(where: { $0.url == url }) {
                session.candidates.insert(InstallScanner.Candidate(url: url, name: IconExtractor.displayName(for: url),
                                                                   fromShortcut: false, size: 0, isLikelyHelper: false), at: 0)
            }
            session.selected.insert(url.path)
        }
        if session.phase != .choosing { session.phase = .choosing }
    }

    /// Kurulumdan vazgeçer; oluşturulan Windows alanını tamamen siler.
    func cancelInstall(_ session: InstallSession) {
        sheet = nil
        session.continueManually()
        let id = session.environmentID
        guard !programs.contains(where: { $0.environmentID == id }),
              let env = environments.removeValue(forKey: id) else { return }
        save()
        Task { await EnvironmentService.delete(env) }
    }
}
