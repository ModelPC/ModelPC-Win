import Foundation

/// Programların Windows alanlarının (C: sürücüleri, kurulan programlar ve oyunlar) saklandığı yer.
///
/// Varsayılan: ~/Library/Application Support/ModelPC Win/Environments.
/// Kullanıcı Ayarlar ▸ Depolama'dan başka bir klasör (ör. harici SSD) seçebilir; alanlar o klasörün içindeki
/// “ModelPC Win Alanları” klasörüne taşınır. Wine, programlar ve günlükler yerinde kalır (küçüktürler).
enum StorageLocation {
    static let preferenceKey = "environmentsLocation"
    static let folderName = "ModelPC Win Alanları"

    static var defaultFolder: URL { AppPaths.root.appendingPathComponent("Environments", isDirectory: true) }

    /// Kullanıcının seçtiği klasör (içindeki “ModelPC Win Alanları” değil, kendisi). nil: varsayılan.
    static var customParent: URL? {
        guard let path = UserDefaults.standard.string(forKey: preferenceKey), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func folder(forParent parent: URL?) -> URL {
        parent.map { $0.appendingPathComponent(folderName, isDirectory: true) } ?? defaultFolder
    }

    /// Alanların şu anki klasörü.
    static var current: URL { folder(forParent: customParent) }

    static var isCustom: Bool { customParent != nil }

    /// Seçilen konum şu an kullanılabilir mi? Harici disk çıkarıldıysa false.
    static var isAvailable: Bool {
        guard let parent = customParent else { return true }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Konum kullanılamıyorsa gösterilecek açıklama.
    static var unavailableMessage: String {
        let path = customParent?.path ?? ""
        let volume = path.hasPrefix("/Volumes/") ? URL(fileURLWithPath: path).pathComponents.dropFirst(2).first : nil
        let disk = volume.map { "“\($0)” diski" } ?? "Windows alanlarının bulunduğu klasör"
        return "\(disk) şu an bulunamıyor (\(path)). Disk çıkarılmış olabilir. Diski takıp yeniden deneyin ya da Ayarlar ▸ Depolama'dan konumu değiştirin."
    }

    /// Klasör Windows alanları için uygun değilse nedenini döndürür.
    static func problem(with parent: URL) -> String? {
        let fm = FileManager.default
        let path = parent.standardizedFileURL.path
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return "Seçilen klasör bulunamadı."
        }
        guard fm.isWritableFile(atPath: path) else {
            return "Bu klasöre yazma izniniz yok. Başka bir klasör seçin."
        }
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeSupportsSymbolicLinksKey, .volumeIsReadOnlyKey,
                                         .volumeLocalizedFormatDescriptionKey, .volumeNameKey, .volumeSupportsExtendedSecurityKey]
        let values = try? parent.resourceValues(forKeys: keys)
        let format = values?.volumeLocalizedFormatDescription ?? "bilinmeyen"
        if values?.volumeIsLocal == false {
            return "Ağ sürücüleri (NAS, SMB paylaşımları) Windows alanları için uygun değildir: Wine'ın gerektirdiği sembolik bağlar güvenilir çalışmaz ve programlar yavaşlar ya da bozulur. Mac'e takılı bir disk seçin."
        }
        if values?.volumeIsReadOnly == true {
            return "“\(values?.volumeName ?? "Bu disk")” salt okunur."
        }
        // macOS exFAT/FAT/NTFS disklerde sembolik bağları taklit eder, ama bu diskler Unix izinlerini tutmaz,
        // günlük (journaling) kullanmaz ve çıkarılınca kolay bozulur. Yalnızca Mac biçimlerini (APFS, Mac OS Genişletilmiş) kabul et.
        if values?.volumeSupportsSymbolicLinks == false || values?.volumeSupportsExtendedSecurity == false {
            return "Bu disk (\(format)) Wine'ın gerektirdiği sembolik bağları desteklemiyor. Diski Disk İzlencesi'nden “APFS” veya “Mac OS Genişletilmiş” biçimine dönüştürün."
        }
        // Uygulamanın kendi klasörlerinin veya bir Windows alanının içine konmasın.
        let inside = { (child: String, root: String) in child == root || child.hasPrefix(root + "/") }
        if inside(path, current.standardizedFileURL.path) {
            return "Windows alanlarının şu anki klasörünün içi seçilemez."
        }
        if inside(path, AppPaths.root.standardizedFileURL.path), path != AppPaths.root.standardizedFileURL.path {
            return "ModelPC Win'in kendi klasörlerinden biri seçilemez."
        }
        return nil
    }

    /// Klasörün bulunduğu diskteki boş alan.
    static func freeSpace(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    static func volumeID(of url: URL) -> NSObject? {
        (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
    }

    /// Alan klasörlerini `source`tan `destination`a taşır. Aynı diskte yeniden adlandırma (anında),
    /// farklı diskte önce hepsini kopyalar (`ditto`: sembolik bağları ve öznitelikleri korur), sonra kaynakları siler.
    /// Hata olursa kaynak klasörler yerinde kalır.
    static func move(from source: URL, to destination: URL,
                     progress: @escaping @Sendable (_ message: String, _ fraction: Double?) -> Void) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let items = ((try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { UUID(uuidString: $0.lastPathComponent) != nil }
        if items.isEmpty { return }

        for item in items where fm.fileExists(atPath: destination.appendingPathComponent(item.lastPathComponent).path) {
            throw AppError("Hedef klasörde aynı adlı bir Windows alanı zaten var: \(item.lastPathComponent)")
        }

        let sameVolume = volumeID(of: source).map { $0.isEqual(volumeID(of: destination)) } ?? false
        if sameVolume {
            var moved: [URL] = []
            do {
                for item in items {
                    let target = destination.appendingPathComponent(item.lastPathComponent, isDirectory: true)
                    try fm.moveItem(at: item, to: target)
                    moved.append(item)
                }
            } catch {
                // Geri al: taşınanları eski yerine koy.
                for item in moved {
                    try? fm.moveItem(at: destination.appendingPathComponent(item.lastPathComponent), to: item)
                }
                throw AppError("Windows alanları taşınamadı: \(error.localizedDescription)")
            }
            return
        }

        var copied: [URL] = []
        do {
            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                progress("Kopyalanıyor: \(index + 1) / \(items.count) Windows alanı", Double(index) / Double(items.count))
                let target = destination.appendingPathComponent(item.lastPathComponent, isDirectory: true)
                copied.append(target)  // yarım kalan kopya da hata durumunda silinsin
                let result = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: [item.path, target.path])
                guard result.status == 0, fm.fileExists(atPath: target.appendingPathComponent("system.reg").path)
                        || !fm.fileExists(atPath: item.appendingPathComponent("system.reg").path) else {
                    throw AppError("Kopyalama tamamlanamadı. Hedef diskte yeterli boş alan olduğundan emin olun.\n\n\(result.output)")
                }
            }
        } catch {
            for target in copied { try? fm.removeItem(at: target) }
            if error is CancellationError { throw error }
            throw error is AppError ? error : AppError("Windows alanları kopyalanamadı: \(error.localizedDescription)")
        }
        progress("Eski kopyalar siliniyor…", 1)
        for item in items { try? fm.removeItem(at: item) }
    }
}
