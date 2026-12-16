import Foundation

/// Steam'in oyun süreci günlüğünü (logs/gameprocess_log.txt) izler ve açılırken çöken oyunları bulur.
///
/// 32 bit oyunlar, Wine'ın 64 bit üzerinde 32 bit kod çalıştıran katmanında (WoW64) Rosetta ile
/// rastgele çökebiliyor: aynı oyun aynı ayarlarla bir denemede çöker, sonrakinde açılır. Bu yüzden
/// açılıştan hemen sonra çöken oyun birkaç kez yeniden başlatılır.
struct SteamGameMonitor {
    enum Event: Equatable {
        /// Oyunu yeniden başlat (kaçıncı deneme).
        case retry(appID: Int, attempt: Int)
        /// Deneme hakkı bitti; kullanıcıya bildir.
        case gaveUp(appID: Int)
        /// Yalnızca DirectX 12 ile çalışan oyun açılırken çöktü; yeniden başlatmak işe yaramaz.
        case needsDirectX12(appID: Int)
        /// Hile koruması yüzünden Wine'da hiç çalışmayan oyun kapandı; yeniden başlatmak işe yaramaz.
        case blockedByAntiCheat(appID: Int)
    }

    /// Hile koruması Wine'da başlamadığı için hiç açılmadığı görülen oyunlar. Çökme kodu vermeden,
    /// kendi hata penceresini gösterip 0 koduyla kapandıklarından çökme sayacına takılmazlar.
    static let antiCheatGames: Set<Int> = [
        578080, // PUBG: BATTLEGROUNDS ("Initialization error 1")
    ]

    /// Steam sayfasında en düşük gereksinimi "DirectX 12" olan popüler oyunlar. Wine'ın kendi DirectX 12'si
    /// (vkd3d + MoltenVK) macOS'ta yalnızca 11_0 özellik düzeyini verebildiğinden bunlar açılırken çöker.
    static let directX12Games: Set<Int> = [
        1091500, // Cyberpunk 2077
        1245620, // ELDEN RING
        1716740, // Starfield
        1293830, // Forza Horizon 4
        1551360, // Forza Horizon 5
        2246340, // Monster Hunter Wilds
        990080,  // Hogwarts Legacy
    ]

    /// Bu süreden sonraki çökmeler açılış sorunu sayılmaz; oyun kendiliğinden yeniden başlatılmaz.
    static let startupWindow: TimeInterval = 60
    static let maxRetries = 3
    /// Son çökmenin üzerinden bu kadar geçtiyse deneme sayacı baştan başlar.
    static let retryMemory: TimeInterval = 600

    /// Windows'un çökme kodları: erişim hatası, geçersiz komut, yığın taşması, geçersiz yığın çerçevesi…
    /// Normal kapanış (0), oyunun kendi hata kodları ve "Durdur" (1) bu aralıkta değildir.
    static func isCrash(_ exitCode: Int) -> Bool {
        let code = UInt32(truncatingIfNeeded: exitCode)
        // 0xC000013A: kullanıcı kapattı (Ctrl+C).
        return code & 0xF000_0000 == 0xC000_0000 && code != 0xC000_013A
    }

    private var started: [Int: (appID: Int, at: Date)] = [:]
    private var retries: [Int: (count: Int, at: Date)] = [:]

    /// Günlüğe eklenen satırları işler.
    /// - Parameter directX12Available: D3DMetal kullanılıyor; DirectX 12 oyunları da sıradan oyun gibi izlenir.
    mutating func process(_ text: String, directX12Available: Bool = false) -> [Event] {
        text.split(whereSeparator: \.isNewline).compactMap { handle(String($0), directX12Available: directX12Available) }
    }

    private mutating func handle(_ line: String, directX12Available: Bool) -> Event? {
        guard let date = Self.date(of: line) else { return nil }
        if let m = Self.match(#"AppID (\d+) adding PID (\d+) as a tracked process"#, line), let app = Int(m[0]), let pid = Int(m[1]) {
            started[pid] = (app, date)
            return nil
        }
        guard let m = Self.match(#"AppID (\d+) no longer tracking PID (\d+), exit code (-?\d+)"#, line),
              let app = Int(m[0]), let pid = Int(m[1]), let code = Int(m[2]),
              let start = started.removeValue(forKey: pid), start.appID == app else { return nil }
        // 1: kullanıcı Steam'den durdurdu.
        if Self.antiCheatGames.contains(app) { return code == 1 ? nil : .blockedByAntiCheat(appID: app) }
        let duration = date.timeIntervalSince(start.at)
        guard Self.isCrash(code), duration <= Self.startupWindow else {
            // Önyükleyiciler (ör. REDprelauncher) asıl oyundan önce 0 koduyla hemen kapanır; bu, oyunun
            // açıldığı anlamına gelmez. Sayaç sıfırlansaydı çöken oyun sonsuza dek yeniden başlatılırdı.
            if code != 0 || duration > Self.startupWindow { retries[app] = nil }
            return nil
        }
        if !directX12Available, Self.directX12Games.contains(app) {
            retries[app] = nil
            return .needsDirectX12(appID: app)
        }
        let previous = retries[app].flatMap { date.timeIntervalSince($0.at) <= Self.retryMemory ? $0.count : nil } ?? 0
        let attempt = previous + 1
        if attempt > Self.maxRetries {
            retries[app] = nil
            return .gaveUp(appID: app)
        }
        retries[app] = (attempt, date)
        return .retry(appID: app, attempt: attempt)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private static func date(of line: String) -> Date? {
        guard line.hasPrefix("["), line.count > 21 else { return nil }
        return formatter.date(from: String(line.dropFirst().prefix(19)))
    }

    private static func match(_ pattern: String, _ line: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: line).map { String(line[$0]) } }
    }

    // MARK: - Dosya

    static func logURL(steamExecutable: URL) -> URL {
        steamExecutable.deletingLastPathComponent().appendingPathComponent("logs/gameprocess_log.txt")
    }

    static func size(of url: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? UInt64) ?? 0
    }

    /// `offset`ten sonraki tam satırları okur ve yeni konumu döndürür. Dosya küçüldüyse (yenilendiyse) baştan okur.
    static func newLines(in url: URL, from offset: UInt64) -> (text: String, offset: UInt64) {
        let total = size(of: url)
        let start = total < offset ? 0 : offset
        guard total > start, let handle = try? FileHandle(forReadingFrom: url) else { return ("", start) }
        defer { try? handle.close() }
        try? handle.seek(toOffset: start)
        let data = (try? handle.readToEnd()) ?? Data()
        guard let end = data.lastIndex(of: UInt8(ascii: "\n")) else { return ("", start) }
        let complete = data[...end]
        return (String(decoding: complete, as: UTF8.self), start + UInt64(complete.count))
    }

    /// Oyunun adı (Steam kütüphanelerindeki appmanifest dosyasından).
    static func gameName(appID: Int, steamExecutable: URL, environment: WinEnvironment) -> String? {
        manifest(appID: appID, steamExecutable: steamExecutable, environment: environment)?.name
    }

    /// Oyunun klasöründeki hile koruma sisteminin adı (yoksa nil). Ağ diskinde yavaş olabilir; ana iş parçacığında çağırmayın.
    static func antiCheat(appID: Int, steamExecutable: URL, environment: WinEnvironment) -> String? {
        manifest(appID: appID, steamExecutable: steamExecutable, environment: environment)?.folder.flatMap(antiCheat(in:))
    }

    static func antiCheat(in folder: URL) -> String? {
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                         options: [.skipsHiddenFiles]) else { return nil }
        var visited = 0
        for case let url as URL in items {
            visited += 1
            if visited > 5000 { return nil }
            if items.level >= 4 { items.skipDescendants() }
            let name = url.lastPathComponent.lowercased()
            let system = name == "battleye" ? "BattlEye" : name.hasPrefix("easyanticheat") ? "Easy Anti-Cheat" : nil
            if let system, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return system }
        }
        return nil
    }

    private static func manifest(appID: Int, steamExecutable: URL, environment: WinEnvironment) -> (name: String, folder: URL?)? {
        let steam = steamExecutable.deletingLastPathComponent()
        var folders = [steam]
        if let list = try? String(contentsOf: steam.appendingPathComponent("steamapps/libraryfolders.vdf"), encoding: .utf8),
           let regex = try? NSRegularExpression(pattern: #""path"\s+"([^"]+)""#) {
            folders += regex.matches(in: list, range: NSRange(list.startIndex..., in: list)).compactMap { m in
                Range(m.range(at: 1), in: list).flatMap {
                    AppPaths.macURL(forWindowsPath: list[$0].replacingOccurrences(of: "\\\\", with: "\\"), environment: environment)
                }
            }
        }
        for folder in folders {
            let file = folder.appendingPathComponent("steamapps/appmanifest_\(appID).acf")
            if let text = try? String(contentsOf: file, encoding: .utf8), let m = match(#""name"\s+"([^"]+)""#, text) {
                let directory = match(#""installdir"\s+"([^"]+)""#, text)?.first
                return (m[0], directory.map { folder.appendingPathComponent("steamapps/common/\($0)", isDirectory: true) })
            }
        }
        return nil
    }
}
