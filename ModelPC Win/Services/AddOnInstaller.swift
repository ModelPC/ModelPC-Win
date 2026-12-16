import Foundation

/// Ek bileşenlerin indirme kaynakları.
enum AddOnSources {
    // Microsoft'un "en son desteklenen Visual C++ 14 (2015–2022+) yeniden dağıtılabilir paketi" kalıcı bağlantıları.
    static let vcRedistX86 = RemoteFile("https://aka.ms/vc14/vc_redist.x86.exe", fileName: "vc_redist.x86.exe")
    static let vcRedistX64 = RemoteFile("https://aka.ms/vc14/vc_redist.x64.exe", fileName: "vc_redist.x64.exe")

    // Microsoft'un ".NET Masaüstü Çalışma Zamanı, kanalın en son yaması" kalıcı bağlantıları.
    static let dotNet8X64 = RemoteFile("https://aka.ms/dotnet/8.0/windowsdesktop-runtime-win-x64.exe",
                                       fileName: "windowsdesktop-runtime-8-win-x64.exe")
    static let dotNet8X86 = RemoteFile("https://aka.ms/dotnet/8.0/windowsdesktop-runtime-win-x86.exe",
                                       fileName: "windowsdesktop-runtime-8-win-x86.exe")
    static let dotNet10X64 = RemoteFile("https://aka.ms/dotnet/10.0/windowsdesktop-runtime-win-x64.exe",
                                        fileName: "windowsdesktop-runtime-10-win-x64.exe")
    static let dotNet10X86 = RemoteFile("https://aka.ms/dotnet/10.0/windowsdesktop-runtime-win-x86.exe",
                                        fileName: "windowsdesktop-runtime-10-win-x86.exe")

    // DXVK'nin macOS/MoltenVK için uyarlanmış sürümü (Gcenx/DXVK-macOS), sabit sürüm + SHA-256.
    static let dxvk = RemoteFile(
        "https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz",
        fileName: "dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz",
        sha256: "acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477",
        size: 2_793_443)
}

/// Bir ortama tek tıkla ek bileşen kurar.
enum AddOnInstaller {
    typealias Status = @Sendable (_ message: String, _ fraction: Double?) -> Void

    /// Windows kurulum programlarının "başarılı" sayılan çıkış kodları
    /// (0: tamam, 1638: zaten kurulu, 1641/3010: yeniden başlatma gerekli, 5100: daha yeni sürüm var).
    /// Wine, Windows çıkış kodunun yalnızca son 8 bitini döndürür.
    private static let successCodes: Set<Int32> = Set([0, 1638, 1641, 3010, 5100].map { Int32($0 & 0xff) })

    static func install(_ addOn: AddOn, in env: WinEnvironment, status: @escaping Status) async throws {
        switch addOn {
        case .visualCpp:
            let files = try await download([AddOnSources.vcRedistX86, AddOnSources.vcRedistX64], label: "Visual C++", status: status)
            status("Visual C++ kuruluyor…", nil)
            // Kurulan Microsoft kitaplıkları Wine'ın yerleşik kopyalarından önce kullanılsın.
            let dlls = ["concrt140", "msvcp140", "msvcp140_1", "msvcp140_2", "msvcp140_atomic_wait",
                        "msvcp140_codecvt_ids", "vcamp140", "vccorlib140", "vcomp140", "vcruntime140", "vcruntime140_1"]
            var registry = "REGEDIT4\n\n[HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]\n"
            for dll in dlls { registry += "\"\(dll)\"=\"native,builtin\"\n" }
            try await EnvironmentService.importRegistry(registry, into: env, name: "vcpp")
            try await runInstallers(files, arguments: ["/install", "/quiet", "/norestart"], in: env, name: "Visual C++")

        case .dotNet8:
            let files = try await download([AddOnSources.dotNet8X86, AddOnSources.dotNet8X64], label: ".NET 8", status: status)
            status(".NET 8 kuruluyor… (birkaç dakika sürebilir)", nil)
            try await runInstallers(files, arguments: ["/install", "/quiet", "/norestart"], in: env, name: ".NET 8")

        case .dotNet10:
            let files = try await download([AddOnSources.dotNet10X86, AddOnSources.dotNet10X64], label: ".NET 10", status: status)
            status(".NET 10 kuruluyor… (birkaç dakika sürebilir)", nil)
            try await runInstallers(files, arguments: ["/install", "/quiet", "/norestart"], in: env, name: ".NET 10")

        case .dxvk:
            let files = try await download([AddOnSources.dxvk], label: "DXVK", status: status)
            status("DXVK kuruluyor…", nil)
            try await installDXVK(archive: files[0], into: env)
        }
    }

    private static func download(_ files: [RemoteFile], label: String, status: @escaping Status) async throws -> [URL] {
        var result: [URL] = []
        for (index, file) in files.enumerated() {
            let part = files.count > 1 ? " (\(index + 1)/\(files.count))" : ""
            status("\(label) indiriliyor\(part)…", 0)
            let url = try await Downloader.fetch(file) { received, total in
                let fraction = total > 0 ? Double(received) / Double(total) : nil
                status("\(label) indiriliyor\(part)… \(received.readableSize)", fraction)
            }
            result.append(url)
        }
        return result
    }

    private static func runInstallers(_ files: [URL], arguments: [String], in env: WinEnvironment, name: String) async throws {
        let engine = WineEngine.standard
        for file in files {
            try DriveMap.grantAccess(to: file, in: env)
            let path = AppPaths.windowsPath(for: file, environment: env)
            let result = try await engine.run([path] + arguments, in: env, logFile: env.setupLogURL,
                                              currentDirectory: file.deletingLastPathComponent())
            if !successCodes.contains(result.status) {
                await engine.waitUntilIdle(env)
                throw AppError("\(name) kurulumu tamamlanamadı (kod \(result.status)). Ayrıntılar günlükte yer alır.")
            }
        }
        await engine.waitUntilIdle(env)
    }

    /// DXVK kitaplıklarını ortamın Windows klasörlerine kopyalar.
    /// Hangi programın DXVK kullanacağı, programın Grafik ayarıyla (başlatırken) belirlenir.
    private static func installDXVK(archive: URL, into env: WinEnvironment) async throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("modelpc-dxvk-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let tar = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/tar"),
                                              arguments: ["-xzf", archive.path, "-C", staging.path])
        guard tar.status == 0 else { throw AppError("DXVK arşivi açılamadı.") }

        guard let enumerator = fm.enumerator(at: staging, includingPropertiesForKeys: nil),
              let root = (enumerator.allObjects as? [URL])?.first(where: {
                  $0.lastPathComponent == "x64" && fm.fileExists(atPath: $0.appendingPathComponent("d3d11.dll").path)
              })?.deletingLastPathComponent() else {
            throw AppError("DXVK arşivinde beklenen dosyalar bulunamadı.")
        }

        let windows = env.driveC.appendingPathComponent("windows", isDirectory: true)
        let targets: [(String, URL)] = [
            ("x64", windows.appendingPathComponent("system32", isDirectory: true)),
            ("x32", windows.appendingPathComponent("syswow64", isDirectory: true)),
        ]
        for (folder, destination) in targets {
            let source = root.appendingPathComponent(folder, isDirectory: true)
            guard fm.fileExists(atPath: source.path), fm.fileExists(atPath: destination.path) else { continue }
            for dll in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            where dll.pathExtension.lowercased() == "dll" {
                let target = destination.appendingPathComponent(dll.lastPathComponent)
                try? fm.removeItem(at: target)
                try fm.copyItem(at: dll, to: target)
            }
        }
    }
}

/// Apple'ın Game Porting Toolkit'indeki D3DMetal'i Wine'a ekler.
/// Apple, D3DMetal'in yeniden dağıtılmasına izin vermediği için kullanıcı GPTK disk görüntüsünü
/// developer.apple.com adresinden kendisi indirir; ModelPC Win yalnızca içindeki dosyaları kopyalar.
enum D3DMetalInstaller {
    static var frameworkURL: URL {
        AppPaths.wineD3DMetal.appendingPathComponent("lib/external/D3DMetal.framework", isDirectory: true)
    }

    static var isInstalled: Bool {
        WineEngine.d3dMetal.isInstalled && FileManager.default.fileExists(atPath: frameworkURL.path)
    }

    static let downloadPage = URL(string: "https://developer.apple.com/download/all/?q=Evaluation%20environment%20for%20Windows%20games")!

    /// - Parameter source: GPTK .dmg dosyası veya bu disk görüntüsü açıldığında görünen klasör.
    static func importToolkit(from source: URL, allowNested: Bool = true, status: @escaping AddOnInstaller.Status) async throws {
        guard SystemInfo.supportsD3DMetal else {
            throw AppError("D3DMetal yalnızca Apple Silicon (M serisi) Mac'lerde ve macOS 14 veya sonrasında kullanılabilir.")
        }
        guard WineEngine.standard.isInstalled else {
            throw AppError("Önce Windows uyumluluk motorunun kurulması gerekiyor.")
        }

        var mountPoint: URL?
        var searchRoot = source
        if source.pathExtension.lowercased() == "dmg" {
            status("Disk görüntüsü açılıyor…", nil)
            let mount = FileManager.default.temporaryDirectory
                .appendingPathComponent("modelpc-gptk-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            var environment = ProcessInfo.processInfo.environment
            environment["PAGER"] = "/bin/cat"
            let attach = try await ProcessRunner.run(
                URL(fileURLWithPath: "/usr/bin/hdiutil"),
                arguments: ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, source.path],
                environment: environment, input: "Y\n")
            guard attach.status == 0 else {
                throw AppError("Disk görüntüsü açılamadı. DMG dosyasını Finder'da çift tıklayarak açın (lisansı kabul edin), ardından açılan diski burada seçin.")
            }
            mountPoint = mount
            searchRoot = mount
        }

        do {
            // "Game Porting Toolkit" paketinin içinde D3DMetal ayrı bir disk görüntüsünde durabilir.
            if findRedistLib(in: searchRoot) == nil, allowNested, let inner = nestedImage(in: searchRoot) {
                try await importToolkit(from: inner, allowNested: false, status: status)
            } else {
                try await copyToolkit(from: searchRoot, status: status)
            }
        } catch {
            if let mountPoint { await detach(mountPoint) }
            throw error
        }
        if let mountPoint { await detach(mountPoint) }
    }

    private static func copyToolkit(from searchRoot: URL, status: @escaping AddOnInstaller.Status) async throws {
        status("D3DMetal dosyaları aranıyor…", nil)
        guard let libFolder = findRedistLib(in: searchRoot) else {
            throw AppError("Seçilen konumda D3DMetal bulunamadı. Apple'ın “Game Porting Toolkit” (Evaluation environment for Windows games) disk görüntüsünü seçtiğinizden emin olun.")
        }

        let fm = FileManager.default
        status("Windows uyumluluk motorunun D3DMetal kopyası hazırlanıyor…", nil)
        if fm.fileExists(atPath: AppPaths.wineD3DMetal.path) { try fm.removeItem(at: AppPaths.wineD3DMetal) }
        // APFS'de bu kopya bir klondur; ek disk alanı neredeyse kaplamaz.
        try fm.copyItem(at: AppPaths.wine, to: AppPaths.wineD3DMetal)

        status("D3DMetal ekleniyor…", nil)
        let ditto = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"),
                                                arguments: [libFolder.path, AppPaths.wineD3DMetal.appendingPathComponent("lib").path])
        guard ditto.status == 0 else {
            try? fm.removeItem(at: AppPaths.wineD3DMetal)
            throw AppError("D3DMetal dosyaları kopyalanamadı.")
        }
        _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/xattr"),
                                         arguments: ["-dr", "com.apple.quarantine", AppPaths.wineD3DMetal.path])
        guard isInstalled else {
            throw AppError("D3DMetal eklenemedi.")
        }
    }

    private static func nestedImage(in root: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.pathExtension.lowercased() == "dmg" && $0.lastPathComponent.lowercased().contains("evaluation environment") }
    }

    /// GPTK içinde `…/redist/lib` klasörünü bulur (içinde `external/D3DMetal.framework` bulunan klasör).
    static func findRedistLib(in root: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        for case let url as URL in enumerator {
            if enumerator.level > 6 { enumerator.skipDescendants(); continue }
            if url.lastPathComponent == "D3DMetal.framework",
               url.deletingLastPathComponent().lastPathComponent == "external" {
                return url.deletingLastPathComponent().deletingLastPathComponent()
            }
        }
        return nil
    }

    private static func detach(_ mountPoint: URL) async {
        _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: ["detach", mountPoint.path, "-force"])
        try? FileManager.default.removeItem(at: mountPoint)
    }

    static func remove() {
        try? FileManager.default.removeItem(at: AppPaths.wineD3DMetal)
    }
}
