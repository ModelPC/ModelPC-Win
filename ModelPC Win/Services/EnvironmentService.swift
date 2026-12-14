import Foundation

/// Her programın ayrı Windows alanını (Wine prefix) oluşturur, ayarlarını uygular ve siler.
enum EnvironmentService {
    /// Yeni bir Windows alanı oluşturur (`wineboot --init`). İlk seferde 30–90 saniye sürebilir.
    static func create(_ env: WinEnvironment) async throws {
        let fm = FileManager.default
        AppPaths.createBaseFolders()
        try fm.createDirectory(at: env.prefixURL, withIntermediateDirectories: true)
        let engine = WineEngine.standard
        let log = env.setupLogURL
        try? fm.removeItem(at: log)

        let result = try await engine.run(["wineboot", "--init"], in: env, logFile: log)
        await engine.waitUntilIdle(env)
        // Wine'ın Mac'in kök dizinine bağladığı Z: sürücüsünü kaldır (bkz. DriveMap).
        DriveMap.removeBroadDrives(in: env)

        let systemReg = env.prefixURL.appendingPathComponent("system.reg")
        guard result.status == 0, fm.fileExists(atPath: systemReg.path) else {
            throw AppError("Program için Windows alanı oluşturulamadı. Ayrıntılar günlükte yer alır.")
        }
    }

    /// Windows sürümü, Retina ve görüntü modunu ortamın kayıt defterine yazar.
    static func apply(_ settings: ProgramSettings, to env: WinEnvironment) async throws {
        let engine = WineEngine.standard
        let log = env.setupLogURL

        // Windows sürümü: winecfg hem Wine'ın bildirdiği sürümü hem de ilgili kayıt anahtarlarını günceller.
        try await engine.run(["winecfg", "-v", settings.windowsVersion.wineName], in: env, logFile: log)

        let dpi = settings.retinaMode ? 192 : 96
        let dpiHex = String(format: "%08x", dpi)
        let registry = """
        REGEDIT4

        [HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]
        "RetinaMode"="\(settings.retinaMode ? "y" : "n")"
        "CaptureDisplaysForFullscreen"="\(settings.displayMode == .fullscreen ? "y" : "n")"

        ; Çöken program hata penceresinde beklemesin: hemen kapansın, ayrıntı günlüğe yazılsın.
        [HKEY_CURRENT_USER\\Software\\Wine\\WineDbg]
        "ShowCrashDialog"=dword:00000000

        [HKEY_CURRENT_USER\\Control Panel\\Desktop]
        "LogPixels"=dword:\(dpiHex)

        [HKEY_CURRENT_CONFIG\\Software\\Fonts]
        "LogPixels"=dword:\(dpiHex)

        """
        try await importRegistry(registry, into: env, name: "ayarlar")
        await engine.waitUntilIdle(env)
    }

    /// REGEDIT4 biçimindeki metni ortamın kayıt defterine sessizce aktarır.
    static func importRegistry(_ content: String, into env: WinEnvironment, name: String) async throws {
        let fileURL = env.prefixURL.appendingPathComponent("modelpc-\(name).reg")
        let windowsText = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        try windowsText.write(to: fileURL, atomically: true, encoding: .utf8)
        let result = try await WineEngine.standard.run(
            ["regedit", "/S", AppPaths.windowsPath(for: fileURL, environment: env)],
            in: env, logFile: env.setupLogURL)
        if result.status != 0 {
            throw AppError("Ayarlar Windows alanına yazılamadı.")
        }
    }

    /// Ortamdaki tüm süreçleri kapatır ve klasörünü tamamen siler.
    static func delete(_ env: WinEnvironment) async {
        await WineEngine.standard.killAll(env)
        if D3DMetalInstaller.isInstalled { await WineEngine.d3dMetal.killAll(env) }
        try? FileManager.default.removeItem(at: env.prefixURL)
        try? FileManager.default.removeItem(at: env.setupLogURL)
        try? FileManager.default.removeItem(at: AppPaths.logs.appendingPathComponent("kurulum-\(env.id.uuidString).log"))
    }
}
