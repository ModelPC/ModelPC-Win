import Foundation

/// Wine'ın içindeki MoltenVK'yi (Vulkan → Metal) uygulamayla gelen düzeltilmiş sürümle değiştirir.
///
/// Wine 11.0'daki MoltenVK 1.4.1, boş tanımlayıcı kümesi bağlanınca çöküyor (KhronosGroup/MoltenVK #2828);
/// Counter-Strike 2 takım seçimi ekranında kapanıyor. Kaynak ve derleme adımları: Support/MoltenVK/README.md.
enum MoltenVKPatch {
    /// Düzeltmenin denendiği Wine yapısı. Başka bir yapının kendi MoltenVK'sine dokunulmaz.
    private static let supportedBuild = "11.0_1"

    static func apply() {
        guard WineDistribution.buildTag == supportedBuild, WineInstaller.isInstalled,
              let bundled = Bundle.main.url(forResource: "MoltenVK-x86_64", withExtension: "bin") else { return }
        for engine in [WineEngine.standard, WineEngine.dxmt] {
            install(bundled, into: engine.root.appendingPathComponent("lib", isDirectory: true))
        }
    }

    /// Dosya zaten aynıysa bir şey yapmaz. Değişim tek adımdadır; çalışan programlar eski dosyayı kullanmayı sürdürür.
    @discardableResult
    static func install(_ bundled: URL, into lib: URL) -> Bool {
        let fm = FileManager.default
        let target = lib.appendingPathComponent("libMoltenVK.dylib")
        guard fm.fileExists(atPath: target.path), !fm.contentsEqual(atPath: bundled.path, andPath: target.path) else { return false }
        let backup = lib.appendingPathComponent("libMoltenVK.dylib.orijinal")
        let staged = lib.appendingPathComponent(".libMoltenVK-\(UUID().uuidString)")
        do {
            if !fm.fileExists(atPath: backup.path) { try fm.copyItem(at: target, to: backup) }
            try fm.copyItem(at: bundled, to: staged)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staged.path)
            _ = try fm.replaceItemAt(target, withItemAt: staged)
            return true
        } catch {
            try? fm.removeItem(at: staged)
            return false
        }
    }
}
