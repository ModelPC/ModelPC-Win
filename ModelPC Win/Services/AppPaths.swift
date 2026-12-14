import Foundation

/// Uygulamanın kullandığı tüm klasörler:
/// ~/Library/Application Support/ModelPC Win/
///   Wine/            → indirilen Wine (bin, lib, share)
///   Wine-D3DMetal/   → D3DMetal eklenmiş Wine kopyası (isteğe bağlı, APFS klonu)
///   Wine-DXMT/       → DXMT eklenmiş Wine kopyası (isteğe bağlı, APFS klonu)
///   Environments/    → her programın ayrı Windows alanı
///   Downloads/       → indirilen kurulum dosyaları (önbellek)
///   Logs/            → program çıktıları
///   Icons/           → .exe dosyalarından çıkarılan simgeler
///   library.json     → program listesi
enum AppPaths {
    static let folderName = "ModelPC Win"

    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    static var wine: URL { root.appendingPathComponent("Wine", isDirectory: true) }
    static var wineD3DMetal: URL { root.appendingPathComponent("Wine-D3DMetal", isDirectory: true) }
    static var wineDXMT: URL { root.appendingPathComponent("Wine-DXMT", isDirectory: true) }
    /// Windows alanları: varsayılan olarak burada, kullanıcı başka bir konum seçebilir (bkz. `StorageLocation`).
    static var environments: URL { StorageLocation.current }
    static var downloads: URL { root.appendingPathComponent("Downloads", isDirectory: true) }
    static var logs: URL { root.appendingPathComponent("Logs", isDirectory: true) }
    static var icons: URL { root.appendingPathComponent("Icons", isDirectory: true) }
    static var libraryFile: URL { root.appendingPathComponent("library.json") }

    static func createBaseFolders() {
        for url in [root, downloads, logs, icons] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        // Seçilen harici disk takılı değilse /Volumes altında boş bir klasör oluşturup oraya yazma.
        if StorageLocation.isAvailable {
            try? FileManager.default.createDirectory(at: environments, withIntermediateDirectories: true)
        }
    }

    /// Mac yolunu, Windows programlarının gördüğü yola çevirir.
    /// Ortamın içindeki dosyalar C: sürücüsünde, programın klasörü kendisine ayrılan sürücüde
    /// (bkz. `DriveMap`) görünür. Hiçbir sürücüye düşmeyen yollar Wine'ın `\\?\unix` biçimine çevrilir.
    static func windowsPath(for url: URL, environment: WinEnvironment) -> String {
        let path = DriveMap.normalize(url)
        let driveC = DriveMap.normalize(environment.driveC)
        var drives = DriveMap.drives(in: environment)
        drives.removeAll { $0.letter == "c" }
        drives.append((letter: "c", target: driveC))
        let match = drives
            .filter { path == $0.target || path.hasPrefix($0.target == "/" ? "/" : $0.target + "/") }
            .max { $0.target.count < $1.target.count }
        guard let match else { return "\\\\?\\unix" + path.replacingOccurrences(of: "/", with: "\\") }
        let rest = match.target == "/" ? String(path.dropFirst()) : String(path.dropFirst(match.target.count + 1))
        return match.letter.uppercased() + ":\\" + rest.replacingOccurrences(of: "/", with: "\\")
    }

    /// Windows yolunu (C:\… veya programa ayrılan sürücüdeki bir yol) Mac yoluna çevirir.
    static func macURL(forWindowsPath windowsPath: String, environment: WinEnvironment) -> URL? {
        let trimmed = windowsPath.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces))
        guard trimmed.count >= 3 else { return nil }
        let chars = Array(trimmed)
        guard chars[1] == ":" else { return nil }
        let drive = String(chars[0]).lowercased()
        let rest = String(trimmed.dropFirst(2)).replacingOccurrences(of: "\\", with: "/")
        let base: String
        if drive == "c" {
            base = DriveMap.normalize(environment.driveC)
        } else if let target = DriveMap.drives(in: environment).first(where: { $0.letter == drive })?.target {
            base = target
        } else {
            return nil
        }
        // "..\..\" ile sürücünün dışına çıkan yolları kabul etme.
        let url = URL(fileURLWithPath: base + rest).standardizedFileURL
        let path = DriveMap.normalize(url)
        guard path == base || path.hasPrefix(base == "/" ? "/" : base + "/") else { return nil }
        return url
    }
}

/// Windows alanının sürücü harfleri (`<alan>/dosdevices/<harf>:` sembolik bağları).
///
/// Wine varsayılan olarak Z: sürücüsünü Mac'in kök dizinine (/) bağlar; böylece her Windows programı
/// (ve Windows virüsleri) kullanıcının tüm dosyalarını, anahtarlarını ve tarayıcı verilerini görür.
/// ModelPC Win Z:'yi kaldırır ve her programa yalnızca kendi klasörünü ayrı bir sürücü olarak açar.
/// Masaüstü, Belgeler, İndirilenler, Müzik, Resimler ve Videolar Windows kullanıcı klasörleri
/// olarak erişilebilir kalır.
///
/// Not: Bu tam bir yalıtım değildir; Wine bir güvenlik sınırı sağlamaz. Bilerek yazılmış bir program
/// Mac dosyalarına yine ulaşabilir. Ancak sürücü harflerini tarayan sıradan Windows zararlılarını ve
/// yanlışlıkla tüm diski silen programları durdurur.
enum DriveMap {
    private static let assignable = Array("yxwvutsrqponmlkjihgfed").map(String.init)

    /// Karşılaştırma için tek biçimli yol: "..", "." çözülür; /private/tmp ↔ /tmp farkı giderilir.
    static func normalize(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        for prefix in ["/private/tmp", "/private/var", "/private/etc"] where path == prefix || path.hasPrefix(prefix + "/") {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    static func folder(of env: WinEnvironment) -> URL {
        env.prefixURL.appendingPathComponent("dosdevices", isDirectory: true)
    }

    /// Sürücü harfi → hedef klasör (Mac yolu).
    static func drives(in env: WinEnvironment) -> [(letter: String, target: String)] {
        let dir = folder(of: env)
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        return names.compactMap { name in
            guard name.count == 2, name.hasSuffix(":"),
                  let destination = try? fm.destinationOfSymbolicLink(atPath: dir.appendingPathComponent(name).path)
            else { return nil }
            let target = destination.hasPrefix("/")
                ? URL(fileURLWithPath: destination)
                : dir.appendingPathComponent(destination)
            return (String(name.prefix(1)).lowercased(), normalize(target))
        }
    }

    /// Mac'in kök dizinine veya ev klasörüne bağlı sürücüleri (Wine'ın Z:'si) kaldırır.
    static func removeBroadDrives(in env: WinEnvironment) {
        let dir = folder(of: env)
        let home = normalize(FileManager.default.homeDirectoryForCurrentUser)
        for drive in drives(in: env) where drive.target == "/" || drive.target == home {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(drive.letter):"))
        }
    }

    /// Klasörü bir sürücü harfine bağlar (zaten bağlıysa o harfi kullanır).
    static func map(_ folderURL: URL, in env: WinEnvironment) throws {
        let path = normalize(folderURL)
        let driveC = normalize(env.driveC)
        if path == driveC || path.hasPrefix(driveC + "/") { return }
        if drives(in: env).contains(where: { $0.target == path }) { return }

        let dir = folder(of: env)
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // "d::" gibi aygıt girdileri de harfi kullanır.
        let used = Set(((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).compactMap { $0.first.map { String($0).lowercased() } })
        guard let letter = assignable.first(where: { !used.contains($0) }) else {
            throw AppError("Bu programın Windows alanında boş sürücü harfi kalmadı.")
        }
        try fm.createSymbolicLink(atPath: dir.appendingPathComponent("\(letter):").path, withDestinationPath: path)
    }

    /// Windows programının çalışması için açılması gereken en dar klasör.
    /// Örn. ~/Downloads/Oyun/bin/oyun.exe → ~/Downloads/Oyun (programın kendi verileri üst klasörde olabilir).
    static func accessFolder(for file: URL) throws -> URL {
        let dirURL = file.deletingLastPathComponent()
        let dir = normalize(dirURL)
        let home = normalize(FileManager.default.homeDirectoryForCurrentUser)
        let appData = normalize(AppPaths.root)
        func inside(_ path: String, _ root: String) -> Bool { path == root || path.hasPrefix(root + "/") }

        // Ev klasörünü, diskin kökünü veya ev klasörünü içeren bir üst klasörü (/Users) asla açma.
        if dir == "/" || inside(home, dir) {
            throw AppError("Bu program doğrudan \(dir == home ? "ev klasörünüzde" : "“\(dir)” klasöründe") duruyor. Güvenliğiniz için bu klasörün tamamı Windows programlarına açılamaz. Programı kendi klasörüne (ör. İndirilenler ▸ Program Adı) taşıyıp yeniden ekleyin.")
        }
        let exact = URL(fileURLWithPath: dir, isDirectory: true)
        // Uygulamanın kendi indirdiği dosyalar (mağaza, ek bileşenler): yalnızca bulundukları klasör.
        if inside(dir, appData) { return exact }

        let base: String
        if inside(dir, home) {
            base = home
        } else if dir.hasPrefix("/Volumes/") {
            let parts = exact.pathComponents  // ["/", "Volumes", "<disk>", …]
            guard parts.count >= 3 else { return exact }
            base = "/Volumes/" + parts[2]
        } else {
            // Sistemin diğer yerleri (ör. /Applications/Program/…): yalnızca programın kendi klasörü.
            return exact
        }
        let relative = dir.dropFirst(base.count).split(separator: "/").map(String.init)
        // ~/Library altındaki klasörler hassas veriler barındırır: yalnızca programın kendi klasörü.
        if base == home && relative.first == "Library" { return exact }
        // Programın verileri genelde üst klasördedir (Oyun/bin/x64/oyun.exe → Oyun).
        if relative.count >= 2 {
            return URL(fileURLWithPath: base, isDirectory: true)
                .appendingPathComponent(relative[0], isDirectory: true)
                .appendingPathComponent(relative[1], isDirectory: true)
        }
        return exact
    }

    /// Dosyanın (programın, kurulum dosyasının) klasörünü bu alana açar.
    static func grantAccess(to file: URL, in env: WinEnvironment) throws {
        try map(try accessFolder(for: file), in: env)
    }
}
