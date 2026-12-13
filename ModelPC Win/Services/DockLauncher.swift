import Foundation
import AppKit
import CoreServices
import ImageIO

/// Windows programları için Dock'a sabitlenebilen küçük başlatıcı uygulamalar.
/// Her başlatıcı ~/Applications/ModelPC Win/<Ad>.app konumunda durur; tıklandığında
/// `modelpcwin://run/<program kimliği>` adresini açar, programı ModelPC Win çalıştırır.
/// Başlatıcılar Spotlight ve Launchpad'de de görünür.
enum DockLauncher {
    static let urlScheme = "modelpcwin"
    /// Başlatıcının Info.plist'inde hangi programa ait olduğunu tutan anahtar.
    static let programIDKey = "ModelPCProgramID"

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent(AppPaths.folderName, isDirectory: true)
    }

    static func runURL(for programID: UUID) -> URL {
        URL(string: "\(urlScheme)://run/\(programID.uuidString)")!
    }

    /// `modelpcwin://run/<kimlik>` adresinden program kimliğini çıkarır.
    static func programID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == urlScheme, url.host?.lowercased() == "run" else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    /// Klasördeki başlatıcılar: program kimliği → .app konumu.
    static func allLaunchers() -> [UUID: URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var result: [UUID: URL] = [:]
        for app in items where app.pathExtension == "app" {
            guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                  let raw = info[programIDKey] as? String, let id = UUID(uuidString: raw) else { continue }
            result[id] = app
        }
        return result
    }

    static func launcher(for programID: UUID) -> URL? { allLaunchers()[programID] }

    /// Başlatıcıyı oluşturur (varsa eskisini siler) ve konumunu döndürür.
    @discardableResult
    static func create(for program: WinProgram, icon: NSImage?) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let old = launcher(for: program.id) { try? fm.removeItem(at: old) }

        let app = availableURL(for: program.name)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        do {
            try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)

            let hostID = Bundle.main.bundleIdentifier ?? "com.modelpc.win"
            let info: [String: Any] = [
                "CFBundleExecutable": "launcher",
                "CFBundleIdentifier": "\(hostID).launcher.\(program.id.uuidString.lowercased())",
                "CFBundleName": program.name,
                "CFBundleDisplayName": program.name,
                "CFBundleIconFile": "AppIcon",
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": "1.0",
                "CFBundleVersion": "1",
                "CFBundleInfoDictionaryVersion": "6.0",
                "LSMinimumSystemVersion": "13.0",
                // Başlatıcı yalnızca ModelPC Win'e haber verip kapanır; Dock'ta ikinci bir simge açılmasın.
                "LSUIElement": true,
                programIDKey: program.id.uuidString,
            ]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))

            // Önce ModelPC Win'in kendisiyle açmayı dener; uygulama başka bir yere taşındıysa adres kaydına düşer.
            let target = runURL(for: program.id).absoluteString
            let script = """
            #!/bin/sh
            /usr/bin/open -b \(hostID) "\(target)" 2>/dev/null || exec /usr/bin/open "\(target)"

            """
            let executable = macOS.appendingPathComponent("launcher")
            try Data(script.utf8).write(to: executable)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        } catch {
            try? fm.removeItem(at: app)
            throw AppError("Dock kısayolu oluşturulamadı: \(error.localizedDescription)")
        }

        let image = dockIcon(from: icon)
        if !writeICNS(image, to: resources.appendingPathComponent("AppIcon.icns")) {
            NSWorkspace.shared.setIcon(image, forFile: app.path, options: [])
        }
        _ = LSRegisterURL(app as CFURL, true)
        return app
    }

    /// Aynı adda başka bir başlatıcı varsa "Ad 2.app" gibi boş bir ad seçer.
    private static func availableURL(for name: String) -> URL {
        var base = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if base.hasPrefix(".") { base = "_" + base.dropFirst() }
        if base.isEmpty { base = "Program" }
        var candidate = folder.appendingPathComponent("\(base).app", isDirectory: true)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(number).app", isDirectory: true)
            number += 1
        }
        return candidate
    }

    // MARK: - Simge

    /// Windows simgeleri tuvali tamamen doldurur; Dock'taki macOS simgeleriyle aynı boyda görünsün diye kenar boşluğu eklenir.
    static func dockIcon(from icon: NSImage?) -> NSImage {
        NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            let body = rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1)
            if let icon {
                icon.draw(in: body, from: .zero, operation: .sourceOver, fraction: 1)
                return true
            }
            // Simgesi olmayan programlar: arayüzdeki varsayılan simgenin aynısı.
            let accent = NSColor(named: "AccentColor") ?? .systemBlue
            let shape = NSBezierPath(roundedRect: body, xRadius: body.width * 0.22, yRadius: body.height * 0.22)
            NSGradient(starting: accent.withAlphaComponent(0.85), ending: accent.withAlphaComponent(0.55))?
                .draw(in: shape, angle: -90)
            let config = NSImage.SymbolConfiguration(pointSize: body.height * 0.42, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            if let symbol = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let size = symbol.size
                symbol.draw(in: NSRect(x: body.midX - size.width / 2, y: body.midY - size.height / 2,
                                       width: size.width, height: size.height))
            }
            return true
        }
    }

    private static func writeICNS(_ image: NSImage, to url: URL) -> Bool {
        let sizes = [16, 32, 128, 256, 512]
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "com.apple.icns" as CFString,
                                                                sizes.count, nil) else { return false }
        for pixels in sizes {
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            guard let cgImage = bitmap.cgImage else { return false }
            CGImageDestinationAddImage(destination, cgImage, nil)
        }
        return CGImageDestinationFinalize(destination)
    }
}

/// macOS Dock'unun sabitlenmiş uygulamalar listesi (com.apple.dock → persistent-apps).
/// Değişikliklerin görünmesi için Dock yeniden başlatılır; Dock bir anlığına kaybolup geri gelir.
enum DockPreferences {
    private static let domain = "com.apple.dock" as CFString
    private static let key = "persistent-apps" as CFString

    private static func tiles() -> [[String: Any]] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [[String: Any]] ?? []
    }

    private static func write(_ tiles: [[String: Any]]) -> Bool {
        CFPreferencesSetAppValue(key, tiles as NSArray, domain)
        return CFPreferencesAppSynchronize(domain)
    }

    private static func path(of tile: [String: Any]) -> String? {
        guard let data = tile["tile-data"] as? [String: Any],
              let file = data["file-data"] as? [String: Any],
              let string = file["_CFURLString"] as? String else { return nil }
        let url = string.hasPrefix("file:") ? URL(string: string) : URL(fileURLWithPath: string)
        return url?.standardizedFileURL.path
    }

    private static func tile(for app: URL, label: String) -> [String: Any] {
        [
            "tile-type": "file-tile",
            "tile-data": [
                "file-data": [
                    "_CFURLString": URL(fileURLWithPath: app.path, isDirectory: true).absoluteString,
                    "_CFURLStringType": 15,
                ],
                "file-label": label,
                "file-type": 41,
            ] as [String: Any],
        ]
    }

    /// Dock'a sabitlenmiş tüm uygulamaların yolları.
    static func pinnedPaths() -> Set<String> { Set(tiles().compactMap(path(of:))) }

    static func contains(_ app: URL) -> Bool { pinnedPaths().contains(app.standardizedFileURL.path) }

    /// Uygulamayı Dock'un sonuna ekler. Zaten varsa bir şey yapmaz.
    static func add(_ app: URL, label: String) -> Bool {
        var current = tiles()
        let target = app.standardizedFileURL.path
        guard !current.contains(where: { path(of: $0) == target }) else { return true }
        current.append(tile(for: app, label: label))
        return write(current)
    }

    /// Verilen uygulamaları Dock'tan çıkarır. Bir şey değiştiyse true döner.
    @discardableResult
    static func remove(_ apps: [URL]) -> Bool {
        let targets = Set(apps.map { $0.standardizedFileURL.path })
        let current = tiles()
        let kept = current.filter { path(of: $0).map { !targets.contains($0) } ?? true }
        guard kept.count != current.count else { return false }
        return write(kept)
    }

    /// Dock'taki eski uygulamayı, sırası değişmeden yenisiyle değiştirir (ör. program yeniden adlandırıldığında).
    @discardableResult
    static func replace(_ old: URL, with new: URL, label: String) -> Bool {
        var current = tiles()
        let target = old.standardizedFileURL.path
        guard let index = current.firstIndex(where: { path(of: $0) == target }) else { return false }
        current[index] = tile(for: new, label: label)
        return write(current)
    }

    static func restartDock() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try? process.run()
    }
}
