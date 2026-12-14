import Foundation

/// Steam'in macOS'taki Wine'da düzgün görünmesi için gereken ayarlar.
///
/// Steam'in arayüzü (steamwebhelper.exe, Chromium) sayfayı ayrı bir GPU sürecinde çizip ana sürecin
/// penceresine basar. Wine'ın macOS sürücüsü bir sürecin başka bir sürecin penceresine çizmesini
/// desteklemediği için pencere siyah kalır. Çözüm, Chromium'u `--in-process-gpu` ile başlatmaktır;
/// Steam bu seçeneği iletmediği için steamwebhelper.exe'nin önüne küçük bir sarmalayıcı konur.
/// Sarmalayıcının kaynağı: Support/SteamWebHelperWrapper (wrapper.c + minilink.py), SHA-256 \(SUM)….
enum SteamSupport {
    /// Steam'in her açılışta eklenmesi gereken seçenekler. Dosya doğrulaması kapatılır;
    /// yoksa Steam sarmalayıcıyı "bozuk dosya" sayıp orijinaliyle değiştirir.
    static let launchArguments = ["-noverifyfiles", "-norepairfiles", "-cef-disable-gpu", "-cef-disable-gpu-compositing"]

    /// Steam'in oyunların içine yerleştirdiği oyun içi arayüz (Shift+Tab). Rosetta altında 32 bit oyunları
    /// daha pencere açılmadan sonsuz bir hata döngüsüne sokuyor; kapatılınca oyunlar açılıyor.
    static let disabledLibraries = "gameoverlayrenderer,gameoverlayrenderer64=d"

    static func isSteam(_ executable: URL) -> Bool {
        executable.lastPathComponent.lowercased() == "steam.exe"
    }

    /// Sarmalayıcıyı yerleştirir (Steam güncellenip orijinali geri koyduysa yeniden).
    /// Steam'in tarayıcısı henüz indirilmediyse (ilk açılış) false döner.
    @discardableResult
    static func prepare(steamExecutable: URL) -> Bool {
        let fm = FileManager.default
        let dir = steamExecutable.deletingLastPathComponent()
            .appendingPathComponent("bin/cef/cef.win64", isDirectory: true)
        let helper = dir.appendingPathComponent("steamwebhelper.exe")
        let real = dir.appendingPathComponent("steamwebhelper.real.exe")
        guard let current = try? Data(contentsOf: helper) else { return false }
        if current == wrapper { return fm.fileExists(atPath: real.path) }
        do {
            // helper şu an Steam'in kendi (yeni) dosyası: onu .real.exe olarak sakla.
            if fm.fileExists(atPath: real.path) { try fm.removeItem(at: real) }
            try fm.moveItem(at: helper, to: real)
            try wrapper.write(to: helper)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
            return true
        } catch {
            // Yarım kalan değişikliği geri al ki Steam en azından açılabilsin.
            if !fm.fileExists(atPath: helper.path), fm.fileExists(atPath: real.path) {
                try? fm.moveItem(at: real, to: helper)
            }
            return false
        }
    }

    /// steamwebhelper.exe sarmalayıcısı (2 KB, PE32+ x86-64).
    static let wrapper = Data(base64Encoded: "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")!
}
