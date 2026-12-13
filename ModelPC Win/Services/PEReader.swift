import Foundation
import AppKit

/// Windows .exe (PE) dosyalarının kaynak bölümünü okur: simge ve ürün adı.
/// Dosya yalnızca okunur, hiçbir zaman çalıştırılmaz.
struct PEReader {
    private let data: Data
    private var sections: [(virtualAddress: UInt32, virtualSize: UInt32, rawPointer: UInt32, rawSize: UInt32)] = []
    private var resourceBase: Int = -1

    private static let rtIcon: UInt32 = 3
    private static let rtGroupIcon: UInt32 = 14
    private static let rtVersion: UInt32 = 16

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        self.init(data: data)
    }

    init?(data: Data) {
        self.data = data
        guard data.count > 0x40, u16(0) == 0x5A4D /* MZ */ , let peOffset = u32(0x3C).map(Int.init),
              u32(peOffset) == 0x0000_4550 /* PE\0\0 */ ,
              let sectionCount = u16(peOffset + 6), let optionalSize = u16(peOffset + 20) else { return nil }

        let optional = peOffset + 24
        guard let magic = u16(optional) else { return nil }
        let dataDirectories: Int
        switch magic {
        case 0x10B: dataDirectories = optional + 96   // PE32
        case 0x20B: dataDirectories = optional + 112  // PE32+
        default: return nil
        }
        let resourceRVA = u32(dataDirectories + 2 * 8) ?? 0

        let sectionTable = optional + Int(optionalSize)
        for i in 0..<Int(min(sectionCount, 96)) {
            let s = sectionTable + i * 40
            guard let va = u32(s + 12), let vsize = u32(s + 8), let rawPtr = u32(s + 20), let rawSize = u32(s + 16) else { break }
            sections.append((va, vsize, rawPtr, rawSize))
        }
        if resourceRVA != 0, let offset = fileOffset(forRVA: resourceRVA) {
            resourceBase = offset
        }
    }

    // MARK: - Genel API

    /// İlk simge grubunu .ico verisi olarak döndürür.
    func iconData() -> Data? {
        guard resourceBase >= 0,
              let groupType = entries(atDirectory: 0).first(where: { $0.id == Self.rtGroupIcon && $0.isDirectory }) else { return nil }

        for group in entries(atDirectory: groupType.offset) where group.isDirectory {
            guard let groupData = firstLeafData(directory: group.offset), groupData.count >= 6 else { continue }
            let count = Int(groupData.u16(at: 4) ?? 0)
            guard count > 0, count < 256 else { continue }

            var images: [(header: Data, image: Data)] = []
            // Kötü niyetli bir .exe aynı büyük kaynağa yüzlerce kez işaret edip bellek tüketebilir
            // veya .ico ofsetlerini UInt32 sınırının ötesine taşıyıp uygulamayı çökertebilir.
            var totalBytes = 0
            let maxTotalBytes = 32 * 1024 * 1024
            for i in 0..<count {
                let e = 6 + i * 14
                guard e + 14 <= groupData.count, let resourceID = groupData.u16(at: e + 12) else { break }
                guard let image = resource(type: Self.rtIcon, id: UInt32(resourceID)), !image.isEmpty,
                      image.count <= maxTotalBytes - totalBytes else { continue }
                totalBytes += image.count
                // GRPICONDIRENTRY'nin ilk 12 baytı ICONDIRENTRY ile aynıdır (genişlik … bayt sayısı).
                var header = Data(groupData[(groupData.startIndex + e)..<(groupData.startIndex + e + 12)])
                header.replaceSubrange(8..<12, with: withUnsafeBytes(of: UInt32(image.count).littleEndian) { Data($0) })
                images.append((header, image))
            }
            guard !images.isEmpty else { continue }

            var ico = Data()
            ico.append(contentsOf: [0, 0, 1, 0])
            ico.append(contentsOf: withUnsafeBytes(of: UInt16(images.count).littleEndian) { Array($0) })
            var offset = 6 + 16 * images.count
            for item in images {
                ico.append(item.header)
                ico.append(contentsOf: withUnsafeBytes(of: UInt32(offset).littleEndian) { Array($0) })
                offset += item.image.count
            }
            for item in images { ico.append(item.image) }
            return ico
        }
        return nil
    }

    /// Sürüm bilgisinden okunabilir program adı (ProductName, yoksa FileDescription).
    func productName() -> String? {
        guard resourceBase >= 0,
              let versionType = entries(atDirectory: 0).first(where: { $0.id == Self.rtVersion && $0.isDirectory }),
              let version = firstLeafData(directory: versionType.offset) else { return nil }
        let product = Self.versionValue("ProductName", in: version)
        let description = Self.versionValue("FileDescription", in: version)
        // Sistem araçlarında ürün adı genel olur ("Microsoft® Windows® Operating System"); o zaman açıklamayı kullan.
        if let product, !product.lowercased().contains("operating system"), product.lowercased() != "wine" {
            return product
        }
        return description ?? product
    }

    /// 32 bit mi 64 bit mi (bilgi amaçlı).
    var is64Bit: Bool {
        guard let peOffset = u32(0x3C).map(Int.init), let magic = u16(peOffset + 24) else { return false }
        return magic == 0x20B
    }

    // MARK: - Kaynak dizini

    private struct ResourceEntry {
        let id: UInt32?
        let offset: Int
        let isDirectory: Bool
    }

    private func entries(atDirectory directoryOffset: Int) -> [ResourceEntry] {
        let base = resourceBase + directoryOffset
        guard let named = u16(base + 12), let ids = u16(base + 14) else { return [] }
        let total = min(Int(named) + Int(ids), 4096)
        var result: [ResourceEntry] = []
        for i in 0..<total {
            let e = base + 16 + i * 8
            guard let nameField = u32(e), let offsetField = u32(e + 4) else { break }
            let id: UInt32? = (nameField & 0x8000_0000) == 0 ? nameField : nil
            result.append(ResourceEntry(id: id, offset: Int(offsetField & 0x7FFF_FFFF),
                                        isDirectory: (offsetField & 0x8000_0000) != 0))
        }
        return result
    }

    private func resource(type: UInt32, id: UInt32) -> Data? {
        guard let typeEntry = entries(atDirectory: 0).first(where: { $0.id == type && $0.isDirectory }),
              let nameEntry = entries(atDirectory: typeEntry.offset).first(where: { $0.id == id }) else { return nil }
        if nameEntry.isDirectory { return firstLeafData(directory: nameEntry.offset) }
        return leafData(entryOffset: nameEntry.offset)
    }

    /// Bir dizinden (dil seviyesi dahil) inerek ilk veri girdisini döndürür.
    private func firstLeafData(directory: Int, depth: Int = 0) -> Data? {
        guard depth < 4 else { return nil }
        for entry in entries(atDirectory: directory) {
            if entry.isDirectory {
                if let data = firstLeafData(directory: entry.offset, depth: depth + 1) { return data }
            } else if let data = leafData(entryOffset: entry.offset) {
                return data
            }
        }
        return nil
    }

    private func leafData(entryOffset: Int) -> Data? {
        let e = resourceBase + entryOffset
        guard let rva = u32(e), let size = u32(e + 4), size > 0, size < 64 * 1024 * 1024,
              let start = fileOffset(forRVA: rva), start + Int(size) <= data.count else { return nil }
        return Data(data[(data.startIndex + start)..<(data.startIndex + start + Int(size))])
    }

    private func fileOffset(forRVA rva: UInt32) -> Int? {
        for s in sections {
            let size = max(s.virtualSize, s.rawSize)
            if rva >= s.virtualAddress && rva < s.virtualAddress &+ size {
                let offset = Int(rva - s.virtualAddress) + Int(s.rawPointer)
                return offset < data.count ? offset : nil
            }
        }
        return nil
    }

    // MARK: - Sürüm bilgisi

    private static func versionValue(_ key: String, in block: Data) -> String? {
        guard let keyData = (key + "\0").data(using: .utf16LittleEndian),
              let range = block.range(of: keyData) else { return nil }
        let keyStart = range.lowerBound - block.startIndex
        // String yapısı: wLength, wValueLength, wType, szKey… → wValueLength anahtarın 4 bayt öncesinde.
        guard keyStart >= 6, let valueLength = block.u16(at: keyStart - 4), valueLength > 0 else { return nil }
        var offset = range.upperBound - block.startIndex
        offset = (offset + 3) & ~3
        var units: [UInt16] = []
        while offset + 1 < block.count, units.count < 256, let unit = block.u16(at: offset), unit != 0 {
            units.append(unit)
            offset += 2
        }
        let text = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    // MARK: - Okuma yardımcıları

    private func u16(_ offset: Int) -> UInt16? { data.u16(at: offset) }
    private func u32(_ offset: Int) -> UInt32? { data.u32(at: offset) }
}

extension Data {
    func u16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        let i = startIndex + offset
        return UInt16(self[i]) | (UInt16(self[i + 1]) << 8)
    }

    func u32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        let i = startIndex + offset
        return UInt32(self[i]) | (UInt32(self[i + 1]) << 8) | (UInt32(self[i + 2]) << 16) | (UInt32(self[i + 3]) << 24)
    }
}

/// .exe dosyasından simgeyi çıkarıp PNG olarak önbelleğe yazar.
enum IconExtractor {
    /// Simge bulunamazsa nil döner (arayüz varsayılan bir simge gösterir).
    @discardableResult
    static func extractIcon(from executable: URL, to destination: URL) -> Bool {
        guard executable.pathExtension.lowercased() == "exe",
              let reader = PEReader(url: executable),
              let ico = reader.iconData(),
              let image = NSImage(data: ico) else { return false }
        return writePNG(image, to: destination, size: 256)
    }

    static func writePNG(_ image: NSImage, to destination: URL, size: Int) -> Bool {
        // En büyük temsili seç; böylece küçük ve büyük ekranlarda net görünür.
        let best = image.representations.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh })
        let pixels = min(size, max(best?.pixelsWide ?? size, 32))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? png.write(to: destination, options: .atomic)) != nil
    }

    /// Program adı: önce .exe içindeki ürün adı, yoksa dosya adı.
    static func displayName(for executable: URL) -> String {
        let fallback = executable.deletingPathExtension().lastPathComponent
        guard executable.pathExtension.lowercased() == "exe",
              let name = PEReader(url: executable)?.productName(),
              name.count <= 60 else { return fallback }
        let generic = ["setup", "installer", "application", "launcher", "app", "game"]
        return generic.contains(name.lowercased()) ? fallback : name
    }
}
