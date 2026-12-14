import Foundation
import CryptoKit

/// 32 bit Windows programlarının Rosetta altında rastgele çökmesini giderir.
///
/// Wine 32 bit programları 64 bit süreçte çalıştırır ve her sistem çağrısında iki kip arasında uzak atlamayla
/// (`ljmp`) geçer (wow64cpu.dll). Rosetta bu atlamada arada bir kipi değiştirmiyor: 64 bit kod 32 bit kipinde
/// (ya da tersi) çalışıyor ve program açılırken çöküyor. Yama, geçişten hemen sonra kipi denetleyen ve gerekirse
/// geçişi yineleyen 138 baytlık bir ek koyar. Kaynak ve açıklama: Support/Wow64Fix.
enum Wow64Patch {
    /// Wine 11.0_1 ile gelen özgün dosya. Başka bir sürüme dokunulmaz.
    static let originalSHA256 = "cbbf4d054d5488e19d82ea24e7c280c3408ee43b00fce708d1b559acada9d21e"
    static let patchedSHA256 = "2250e8f73e2ca3a079021e8b840a536495e1ddb08441b37e2f7c82745d6787d9"

    private static let cave = 0x1a00
    private static let caveCode = "48ba0000000040eb10904c87f44189bd9c000000e901f7ffffe8000000005a83c2e26a2b52cb48ba0000000040eb10904c87f44189bd9c000000e9dff7ffffe8000000005a83c2e26a2b52cb418b95b8000000458bb5c4000000418956fc488d1514000000891424418b95bc000000895424044c87f441ff2e48ba0000000040eb0390ebf18d6424fcc3"
    /// Giriş noktaları → ekteki karşılıkları (bu dosyada dosya konumu ile bellek adresi aynıdır).
    private static let jumps = [(0x1110, 0x1a00), (0x1214, 0x1a26), (0x1191, 0x1a4c), (0x127a, 0x1a4c)]

    static func apply() {
        for engine in [WineEngine.standard, WineEngine.d3dMetal, WineEngine.dxmt] {
            install(into: engine.root.appendingPathComponent("lib/wine/x86_64-windows", isDirectory: true))
        }
    }

    @discardableResult
    static func install(into folder: URL) -> Bool {
        let fm = FileManager.default
        let file = folder.appendingPathComponent("wow64cpu.dll")
        guard let original = try? Data(contentsOf: file), let data = patched(original) else { return false }
        let backup = folder.appendingPathComponent("wow64cpu.dll.orijinal")
        if !fm.fileExists(atPath: backup.path) { try? original.write(to: backup) }
        // Tek adımda değişir; çalışan programlar eski dosyayı kullanmayı sürdürür.
        return (try? data.write(to: file, options: .atomic)) != nil
    }

    /// Yamalı içerik; dosya beklenen özgün dosya değilse (veya zaten yamalıysa) nil.
    static func patched(_ original: Data) -> Data? {
        guard sha256(original) == originalSHA256 else { return nil }
        var bytes = [UInt8](original)
        for (from, to) in jumps {
            let distance = Int32(to - (from + 5))
            bytes.replaceSubrange(from..<from + 5, with: [0xe9] + withUnsafeBytes(of: distance.littleEndian, Array.init))
        }
        let code = stride(from: 0, to: caveCode.count, by: 2).compactMap { i -> UInt8? in
            let start = caveCode.index(caveCode.startIndex, offsetBy: i)
            return UInt8(caveCode[start..<caveCode.index(start, offsetBy: 2)], radix: 16)
        }
        bytes.replaceSubrange(cave..<cave + code.count, with: code)
        // .text bölümünün bellekteki boyutunu eki kapsayacak şekilde büyüt.
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        let pe = u16(60)
        let section = pe + 24 + u16(pe + 20)
        bytes.replaceSubrange(section + 8..<section + 12, with: [0x00, 0x10, 0x00, 0x00])
        let result = Data(bytes)
        return sha256(result) == patchedSHA256 ? result : nil
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
