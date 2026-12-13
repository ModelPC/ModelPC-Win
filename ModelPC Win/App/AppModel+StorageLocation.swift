import Foundation
import AppKit

extension AppModel {
    /// Konum değiştirilemiyorsa nedeni (program çalışıyor, kurulum sürüyor…).
    var storageMoveBlocker: String? {
        if storageMove != nil { return "Taşıma sürüyor." }
        if anyProgramRunning { return "Önce çalışan Windows programlarını kapatın." }
        if case .install? = sheet { return "Önce süren kurulumu bitirin." }
        if !environmentTasks.isEmpty || !addOnJobs.isEmpty || !storeJobs.isEmpty {
            return "Önce süren hazırlık, ek bileşen veya mağaza indirmesinin bitmesini bekleyin."
        }
        return nil
    }

    /// Klasör seçtirip Windows alanlarını oraya taşır.
    func presentStorageLocationPicker() {
        let panel = NSOpenPanel()
        panel.title = "Windows alanları için konum seçin"
        panel.message = "Programların C: sürücüleri seçtiğiniz klasördeki “\(StorageLocation.folderName)” klasörüne taşınır. Harici bir SSD seçebilirsiniz; disk APFS veya Mac OS Genişletilmiş biçiminde olmalı."
        panel.prompt = "Buraya Taşı"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        changeStorageLocation(toParent: url)
    }

    /// Windows alanlarını yeni konuma taşır. `parent` nil ise varsayılan konuma döner.
    func changeStorageLocation(toParent parent: URL?) {
        if let blocker = storageMoveBlocker {
            alert = AlertItem(title: "Konum şu an değiştirilemiyor", message: blocker)
            return
        }
        // Seçilen klasör zaten “ModelPC Win Alanları” ise üst klasörünü kullan.
        var parent = parent?.standardizedFileURL
        if parent?.lastPathComponent == StorageLocation.folderName { parent = parent?.deletingLastPathComponent() }
        // Varsayılan konumun kendisi (Application Support) seçilirse varsayılana dön.
        if let p = parent, p.path == AppPaths.root.standardizedFileURL.path { parent = nil }
        if let p = parent, let problem = StorageLocation.problem(with: p) {
            alert = AlertItem(title: "Bu klasör kullanılamaz", message: problem)
            return
        }

        let chosen = parent
        let source = StorageLocation.current
        let destination = StorageLocation.folder(forParent: chosen)
        guard source.standardizedFileURL.path != destination.standardizedFileURL.path else { return }
        guard StorageLocation.isAvailable else {
            alert = AlertItem(title: "Windows alanlarına ulaşılamıyor",
                              message: StorageLocation.unavailableMessage + "\n\nAlanları taşımak için önce bu diski takın.")
            return
        }

        storageMove = StoreJob(message: "Gereken alan hesaplanıyor…", fraction: nil)
        Task {
            defer { storageMove = nil }
            let needed = await Task.detached(priority: .userInitiated) { AppModel.folderSize(source) }.value
            let sameVolume = StorageLocation.volumeID(of: source)
                .map { $0.isEqual(StorageLocation.volumeID(of: chosen ?? AppPaths.root)) } ?? false
            if !sameVolume, let free = StorageLocation.freeSpace(at: chosen ?? AppPaths.root),
               free < needed + SystemInfo.gigabyte {
                alert = AlertItem(title: "Hedef diskte yer yok",
                                  message: "Windows alanları \(needed.readableSize) yer kaplıyor; hedef diskte yalnızca \(free.readableSize) boş alan var.")
                return
            }
            do {
                try await StorageLocation.move(from: source, to: destination) { message, fraction in
                    Task { @MainActor in
                        if AppModel.shared.storageMove != nil {
                            AppModel.shared.storageMove = StoreJob(message: message, fraction: fraction)
                        }
                    }
                }
                if let chosen {
                    UserDefaults.standard.set(chosen.path, forKey: StorageLocation.preferenceKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: StorageLocation.preferenceKey)
                }
                // Boş kalan eski klasörü temizle (varsayılan klasör gerekirse yeniden oluşturulur).
                if let left = try? FileManager.default.contentsOfDirectory(atPath: source.path),
                   left.allSatisfy({ $0.hasPrefix(".") }) {
                    try? FileManager.default.removeItem(at: source)
                }
                AppPaths.createBaseFolders()
            } catch {
                showError("Windows alanları taşınamadı", error)
            }
        }
    }
}
