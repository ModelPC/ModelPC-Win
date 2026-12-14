import Foundation

/// İndirilen Wine kurulumunun yerini ve nasıl çalıştırılacağını bilir.
/// Kaynak ve sürüm: README.md → "Wine sürümü ve kaynağı".
enum WineDistribution {
    /// Kullanıcıya gösterilen sürüm.
    static let displayVersion = "11.0"
    /// Gcenx/macOS_Wine_builds deposundaki sürüm etiketi.
    static let buildTag = "11.0_1"
    /// Wine 11.0 (kararlı), Gcenx'in macOS için derlediği Intel (x86_64) yapısı.
    /// Apple Silicon'da Rosetta 2 ile çalışır. Wine Mono 10.4.1, Wine Gecko 2.47.4 ve MoltenVK içerir.
    static let archive = RemoteFile(
        "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-osx64.tar.xz",
        fileName: "wine-stable-11.0_1-osx64.tar.xz",
        sha256: "b50dc50ec7f41d58b115a6b685d4d1315ba3c797bd3aa0f49213f2703cb82388",
        size: 185_303_032)

    static var markerURL: URL { AppPaths.root.appendingPathComponent("wine-build.txt") }
}

struct WineEngine: Sendable {
    let root: URL

    static var standard: WineEngine { WineEngine(root: AppPaths.wine) }
    static var d3dMetal: WineEngine { WineEngine(root: AppPaths.wineD3DMetal) }
    static var dxmt: WineEngine { WineEngine(root: AppPaths.wineDXMT) }

    var bin: URL { root.appendingPathComponent("bin", isDirectory: true) }

    /// Wine 9 ve sonrası tek bir `wine` yükleyicisi kullanır (32/64 bit birlikte).
    /// Eski yapılarla uyumluluk için `wine64` varsa onu tercih eder.
    var wine: URL {
        let wine64 = bin.appendingPathComponent("wine64")
        if FileManager.default.isExecutableFile(atPath: wine64.path) { return wine64 }
        return bin.appendingPathComponent("wine")
    }

    var wineserver: URL { bin.appendingPathComponent("wineserver") }

    var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: wine.path)
            && FileManager.default.isExecutableFile(atPath: wineserver.path)
    }

    /// Wine için temiz bir ortam değişkeni kümesi. Xcode'dan çalıştırılırken eklenen
    /// DYLD_* gibi değişkenlerin Wine'a geçmemesi için yalnızca gerekli olanlar aktarılır.
    func environment(for env: WinEnvironment?, dllOverrides: [String] = [], extra: [String: String] = [:]) -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var result: [String: String] = [:]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "SHELL"] {
            if let value = inherited[key] { result[key] = value }
        }
        result["PATH"] = "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin"
        result["DYLD_FALLBACK_LIBRARY_PATH"] = "\(root.appendingPathComponent("lib").path):/usr/lib"
        result["WINEDEBUG"] = "fixme-all"
        // MoltenVK her açılışta yüzlerce satırlık bilgi döker; günlükte yalnızca hataları tut.
        result["MVK_CONFIG_LOG_LEVEL"] = "1"
        result["LANG"] = Self.unixLocale
        result["LC_ALL"] = Self.unixLocale
        // winemenubuilder: Wine'ın Mac'te kendi kısayollarını ve dosya ilişkilendirmelerini oluşturmasını engeller.
        result["WINEDLLOVERRIDES"] = (["winemenubuilder.exe=d"] + dllOverrides).joined(separator: ";")
        if let env { result["WINEPREFIX"] = env.prefixURL.path }
        for (key, value) in extra { result[key] = value }
        return result
    }

    /// macOS dil/bölge ayarından Windows programlarının kullanacağı yerel ayarı türetir (ör. tr_TR.UTF-8).
    static var unixLocale: String {
        let preferred = Locale.preferredLanguages.first ?? "en-US"
        let parts = preferred.split(separator: "-").map(String.init)
        let language = parts.first?.lowercased() ?? "en"
        let defaults = ["tr": "TR", "en": "US", "de": "DE", "fr": "FR", "es": "ES", "it": "IT", "nl": "NL",
                        "ru": "RU", "ja": "JP", "ko": "KR", "zh": "CN", "pt": "BR", "pl": "PL", "ar": "SA"]
        let region = parts.dropFirst().first(where: { $0.count == 2 })?.uppercased() ?? defaults[language] ?? "US"
        return "\(language)_\(region).UTF-8"
    }

    /// `wine <argümanlar>` komutunu çalıştırır ve bitmesini bekler.
    @discardableResult
    func run(_ arguments: [String], in env: WinEnvironment, logFile: URL? = nil,
             dllOverrides: [String] = [], extra: [String: String] = [:],
             currentDirectory: URL? = nil) async throws -> ProcessOutput {
        do {
            return try await ProcessRunner.run(
                wine, arguments: arguments,
                environment: environment(for: env, dllOverrides: dllOverrides, extra: extra),
                currentDirectory: currentDirectory, logFile: logFile)
        } catch {
            throw Self.friendlyLaunchError(error)
        }
    }

    /// Bu ortamdaki tüm Windows süreçleri kapanana kadar bekler.
    func waitUntilIdle(_ env: WinEnvironment) async {
        _ = try? await ProcessRunner.run(wineserver, arguments: ["-w"], environment: environment(for: env))
    }

    /// Bu ortamdaki tüm Windows süreçlerini sonlandırır.
    func killAll(_ env: WinEnvironment) async {
        _ = try? await ProcessRunner.run(wineserver, arguments: ["-k"], environment: environment(for: env))
    }

    func versionString() async -> String? {
        guard let result = try? await ProcessRunner.run(wine, arguments: ["--version"], environment: environment(for: nil)),
              result.status == 0 else { return nil }
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "Bad CPU type" (Rosetta yok) gibi başlatma hatalarını anlaşılır Türkçeye çevirir.
    static func friendlyLaunchError(_ error: Error) -> Error {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EBADARCH) {
            return AppError("Rosetta 2 kurulu olmadığı için Windows programları çalıştırılamıyor. Uygulamayı yeniden başlatıp kurulum sihirbazından Rosetta 2'yi kurun.")
        }
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileNoSuchFileError {
            return AppError("Windows uyumluluk motoru bulunamadı. Uygulamayı yeniden başlatıp kurulum sihirbazını tamamlayın.")
        }
        return error
    }
}
