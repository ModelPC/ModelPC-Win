import Foundation

/// Windows kısayol (.lnk) dosyalarından hedef yolu okur.
enum ShellLink {
    static func targetPath(of url: URL) -> String? {
        guard let d = try? Data(contentsOf: url), d.count > 0x4C, d.u32(at: 0) == 0x4C else { return nil }
        if let path = parseLinkInfo(d) { return path }
        return scanForExePath(d)
    }

    /// [MS-SHLLINK] LinkInfo bölümündeki LocalBasePath + CommonPathSuffix.
    private static func parseLinkInfo(_ d: Data) -> String? {
        guard let flags = d.u32(at: 0x14) else { return nil }
        var offset = 0x4C
        if flags & 0x1 != 0 {  // HasLinkTargetIDList
            guard let idListSize = d.u16(at: offset) else { return nil }
            offset += 2 + Int(idListSize)
        }
        guard flags & 0x2 != 0 else { return nil }  // HasLinkInfo
        let info = offset
        guard let headerSize = d.u32(at: info + 4), let infoFlags = d.u32(at: info + 8),
              infoFlags & 0x1 != 0,  // VolumeIDAndLocalBasePath
              let localBase = d.u32(at: info + 16), let suffix = d.u32(at: info + 24) else { return nil }

        if headerSize >= 0x24, let unicodeBase = d.u32(at: info + 28), unicodeBase != 0 {
            var path = readUTF16(d, at: info + Int(unicodeBase))
            if let unicodeSuffix = d.u32(at: info + 32), unicodeSuffix != 0 {
                path += readUTF16(d, at: info + Int(unicodeSuffix))
            }
            if !path.isEmpty { return path }
        }
        let path = readANSI(d, at: info + Int(localBase)) + readANSI(d, at: info + Int(suffix))
        return path.isEmpty ? nil : path
    }

    /// Yedek yöntem: dosyanın içinde "X:\…\….exe" kalıbını ara.
    private static func scanForExePath(_ d: Data) -> String? {
        let candidates = [String(decoding: d, as: UTF8.self),
                          String(data: d, encoding: .utf16LittleEndian) ?? ""]
        let pattern = #"[A-Za-z]:\\[^\x00-\x1f"*?<>|]{1,240}?\.exe"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        for text in candidates {
            let range = NSRange(text.startIndex..., in: text)
            if let match = regex.firstMatch(in: text, range: range), let r = Range(match.range, in: text) {
                return String(text[r])
            }
        }
        return nil
    }

    private static func readANSI(_ d: Data, at offset: Int) -> String {
        guard offset >= 0, offset < d.count else { return "" }
        var bytes: [UInt8] = []
        var i = d.startIndex + offset
        while i < d.endIndex, d[i] != 0, bytes.count < 1024 { bytes.append(d[i]); i += 1 }
        return String(bytes: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self)
    }

    private static func readUTF16(_ d: Data, at offset: Int) -> String {
        var units: [UInt16] = []
        var o = offset
        while let unit = d.u16(at: o), unit != 0, units.count < 1024 { units.append(unit); o += 2 }
        return String(decoding: units, as: UTF16.self)
    }
}

/// Bir kurulumdan sonra ortamda yeni ortaya çıkan programları bulur.
enum InstallScanner {
    struct Candidate: Identifiable, Hashable {
        var id: String { url.path }
        let url: URL
        var name: String
        let fromShortcut: Bool
        let size: Int64
        let isLikelyHelper: Bool
    }

    /// `drive_c` altındaki tüm .exe dosyaları (Windows klasörü hariç).
    static func snapshot(of env: WinEnvironment) -> Set<String> {
        Set(executables(in: env.driveC).map(key(for:)))
    }

    static func candidates(in env: WinEnvironment, before: Set<String>, since: Date) -> [Candidate] {
        let fm = FileManager.default
        var result: [String: Candidate] = [:]

        // 1) Kurulumun oluşturduğu kısayollar: genelde ana programı gösterir.
        for link in shortcuts(in: env.driveC) {
            let created = (try? link.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            guard created >= since.addingTimeInterval(-5),
                  let target = ShellLink.targetPath(of: link),
                  let url = AppPaths.macURL(forWindowsPath: target, environment: env),
                  url.pathExtension.lowercased() == "exe",
                  fm.fileExists(atPath: url.path) else { continue }
            let pathKey = Self.key(for: url)
            let helper = isLikelyHelper(url.lastPathComponent)
            guard !helper else { continue }
            if result[pathKey] == nil {
                result[pathKey] = Candidate(url: url, name: link.deletingPathExtension().lastPathComponent,
                                        fromShortcut: true, size: fileSize(url), isLikelyHelper: false)
            }
        }

        // 2) Yeni eklenen tüm .exe dosyaları.
        for url in executables(in: env.driveC) {
            let pathKey = Self.key(for: url)
            guard !before.contains(pathKey), result[pathKey] == nil else { continue }
            result[pathKey] = Candidate(url: url, name: IconExtractor.displayName(for: url), fromShortcut: false,
                                    size: fileSize(url), isLikelyHelper: isLikelyHelper(url.lastPathComponent))
        }

        return result.values.sorted { a, b in
            if a.fromShortcut != b.fromShortcut { return a.fromShortcut }
            if a.isLikelyHelper != b.isLikelyHelper { return !a.isLikelyHelper }
            return a.size > b.size
        }
    }

    /// Kaldırıcı, güncelleyici, hata raporlayıcı gibi yardımcı programlar.
    static func isLikelyHelper(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        let prefixes = ["unins", "uninst", "vc_redist", "vcredist", "dxsetup", "dotnet", "ndp4", "setup", "install"]
        let contains = ["uninstall", "crash", "update", "helper", "report", "elevat", "redist", "service", "notif", "bugreport", "diagnos"]
        return prefixes.contains(where: name.hasPrefix) || contains.contains(where: name.contains)
    }

    private static func executables(in driveC: URL) -> [URL] {
        files(in: driveC, matchingExtension: "exe")
    }

    private static func shortcuts(in driveC: URL) -> [URL] {
        files(in: driveC, matchingExtension: "lnk")
    }

    private static func files(in driveC: URL, matchingExtension ext: String) -> [URL] {
        let fm = FileManager.default
        let skip = Set(["windows"].map { driveC.appendingPathComponent($0).standardizedFileURL.path })
        guard let enumerator = fm.enumerator(at: driveC, includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [URL] = []
        for case let url as URL in enumerator {
            let path = url.standardizedFileURL.path
            if skip.contains(path) || url.lastPathComponent.lowercased() == "temp" {
                enumerator.skipDescendants()
                continue
            }
            if enumerator.level > 12 { enumerator.skipDescendants(); continue }
            if url.pathExtension.lowercased() == ext { found.append(url) }
            if found.count > 5000 { break }
        }
        return found
    }

    /// macOS diski büyük/küçük harf ayırmaz: "steam.exe" ile "Steam.exe" aynı dosyadır.
    /// Kısayollar Windows'un yazımını kullandığı için karşılaştırma küçük harfle yapılır.
    private static func key(for url: URL) -> String { url.standardizedFileURL.path.lowercased() }

    private static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }
}
