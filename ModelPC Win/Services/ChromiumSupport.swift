import Foundation

/// Electron / Chromium tabanlı Windows programları (VS Code, Claude, Discord, Slack…) için ayarlar.
///
/// Bu programlar sayfayı ayrı bir GPU sürecinde çizip ana sürecin penceresine basar; Wine'ın macOS
/// sürücüsü bunu desteklemediği için pencere boş (beyaz veya siyah) kalır. Ayrıca Wine'da Chromium'un
/// OpenGL/D3D11 yolu açılamaz. Çözüm: çizimi ana süreçte (`--in-process-gpu`) ve Chromium'un kendi
/// yazılımsal GPU'su SwiftShader ile yapmak. Electron, Chromium seçeneklerini komut satırından doğrudan
/// kabul ettiği için (Steam'in aksine) sarmalayıcı gerekmez.
enum ChromiumSupport {
    static let launchArguments = ["--in-process-gpu", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"]

    /// Programın klasöründe Electron/Chromium dosyaları var mı?
    static func isChromiumApp(_ executable: URL) -> Bool {
        let dir = executable.deletingLastPathComponent()
        let fm = FileManager.default
        let markers = ["v8_context_snapshot.bin", "resources/app.asar", "chrome_100_percent.pak"]
        // Bazı Electron programları (VS Code) dosyaları sürüm adlı bir alt klasörde tutar.
        let candidates = [dir] + ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        return candidates.contains { folder in
            markers.contains { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
        }
    }
}
