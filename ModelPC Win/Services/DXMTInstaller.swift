import Foundation

/// DXMT: DirectX 10/11'i doğrudan Metal'e çeviren açık kaynaklı katman (3Shain/dxmt).
///
/// DXMT, Wine'ın kendi DirectX dosyalarının yerine geçer; diğer programlar etkilenmesin diye Wine'ın ayrı bir
/// kopyasına kurulur (`Wine-DXMT`). Resmî Wine, DXMT'nin çizim yüzeyi için istediği işlevleri dışarıya açmadığından
/// uygulamayla gelen küçük köprü kitaplığı da yüklenir. Kaynak ve açıklama: Support/DXMT.
enum DXMTInstaller {
    static let archive = RemoteFile(
        "https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz",
        fileName: "dxmt-v0.81.tar.gz",
        sha256: "476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3",
        size: 35_092_578)

    /// Köprünün denendiği Wine yapısı (köprü, Wine'ın iç yapısına bağlıdır).
    private static let supportedBuild = "11.0_1"
    private static let libraries = ["d3d11.dll", "dxgi.dll", "d3d10core.dll", "winemetal.dll"]

    private static var lib: URL { AppPaths.wineDXMT.appendingPathComponent("lib", isDirectory: true) }
    private static var bridge: URL { lib.appendingPathComponent("modelpc-dxmt.dylib") }
    private static var bundledBridge: URL? { Bundle.main.url(forResource: "DXMTKopru-x86_64", withExtension: "bin") }

    static var isInstalled: Bool {
        WineEngine.dxmt.isInstalled
            && FileManager.default.fileExists(atPath: lib.appendingPathComponent("wine/x86_64-unix/winemetal.so").path)
    }

    // MARK: Kurulum

    static func install(status: @escaping AddOnInstaller.Status) async throws {
        guard SystemInfo.supportsDXMT else {
            throw AppError("DXMT yalnızca Apple Silicon Mac'lerde ve macOS 15 veya sonrasında kullanılabilir.")
        }
        guard WineInstaller.isInstalled, WineDistribution.buildTag == supportedBuild else {
            throw AppError("Önce Windows uyumluluk motorunun kurulması gerekiyor.")
        }
        status("DXMT indiriliyor…", 0)
        let file = try await Downloader.fetch(archive) { received, total in
            status("DXMT indiriliyor… \(received.readableSize)", total > 0 ? Double(received) / Double(total) : nil)
        }
        status("DXMT kuruluyor…", nil)
        try await install(archive: file)
    }

    private static func install(archive file: URL) async throws {
        let fm = FileManager.default
        // Yarım kalan kurulum kullanılmasın diye önce geçici klasörde hazırla, sonra tek adımda yerine taşı.
        let staging = AppPaths.root.appendingPathComponent(".dxmt-\(UUID().uuidString)", isDirectory: true)
        let files = staging.appendingPathComponent("dosyalar", isDirectory: true)
        let wine = staging.appendingPathComponent("wine", isDirectory: true)
        try fm.createDirectory(at: files, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let tar = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/tar"),
                                              arguments: ["-xzf", file.path, "-C", files.path, "--strip-components", "1"])
        guard tar.status == 0 else { throw AppError("DXMT arşivi açılamadı.") }

        // APFS'de bu kopya bir klondur; ek disk alanı neredeyse kaplamaz.
        try fm.copyItem(at: AppPaths.wine, to: wine)
        let wanted = ["x86_64-windows", "i386-windows"].flatMap { folder in libraries.map { "\(folder)/\($0)" } }
            + ["x86_64-unix/winemetal.so"]
        for path in wanted {
            let source = files.appendingPathComponent(path)
            guard fm.fileExists(atPath: source.path) else { throw AppError("DXMT arşivinde beklenen dosyalar bulunamadı.") }
            let target = wine.appendingPathComponent("lib/wine/\(path)")
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.copyItem(at: source, to: target)
        }
        _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/xattr"),
                                         arguments: ["-dr", "com.apple.quarantine", wine.path])
        if fm.fileExists(atPath: AppPaths.wineDXMT.path) { try fm.removeItem(at: AppPaths.wineDXMT) }
        try fm.moveItem(at: wine, to: AppPaths.wineDXMT)
        guard isInstalled else { throw AppError("DXMT kurulamadı.") }
    }

    static func remove() {
        try? FileManager.default.removeItem(at: AppPaths.wineDXMT)
    }

    // MARK: Çalıştırma

    /// Wine'ın bu dosyaların kendi (DXMT) sürümünü kullanmasını sağlar; alanda DXVK kurulu olsa bile.
    static let dllOverrides = "dxgi,d3d10core,d3d11,winemetal=b"

    static var environment: [String: String] {
        ["DYLD_INSERT_LIBRARIES": bridge.path, "DXMT_LOG_PATH": "none", "DXMT_LOG_LEVEL": "error"]
    }

    /// Program başlamadan önce köprüyü güncel tutar ve `winemetal.dll`'i Windows alanına koyar
    /// (Wine, alanda izi olmayan yerleşik kitaplıkları yüklemez).
    static func prepare(_ env: WinEnvironment) throws {
        guard let bundledBridge else { throw AppError("Uygulamanın DXMT dosyası eksik. Uygulamayı yeniden yükleyin.") }
        try copyIfChanged(bundledBridge, to: bridge)
        let windows = env.driveC.appendingPathComponent("windows", isDirectory: true)
        for (folder, destination) in [("x86_64-windows", "system32"), ("i386-windows", "syswow64")] {
            let directory = windows.appendingPathComponent(destination, isDirectory: true)
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            try copyIfChanged(lib.appendingPathComponent("wine/\(folder)/winemetal.dll"),
                              to: directory.appendingPathComponent("winemetal.dll"))
        }
    }

    /// Değişim tek adımdadır; çalışan programlar eski dosyayı kullanmayı sürdürür.
    private static func copyIfChanged(_ source: URL, to target: URL) throws {
        guard !FileManager.default.contentsEqual(atPath: source.path, andPath: target.path) else { return }
        try Data(contentsOf: source).write(to: target, options: .atomic)
    }
}
