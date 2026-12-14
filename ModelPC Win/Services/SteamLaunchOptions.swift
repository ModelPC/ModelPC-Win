import Foundation

/// Bazı oyunların çalışması için gereken Steam "Başlatma Seçenekleri".
///
/// Counter-Strike 2 varsayılan olarak DirectX 11 (özellik düzeyi 11.0) ister. Wine'ın DirectX çevirisi macOS'un
/// OpenGL 4.1'inde kaldığı için bunu sağlayamaz ve oyun "Failed to create DirectX 11 render device" deyip kapanır.
/// Oyunun kendi Vulkan çizicisi ise MoltenVK (Metal) üzerinde çalışır.
enum SteamLaunchOptions {
    /// Grafik çizicisiyle ilgili zorunlu seçenekler (D3DMetal seçiliyken eklenmez).
    static let rendererRequired: [Int: String] = [730: "-vulkan"]
    /// Çiziciden bağımsız zorunlu başlatma seçenekleri (örn. Cyberpunk 2077'de çöken REDlauncher'ı atlama).
    static let generalRequired: [Int: String] = [1091500: "--launcher-skip"]
    /// Geriye dönük uyumluluk için tüm varsayılan kurallar.
    static var required: [Int: String] { rendererRequired.merging(generalRequired) { _, new in new } }
    /// Kullanıcı çiziciyi kendisi seçtiyse dokunulmaz.
    private static let rendererOptions: Set<String> = ["-vulkan", "-dx11", "-dx12", "-dx9", "-gl"]

    /// Gereken seçenekleri her Steam hesabının ayar dosyasına ekler. Steam kapalıyken çağrılmalıdır:
    /// açıkken ayarları bellekte tutar ve kapanırken dosyanın üzerine yazar.
    static func apply(steamExecutable: URL, includeRenderer: Bool = true) {
        let fm = FileManager.default
        let userdata = steamExecutable.deletingLastPathComponent().appendingPathComponent("userdata", isDirectory: true)
        let activeRules = includeRenderer ? required : generalRequired
        for account in (try? fm.contentsOfDirectory(at: userdata, includingPropertiesForKeys: nil)) ?? [] {
            let file = account.appendingPathComponent("config/localconfig.vdf")
            guard let original = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var text = original
            for (appID, option) in activeRules.sorted(by: { $0.key < $1.key }) {
                if let changed = adding(option, appID: appID, to: text) { text = changed }
            }
            guard text != original else { continue }
            let backup = file.appendingPathExtension("modelpc-yedek")
            if !fm.fileExists(atPath: backup.path) { try? fm.copyItem(at: file, to: backup) }
            try? Data(text.utf8).write(to: file, options: .atomic)
        }
    }

    /// Seçeneği ekler; gerek yoksa veya dosya beklenen yapıda değilse nil döner.
    static func adding(_ option: String, appID: Int, to text: String) -> String? {
        guard let entries = VDF.entries(in: text) else { return nil }
        let apps = ["userlocalconfigstore", "software", "valve", "steam", "apps"]
        let app = apps + ["\(appID)"]
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        var result = text

        if let existing = entries.first(where: { $0.path == app + ["launchoptions"] }), let value = existing.value {
            let current = String(text[value])
            let words = current.lowercased().split(separator: " ").map(String.init)
            if rendererOptions.contains(option.lowercased()) {
                guard !words.contains(where: rendererOptions.contains) else { return nil }
            } else {
                guard !words.contains(option.lowercased()) else { return nil }
            }
            result.replaceSubrange(value, with: current.isEmpty ? option : "\(current) \(option)")
        } else if let block = entries.first(where: { $0.path == app && $0.blockStart != nil })?.blockStart {
            let tabs = String(repeating: "\t", count: app.count)
            result.insert(contentsOf: "\(newline)\(tabs)\"LaunchOptions\"\t\t\"\(option)\"", at: block)
        } else if let block = entries.first(where: { $0.path == apps && $0.blockStart != nil })?.blockStart {
            let tabs = String(repeating: "\t", count: apps.count)
            result.insert(contentsOf: "\(newline)\(tabs)\"\(appID)\"\(newline)\(tabs){\(newline)\(tabs)\t\"LaunchOptions\"\t\t\"\(option)\"\(newline)\(tabs)}", at: block)
        } else {
            return nil
        }

        // Yazmadan önce sonucun hâlâ geçerli olduğunu ve yalnızca istenen değerin değiştiğini doğrula.
        guard let after = VDF.entries(in: result),
              let added = after.first(where: { $0.path == app + ["launchoptions"] })?.value,
              result[added].hasSuffix(option) else { return nil }
        let ignored = Set([app, app + ["launchoptions"]])
        func others(_ list: [VDF.Entry], _ source: String) -> [String] {
            list.filter { !ignored.contains($0.path) }.map { $0.path.joined(separator: "/") + "=" + ($0.value.map { String(source[$0]) } ?? "{}") }
        }
        return others(entries, text) == others(after, result) ? result : nil
    }
}

/// Valve'ın anahtar-değer (VDF) biçimi: `"anahtar" "değer"` ve `"anahtar" { … }`.
enum VDF {
    struct Entry {
        /// Küçük harfli anahtarlar (VDF büyük/küçük harf ayırmaz).
        let path: [String]
        /// Değerin metindeki yeri (tırnaklar hariç); blok ise nil.
        let value: Range<String.Index>?
        /// Bloğun "{" işaretinden hemen sonrası; değer ise nil.
        let blockStart: String.Index?
    }

    /// Dosyadaki bütün girdiler; biçim bozuksa nil.
    static func entries(in text: String) -> [Entry]? {
        var result: [Entry] = []
        var path: [String] = []
        var key: String?
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if c == "\"" {
                let start = text.index(after: i)
                var end = start
                while end < text.endIndex, text[end] != "\"" {
                    if text[end] == "\\" { end = text.index(after: end) }
                    guard end < text.endIndex else { return nil }
                    end = text.index(after: end)
                }
                guard end < text.endIndex else { return nil }
                if let k = key {
                    result.append(Entry(path: path + [k], value: start..<end, blockStart: nil))
                    key = nil
                } else {
                    key = text[start..<end].lowercased()
                }
                i = text.index(after: end)
            } else if c == "{" {
                guard let k = key else { return nil }
                path.append(k)
                key = nil
                i = text.index(after: i)
                result.append(Entry(path: path, value: nil, blockStart: i))
            } else if c == "}" {
                guard key == nil, !path.isEmpty else { return nil }
                path.removeLast()
                i = text.index(after: i)
            } else if c.isWhitespace || c == "\0" {
                i = text.index(after: i)
            } else {
                return nil
            }
        }
        return path.isEmpty && key == nil ? result : nil
    }
}
