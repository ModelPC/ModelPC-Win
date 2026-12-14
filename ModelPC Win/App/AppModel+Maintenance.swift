import Foundation
import AppKit

struct StorageUsage: Equatable {
    var wine: Int64 = 0
    var environments: Int64 = 0
    var downloads: Int64 = 0
    var logs: Int64 = 0

    var total: Int64 { wine + environments + downloads + logs }
}

extension AppModel {
    var anyProgramRunning: Bool { !runStates.isEmpty || !activeWineDesktops.isEmpty }

    /// Klasörlerin diskte kapladığı alanı hesaplar (arka planda).
    static func measureStorage() async -> StorageUsage {
        await Task.detached(priority: .utility) {
            StorageUsage(wine: folderSize(AppPaths.wine) + folderSize(AppPaths.wineD3DMetal) + folderSize(AppPaths.wineDXMT),
                         environments: folderSize(AppPaths.environments),
                         downloads: folderSize(AppPaths.downloads),
                         logs: folderSize(AppPaths.logs))
        }.value
    }

    nonisolated static func folderSize(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    /// İndirilen kurulum dosyalarını (Visual C++, .NET, DXVK) siler; gerektiğinde yeniden indirilir.
    func clearDownloadCache() {
        let fm = FileManager.default
        for file in (try? fm.contentsOfDirectory(at: AppPaths.downloads, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: file)
        }
    }

    /// Program günlüklerini siler.
    func clearLogs() {
        let fm = FileManager.default
        for file in (try? fm.contentsOfDirectory(at: AppPaths.logs, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: file)
        }
    }

    /// Windows uyumluluk motorunu siler ve kurulum sihirbazını yeniden gösterir.
    /// Programlar ve Windows alanları korunur.
    func reinstallWine() {
        guard !anyProgramRunning else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: WineDistribution.markerURL)
        try? fm.removeItem(at: AppPaths.wine)
        try? fm.removeItem(at: AppPaths.wineD3DMetal)
        try? fm.removeItem(at: AppPaths.wineDXMT)
        d3dMetalInstalled = false
        dxmtInstalled = false
        sheet = nil
        setupComplete = false
        NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "ModelPC Win" }?.makeKeyAndOrderFront(nil)
    }
}
