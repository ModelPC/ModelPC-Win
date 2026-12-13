import Foundation

/// Mağazadaki programların kategorisi.
enum StoreCategory: String, CaseIterable, Identifiable {
    case games, tools, media, internet, developer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .games: return "Oyun"
        case .tools: return "Araçlar"
        case .media: return "Medya"
        case .internet: return "İnternet ve Güvenlik"
        case .developer: return "Geliştirici"
        }
    }
}

/// Mağazada listelenen ücretsiz bir Windows programı.
struct StoreApp: Identifiable, Hashable {
    /// Kurulum dosyasının nereden indirileceği. Her seferinde en yeni sürüm bulunur.
    enum Source: Hashable {
        /// Her zaman en yeni sürümü veren sabit adres.
        case fixed(String, fileName: String)
        /// GitHub'daki en son sürümün, adı `pattern` ile eşleşen dosyası.
        case github(repo: String, pattern: String)
        /// Bir indirme klasörü sayfasındaki, adı `pattern` ile eşleşen en yeni dosya.
        case index(String, pattern: String)
        /// Uygulamanın kendisi indiremez (ör. tarayıcı doğrulaması ister): resmi indirme sayfası tarayıcıda açılır,
        /// indirilen kurulum dosyası ModelPC Win'e sürüklenir.
        case webPage(String, hint: String)
        /// Wine'da çalışmıyor: kurulmaz, nedeni ve Mac'teki seçenekler gösterilir.
        case unavailable(String)
        /// Steam oyunu: ModelPC Win'deki Steam'de kurulum (ücretsiz) veya mağaza (ücretli) sayfası açılır.
        case steamGame(appID: Int, free: Bool)
    }

    let id: String
    let name: String
    let publisher: String
    let summary: String
    let category: StoreCategory
    let symbol: String
    let source: Source
    /// Bu Mac'te ModelPC Win ile baştan sona denendi.
    var verified = false
    /// Kurulum programı yerine zip arşivi indirilir; arşiv yeni bir Windows alanına açılır ve bu dosya listeye eklenir.
    var archiveExecutable: String? = nil

    var isInstallable: Bool {
        switch source {
        case .webPage, .unavailable, .steamGame: return false
        default: return true
        }
    }
}

enum StoreCatalog {
    static let apps: [StoreApp] = [
        StoreApp(id: "steam", name: "Steam", publisher: "Valve",
                 summary: "Oyun mağazası ve kitaplığı. Oyunlarınızı indirip oynayın.",
                 category: .games, symbol: "gamecontroller.fill",
                 source: .fixed("https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe", fileName: "SteamSetup.exe"),
                 verified: true),
        StoreApp(id: "cs2", name: "Counter-Strike 2", publisher: "Valve",
                 summary: "Dünyanın en çok oynanan takım tabanlı nişancı oyunu. Ücretsiz. DirectX 11 ister; Apple Silicon'da Grafik ayarını D3DMetal yapın.",
                 category: .games, symbol: "scope",
                 source: .steamGame(appID: 730, free: true)),
        StoreApp(id: "tf2", name: "Team Fortress 2", publisher: "Valve",
                 summary: "Renkli, sınıf tabanlı çok oyunculu nişancı. Ücretsiz. Eski (DirectX 9) motoru Wine'da iyi çalışır.",
                 category: .games, symbol: "flame.fill",
                 source: .steamGame(appID: 440, free: true)),
        StoreApp(id: "warframe", name: "Warframe", publisher: "Digital Extremes",
                 summary: "Ortak oynanan bilimkurgu aksiyon oyunu. Ücretsiz. DirectX 11/12 ister; D3DMetal önerilir.",
                 category: .games, symbol: "sparkle",
                 source: .steamGame(appID: 230410, free: true)),
        StoreApp(id: "hl2", name: "Half-Life 2", publisher: "Valve",
                 summary: "Efsanevi bilimkurgu nişancı oyunu. Ücretli. DirectX 9; Wine'da iyi çalışır.",
                 category: .games, symbol: "atom",
                 source: .steamGame(appID: 220, free: false)),
        StoreApp(id: "portal2", name: "Portal 2", publisher: "Valve",
                 summary: "Portallarla bulmaca çözülen ödüllü oyun; ortak oynanabilir. Ücretli. DirectX 9.",
                 category: .games, symbol: "circle.dashed",
                 source: .steamGame(appID: 620, free: false)),
        StoreApp(id: "l4d2", name: "Left 4 Dead 2", publisher: "Valve",
                 summary: "Dört kişilik ortak zombi hayatta kalma oyunu. Ücretli. DirectX 9.",
                 category: .games, symbol: "person.3.fill",
                 source: .steamGame(appID: 550, free: false)),
        StoreApp(id: "amongus", name: "Among Us", publisher: "Innersloth",
                 summary: "Hainı bulmaya çalışılan çok oyunculu parti oyunu. Ücretli.",
                 category: .games, symbol: "person.fill.questionmark",
                 source: .steamGame(appID: 945360, free: false)),
        StoreApp(id: "skyrim", name: "Skyrim Special Edition", publisher: "Bethesda",
                 summary: "Açık dünya fantastik rol yapma oyunu. Ücretli. DirectX 11; D3DMetal önerilir.",
                 category: .games, symbol: "mountain.2.fill",
                 source: .steamGame(appID: 489830, free: false)),
        StoreApp(id: "fallout4", name: "Fallout 4", publisher: "Bethesda",
                 summary: "Kıyamet sonrası açık dünya rol yapma oyunu. Ücretli. DirectX 11; D3DMetal önerilir.",
                 category: .games, symbol: "shield.lefthalf.filled",
                 source: .steamGame(appID: 377160, free: false)),
        StoreApp(id: "witcher3", name: "The Witcher 3", publisher: "CD PROJEKT RED",
                 summary: "Ödüllü açık dünya rol yapma oyunu. Ücretli. DirectX 11/12; D3DMetal önerilir.",
                 category: .games, symbol: "bolt.shield.fill",
                 source: .steamGame(appID: 292030, free: false)),
        StoreApp(id: "osu", name: "osu!", publisher: "ppy",
                 summary: "Ücretsiz ritim oyunu. Kurulum yaklaşık 190 MB indirir.",
                 category: .games, symbol: "circle.circle.fill",
                 source: .github(repo: "ppy/osu", pattern: #"^install\.exe$"#)),
        StoreApp(id: "7zip", name: "7-Zip", publisher: "Igor Pavlov",
                 summary: "ZIP, RAR, 7z ve daha birçok arşivi açar ve oluşturur.",
                 category: .tools, symbol: "doc.zipper",
                 source: .github(repo: "ip7z/7zip", pattern: #"^7z\d+-x64\.exe$"#),
                 verified: true),
        StoreApp(id: "notepadpp", name: "Notepad++", publisher: "Don Ho",
                 summary: "Hızlı, sekmeli metin ve kod düzenleyici.",
                 category: .tools, symbol: "doc.text.fill",
                 source: .github(repo: "notepad-plus-plus/notepad-plus-plus", pattern: #"^npp\.[\d.]+\.Installer\.x64\.exe$"#)),
        StoreApp(id: "winmerge", name: "WinMerge", publisher: "WinMerge",
                 summary: "Dosya ve klasörleri karşılaştırıp farkları birleştirir.",
                 category: .tools, symbol: "arrow.left.arrow.right.square.fill",
                 source: .github(repo: "WinMerge/winmerge", pattern: #"^WinMerge-[\d.]+-x64-Setup\.exe$"#)),
        StoreApp(id: "notepad3", name: "Notepad3", publisher: "Rizonesoft",
                 summary: "Hafif, hızlı Windows Not Defteri yerine geçen metin düzenleyici.",
                 category: .tools, symbol: "note.text",
                 source: .github(repo: "rizonesoft/Notepad3", pattern: #"^Notepad3_[\d.]+_x64_Setup\.exe$"#)),
        StoreApp(id: "peazip", name: "PeaZip", publisher: "Giorgio Tani",
                 summary: "200'den fazla arşiv biçimini açan ve şifreleyen arşivleyici.",
                 category: .tools, symbol: "archivebox.fill",
                 source: .github(repo: "peazip/PeaZip", pattern: #"^peazip-[\d.]+\.WIN64\.exe$"#)),
        StoreApp(id: "vscode", name: "Visual Studio Code", publisher: "Microsoft",
                 summary: "Kod düzenleyici. Kurulumsuz (zip) sürümü kurulur; yaklaşık 400 MB indirir, 1,1 GB yer kaplar.",
                 category: .developer, symbol: "chevron.left.forwardslash.chevron.right",
                 source: .fixed("https://update.code.visualstudio.com/latest/win32-x64-archive/stable", fileName: "vscode-win32-x64.zip"),
                 verified: true, archiveExecutable: "Code.exe"),
        StoreApp(id: "visualstudio", name: "Visual Studio", publisher: "Microsoft",
                 summary: "Windows için tam geliştirme ortamı (C#, C++, .NET). Wine'da çalışmıyor.",
                 category: .developer, symbol: "hammer.fill",
                 source: .unavailable("Visual Studio'nun kurulum programı ve .NET/WPF tabanlı arayüzü Wine'da çalışmıyor; bu, Wine'ın bilinen bir sınırı. Microsoft da Visual Studio for Mac'i 2024'te kaldırdı.\n\nMac'te kullanabileceğiniz seçenekler:\n• Visual Studio Code + C# Dev Kit eklentisi (ücretsiz, Mac'in kendi sürümü veya bu mağazadaki Windows sürümü)\n• JetBrains Rider (C#/.NET, kişisel kullanım için ücretsiz)\n• Windows'u sanal makinede çalıştırmak (Parallels Desktop, UTM)")),
        StoreApp(id: "heidisql", name: "HeidiSQL", publisher: "Ansgar Becker",
                 summary: "MySQL, MariaDB, PostgreSQL ve SQL Server veritabanlarını yönetir.",
                 category: .developer, symbol: "cylinder.split.1x2.fill",
                 source: .github(repo: "HeidiSQL/HeidiSQL", pattern: #"^HeidiSQL_[\d.]+_Setup\.exe$"#)),
        StoreApp(id: "sumatrapdf", name: "SumatraPDF", publisher: "Krzysztof Kowalczyk",
                 summary: "Hızlı PDF, EPUB ve çizgi roman (CBZ) okuyucu.",
                 category: .tools, symbol: "book.pages.fill",
                 source: .index("https://www.sumatrapdfreader.org/download-free-pdf-viewer",
                                pattern: #"/dl/rel/[\d.]+/SumatraPDF-[\d.]+-64-install\.exe"#)),
        StoreApp(id: "everything", name: "Everything", publisher: "voidtools",
                 summary: "Diskteki dosyaları adlarıyla anında bulan arama aracı.",
                 category: .tools, symbol: "magnifyingglass",
                 source: .index("https://www.voidtools.com/downloads/", pattern: #"/Everything-[\d.]+\.x64-Setup\.exe"#)),
        StoreApp(id: "windirstat", name: "WinDirStat", publisher: "WinDirStat",
                 summary: "Diskte neyin ne kadar yer kapladığını renkli bir haritada gösterir.",
                 category: .tools, symbol: "square.grid.3x3.square",
                 source: .github(repo: "windirstat/windirstat", pattern: #"^WinDirStat-x64\.msi$"#)),
        StoreApp(id: "autohotkey", name: "AutoHotkey", publisher: "AutoHotkey",
                 summary: "Klavye kısayolları ve tekrarlayan işler için otomasyon betikleri.",
                 category: .tools, symbol: "keyboard.fill",
                 source: .fixed("https://www.autohotkey.com/download/ahk-v2.exe", fileName: "autohotkey-v2-setup.exe")),
        StoreApp(id: "devcpp", name: "Dev-C++", publisher: "Embarcadero",
                 summary: "GCC derleyicisiyle birlikte gelen, okullarda yaygın C/C++ geliştirme ortamı.",
                 category: .developer, symbol: "curlybraces",
                 source: .github(repo: "Embarcadero/Dev-Cpp", pattern: #"^Embarcadero_Dev-Cpp_[\d.]+_TDM-GCC_[\d.]+_Setup\.exe$"#)),
        StoreApp(id: "vlc", name: "VLC", publisher: "VideoLAN",
                 summary: "Neredeyse her video ve ses biçimini oynatır.",
                 category: .media, symbol: "play.rectangle.fill",
                 source: .index("https://download.videolan.org/pub/videolan/vlc/last/win64/", pattern: #"vlc-[\d.]+-win64\.exe"#)),
        StoreApp(id: "audacity", name: "Audacity", publisher: "Audacity",
                 summary: "Ses kaydı ve düzenleme programı.",
                 category: .media, symbol: "waveform",
                 source: .github(repo: "audacity/audacity", pattern: #"^audacity-win-[\d.]+-x86_64\.msi$"#)),
        StoreApp(id: "sharex", name: "ShareX", publisher: "ShareX",
                 summary: "Ekran görüntüsü ve ekran kaydı aracı.",
                 category: .media, symbol: "camera.viewfinder",
                 source: .github(repo: "ShareX/ShareX", pattern: #"^ShareX-[\d.]+-setup-x64\.exe$"#)),
        StoreApp(id: "mpchc", name: "MPC-HC", publisher: "clsid2",
                 summary: "Klasik, hafif Windows video oynatıcısı.",
                 category: .media, symbol: "film.fill",
                 source: .github(repo: "clsid2/mpc-hc", pattern: #"^MPC-HC\.[\d.]+\.x64\.exe$"#)),
        StoreApp(id: "imageglass", name: "ImageGlass", publisher: "Duong Dieu Phap",
                 summary: "Hızlı resim görüntüleyici; WebP, AVIF, HEIC ve RAW destekler.",
                 category: .media, symbol: "photo.fill",
                 source: .github(repo: "d2phap/ImageGlass", pattern: #"^ImageGlass_[\d.]+_win-x64\.msi$"#)),
        StoreApp(id: "greenshot", name: "Greenshot", publisher: "Greenshot",
                 summary: "Ekran görüntüsü alıp üzerine not ve ok ekleme aracı.",
                 category: .media, symbol: "camera.fill",
                 source: .github(repo: "greenshot/greenshot", pattern: #"^Greenshot-INSTALLER-[\d.]+-RELEASE\.exe$"#)),
        StoreApp(id: "potplayer", name: "PotPlayer", publisher: "Kakao",
                 summary: "Çok sayıda biçim ve altyazı destekleyen video oynatıcı.",
                 category: .media, symbol: "play.tv.fill",
                 source: .fixed("https://t1.daumcdn.net/potplayer/PotPlayer/Version/Latest/PotPlayerSetup64.exe", fileName: "PotPlayerSetup64.exe")),
        StoreApp(id: "foobar2000", name: "foobar2000", publisher: "Peter Pawłowski",
                 summary: "Hafif, özelleştirilebilir müzik çalar; FLAC ve kayıpsız biçimleri destekler.",
                 category: .media, symbol: "music.note",
                 source: .index("https://www.foobar2000.org/download", pattern: #"/downloads/foobar2000-x64_v[\d.]+\.exe"#)),
        StoreApp(id: "xnviewmp", name: "XnView MP", publisher: "XnSoft",
                 summary: "500'den fazla biçimi açan resim görüntüleyici ve toplu dönüştürücü.",
                 category: .media, symbol: "photo.stack.fill",
                 source: .fixed("https://download.xnview.com/XnViewMP-win-x64.exe", fileName: "XnViewMP-win-x64.exe")),
        StoreApp(id: "keepassxc", name: "KeePassXC", publisher: "KeePassXC",
                 summary: "Parolalarınızı şifreli bir kasada saklayan parola yöneticisi.",
                 category: .internet, symbol: "key.fill",
                 source: .github(repo: "keepassxreboot/keepassxc", pattern: #"^KeePassXC-[\d.]+-x64\.msi$"#)),
        StoreApp(id: "claude", name: "Claude", publisher: "Anthropic",
                 summary: "Anthropic'in yapay zekâ asistanı Claude'un Windows uygulaması.",
                 category: .internet, symbol: "sparkles",
                 source: .webPage("https://claude.ai/download",
                                  hint: "Claude'un indirme sayfası tarayıcı doğrulaması istediği için ModelPC Win dosyayı kendisi indiremez. Açılan sayfadan Windows sürümünü indirin, sonra indirilen “Claude-Setup” dosyasını ModelPC Win penceresine sürükleyin; kurulum kendiliğinden başlar.\n\nNot: Claude'un Mac için kendi uygulaması da aynı sayfada; Mac sürümü daha hızlı ve sorunsuz çalışır.")),
        StoreApp(id: "putty", name: "PuTTY", publisher: "Simon Tatham",
                 summary: "SSH ve Telnet istemcisi.",
                 category: .internet, symbol: "terminal.fill",
                 source: .index("https://the.earth.li/~sgtatham/putty/latest/w64/", pattern: #"putty-64bit-[\d.]+-installer\.msi"#)),
    ]
}

/// İndirilecek kurulum dosyasının bulunan adresi.
struct StoreDownload {
    let url: URL
    let fileName: String
    let version: String?
    let size: Int64?
}

/// Mağaza programlarının en yeni kurulum dosyasını bulur.
enum StoreResolver {
    static func resolve(_ app: StoreApp) async throws -> StoreDownload {
        switch app.source {
        case .fixed(let address, let fileName):
            guard let url = URL(string: address) else { throw AppError("İndirme adresi geçersiz.") }
            return StoreDownload(url: url, fileName: fileName, version: nil, size: nil)
        case .github(let repo, let pattern):
            return try await resolveGitHub(repo: repo, pattern: pattern, appName: app.name)
        case .webPage, .unavailable, .steamGame:
            throw AppError("\(app.name) mağazadan doğrudan kurulamıyor.")
        case .index(let address, let pattern):
            return try await resolveIndex(address: address, pattern: pattern, appName: app.name)
        }
    }

    private static func fetch(_ url: URL, accept: String? = nil) async throws -> (Data, URL) {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("ModelPC-Win", forHTTPHeaderField: "User-Agent")
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AppError("Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.")
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 403 || http.statusCode == 429 {
                throw AppError("İndirme sunucusu şu an çok fazla istek aldığı için yanıt vermiyor. Birkaç dakika sonra tekrar deneyin.")
            }
            throw AppError("Sunucu sürüm bilgisini vermedi (HTTP \(http.statusCode)).")
        }
        return (data, response.url ?? url)
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int64
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }

    private static func resolveGitHub(repo: String, pattern: String, appName: String) async throws -> StoreDownload {
        let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        let (data, _) = try await fetch(api, accept: "application/vnd.github+json")
        guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
            throw AppError("\(appName) için sürüm bilgisi okunamadı.")
        }
        let regex = try NSRegularExpression(pattern: pattern)
        guard let asset = release.assets.first(where: { regex.firstMatch(in: $0.name, range: NSRange($0.name.startIndex..., in: $0.name)) != nil }) else {
            throw AppError("\(appName)'in en son sürümünde Windows kurulum dosyası bulunamadı.")
        }
        return StoreDownload(url: asset.browser_download_url, fileName: asset.name,
                             version: versionNumber(in: release.tag_name), size: asset.size)
    }

    private static func resolveIndex(address: String, pattern: String, appName: String) async throws -> StoreDownload {
        guard let url = URL(string: address) else { throw AppError("İndirme adresi geçersiz.") }
        let (data, finalURL) = try await fetch(url)
        let html = String(decoding: data, as: UTF8.self)
        let regex = try NSRegularExpression(pattern: #"href="("# + pattern + #")""#)
        let names = regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap {
            Range($0.range(at: 1), in: html).map { String(html[$0]) }
        }
        guard let newest = names.max(by: { $0.localizedStandardCompare($1) == .orderedAscending }),
              let fileURL = URL(string: newest, relativeTo: finalURL)?.absoluteURL else {
            throw AppError("\(appName) için kurulum dosyası bulunamadı.")
        }
        // Bağlantı klasör yolu içerebilir (/dl/rel/3.6.1/…): yalnızca dosya adını kullan.
        let fileName = fileURL.lastPathComponent
        return StoreDownload(url: fileURL, fileName: fileName, version: versionNumber(in: fileName), size: nil)
    }

    /// "v1.2", "RELEASE_7.26.602.1", "Audacity-4.0.2", "2026.1117.0-lazer" → yalnızca sürüm numarası.
    static func versionNumber(in text: String) -> String? {
        text.range(of: #"\d+(\.\d+)+"#, options: .regularExpression).map { String(text[$0]) }
    }
}
