import Foundation

/// Mac'e takılı harici disk veya bağlı ağ paylaşımı (NAS).
struct AttachedDisk: Identifiable, Hashable {
    /// "/Volumes/<ad>"
    let path: String
    let name: String
    let isNetwork: Bool
    let freeSpace: Int64?

    var id: String { path }
}

/// Windows programlarının hangi diskleri göreceğini yönetir.
///
/// Wine yalnızca çıkarılabilir USB bellekleri kendiliğinden bir harfe bağlar; harici SSD'leri ve ağ
/// paylaşımlarını bağlamaz. `DriveMap` da Mac'in tamamını gösteren Z: sürücüsünü kaldırır. Bu yüzden
/// diskler burada tek tek bağlanır. Steam takılı bütün diskleri görür (oyun kütüphaneleri için);
/// diğer programlar yalnızca ayarlarından açılan diskleri görür.
enum DiskAccess {
    /// Finder'da görünen, yazılabilir diskler. Mac'in kendi diski ve Time Machine yedekleri hariç.
    static func attachedDisks() -> [AttachedDisk] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeAvailableCapacityKey]
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url -> AttachedDisk? in
            let path = DriveMap.normalize(url)
            guard isVolumeRoot(path), let values = try? url.resourceValues(forKeys: keys),
                  values.volumeIsReadOnly != true,
                  !fm.fileExists(atPath: path + "/backup_manifest.plist") else { return nil }
            return AttachedDisk(path: path, name: url.lastPathComponent,
                                isNetwork: values.volumeIsLocal == false,
                                freeSpace: values.volumeAvailableCapacity.map(Int64.init))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func isVolumeRoot(_ path: String) -> Bool {
        path.hasPrefix("/Volumes/") && path.split(separator: "/").count == 2
    }

    /// Kullanıcı seçim yapmadıysa: Steam bütün diskleri görür, diğer programlar hiçbirini.
    static func isEnabled(_ path: String, for program: WinProgram) -> Bool {
        isEnabled(path, choices: program.settings.disks, isSteam: SteamSupport.isSteam(program.executableURL))
    }

    static func isEnabled(_ path: String, choices: [String: Bool], isSteam: Bool) -> Bool {
        choices[path] ?? isSteam
    }

    /// Programın görmesi gereken diskleri sürücü harflerine bağlar, kapatılanların bağını kaldırır.
    /// Takılı olmayan disklerin harfi korunur; böylece disk geri gelince kütüphane yolu değişmez.
    static func sync(for program: WinProgram, in env: WinEnvironment, attached: [AttachedDisk] = attachedDisks()) throws {
        let fm = FileManager.default
        let dir = DriveMap.folder(of: env)
        for drive in DriveMap.drives(in: env) where isVolumeRoot(drive.target) && !isEnabled(drive.target, for: program) {
            // "d::" aygıt girdisi varsa harfi Wine'ın kendisi vermiştir ve geri koyar; yalnızca
            // kullanıcının açıkça kapattıklarını kaldır.
            let ownedByWine = (try? fm.destinationOfSymbolicLink(atPath: dir.appendingPathComponent("\(drive.letter)::").path)) != nil
            if ownedByWine && program.settings.disks[drive.target] == nil { continue }
            try? fm.removeItem(at: dir.appendingPathComponent("\(drive.letter):"))
        }
        let enabled = attached.filter { isEnabled($0.path, for: program) }
        for disk in enabled {
            try DriveMap.map(URL(fileURLWithPath: disk.path, isDirectory: true), in: env)
        }
        if SteamSupport.isSteam(program.executableURL) {
            try restoreLegacyZ(for: program, in: env, enabled: enabled.map(\.path))
        }
    }

    // MARK: - Eski Z: yolları

    /// Önceki sürümlerde Z: Mac'in kök diziniydi ve Steam kütüphaneleri "Z:\Volumes\<disk>\SteamLibrary"
    /// diye kaydedildi. Z:'yi Mac'in tamamı yerine, içinde yalnızca izin verilen disklerin bulunduğu bir
    /// klasöre bağlar; kayıtlı kütüphaneler oyunlar yeniden indirilmeden çalışmaya devam eder.
    private static func restoreLegacyZ(for program: WinProgram, in env: WinEnvironment, enabled: [String]) throws {
        let fm = FileManager.default
        let link = DriveMap.folder(of: env).appendingPathComponent("z:")
        let root = env.prefixURL.appendingPathComponent("modelpc-diskler", isDirectory: true)
        let volumes = root.appendingPathComponent("Volumes", isDirectory: true)
        let current = try? fm.destinationOfSymbolicLink(atPath: link.path)

        guard !legacyDisks(steamExecutable: program.executableURL).isEmpty else {
            if current == "../modelpc-diskler" { try? fm.removeItem(at: link) }
            return
        }
        if let current, current != "../modelpc-diskler" { return }  // harf başka bir klasöre verilmiş

        try fm.createDirectory(at: volumes, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: volumes.path)) ?? [] where !isEnabled("/Volumes/" + name, for: program) {
            try? fm.removeItem(at: volumes.appendingPathComponent(name))
        }
        for path in enabled {
            let item = volumes.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
            if (try? fm.destinationOfSymbolicLink(atPath: item.path)) == nil {
                try fm.createSymbolicLink(atPath: item.path, withDestinationPath: path)
            }
        }
        if current == nil { try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "../modelpc-diskler") }
    }

    /// Steam'in kütüphane listesinde "Z:\Volumes\<disk>\…" biçiminde kayıtlı disklerin adları.
    static func legacyDisks(steamExecutable: URL) -> Set<String> {
        let steam = steamExecutable.deletingLastPathComponent()
        var names: Set<String> = []
        for file in ["steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"] {
            guard let text = try? String(contentsOf: steam.appendingPathComponent(file), encoding: .utf8) else { continue }
            names.formUnion(legacyDisks(inLibraryList: text))
        }
        return names
    }

    static func legacyDisks(inLibraryList text: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: #""path"\s+"Z:\\\\Volumes\\\\([^"\\]+)"#, options: [.caseInsensitive]) else { return [] }
        return Set(regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        })
    }
}
