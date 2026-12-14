import Foundation

/// İlk açılışta Wine'ı indirip ~/Library/Application Support/ModelPC Win/Wine altına kurar.
enum WineInstaller {
    enum Phase: Sendable {
        case downloading(received: Int64, total: Int64)
        case extracting
        case checking
    }

    static var installedBuild: String? {
        guard let text = try? String(contentsOf: WineDistribution.markerURL, encoding: .utf8) else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Wine kurulu ve uygulamanın beklediği sürüm mü?
    static var isInstalled: Bool {
        WineEngine.standard.isInstalled && installedBuild == WineDistribution.buildTag
    }

    static func install(progress: @escaping @Sendable (Phase) -> Void) async throws {
        AppPaths.createBaseFolders()
        let fm = FileManager.default
        let source = WineDistribution.archive

        // 1) İndir + SHA-256 doğrula
        let archive = try await Downloader.fetch(source) { received, total in
            progress(.downloading(received: received, total: total > 0 ? total : (source.size ?? 0)))
        }

        // 2) Geçici bir klasöre aç
        progress(.extracting)
        let staging = AppPaths.root.appendingPathComponent(".kurulum-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let tar = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/tar"),
                                              arguments: ["-xJf", archive.path, "-C", staging.path])
        guard tar.status == 0 else {
            try? fm.removeItem(at: archive)
            throw AppError("İndirilen arşiv açılamadı. Diskte yeterli boş alan olduğundan emin olup tekrar deneyin.")
        }
        guard let extractedRoot = findWineRoot(in: staging) else {
            throw AppError("İndirilen arşivde Windows uyumluluk motoru bulunamadı.")
        }

        // 3) Yerine taşı
        progress(.checking)
        if fm.fileExists(atPath: AppPaths.wine.path) { try fm.removeItem(at: AppPaths.wine) }
        try fm.moveItem(at: extractedRoot, to: AppPaths.wine)
        // Eski D3DMetal ve DXMT kopyaları artık farklı bir Wine'a ait; yeniden eklenmeleri gerekir.
        if fm.fileExists(atPath: AppPaths.wineD3DMetal.path) { try? fm.removeItem(at: AppPaths.wineD3DMetal) }
        if fm.fileExists(atPath: AppPaths.wineDXMT.path) { try? fm.removeItem(at: AppPaths.wineDXMT) }
        // İnternetten gelen dosyalardaki karantina işaretini kaldır (varsa).
        _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/xattr"),
                                         arguments: ["-dr", "com.apple.quarantine", AppPaths.wine.path])

        // 4) Çalıştığını doğrula
        let engine = WineEngine.standard
        guard engine.isInstalled else {
            throw AppError("Windows uyumluluk motoru kurulamadı.")
        }
        do {
            let check = try await ProcessRunner.run(engine.wine, arguments: ["--version"],
                                                    environment: engine.environment(for: nil))
            guard check.status == 0 else {
                throw AppError("Windows uyumluluk motoru kuruldu ancak çalıştırılamadı.\n\n\(check.output)")
            }
        } catch {
            throw WineEngine.friendlyLaunchError(error)
        }

        try WineDistribution.buildTag.write(to: WineDistribution.markerURL, atomically: true, encoding: .utf8)
        // ~185 MB'lık arşivi sakla(ma): yer kaplamasın.
        try? fm.removeItem(at: archive)
    }

    /// Arşiv içinde `bin/wineserver` barındıran klasörü bulur
    /// (Gcenx yapılarında: "Wine Stable.app/Contents/Resources/wine").
    static func findWineRoot(in directory: URL) -> URL? {
        let fm = FileManager.default
        var queue: [(URL, Int)] = [(directory, 0)]
        while !queue.isEmpty {
            let (url, depth) = queue.removeFirst()
            if fm.isExecutableFile(atPath: url.appendingPathComponent("bin/wineserver").path) {
                return url
            }
            guard depth < 6,
                  let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                            options: [.skipsHiddenFiles]) else { continue }
            for child in children where (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                queue.append((child, depth + 1))
            }
        }
        return nil
    }
}
