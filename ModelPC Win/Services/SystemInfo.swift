import Foundation
import Darwin

enum SystemInfo {
    /// Uygulama Rosetta altında çalışsa bile gerçek donanımı bildirir.
    static let isAppleSilicon: Bool = {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }()

    static var isMacOS14OrLater: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0))
    }

    /// D3DMetal (Game Porting Toolkit) yalnızca Apple Silicon + macOS 14 ve sonrasında çalışır.
    static var supportsD3DMetal: Bool { isAppleSilicon && isMacOS14OrLater }

    /// DXMT v0.81 dosyaları macOS 15 için derlenmiştir; Intel Mac'lerde denenmedi.
    static var supportsDXMT: Bool {
        isAppleSilicon && ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))
    }

    /// Uygulama verilerinin bulunduğu diskte kullanılabilir boş alan (bayt).
    static var freeDiskSpace: Int64 {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                      .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return Int64(values?.volumeAvailableCapacity ?? Int.max)
    }

    /// Boş alan yetersizse kullanıcıya gösterilecek Türkçe açıklama, yeterliyse nil.
    static func diskSpaceProblem(needed: Int64, for purpose: String) -> String? {
        let free = freeDiskSpace
        guard free < needed else { return nil }
        return "Mac'inizde yalnızca \(free.readableSize) boş alan kaldı. \(purpose) için en az \(needed.readableSize) gerekir.\n\nDiskiniz dolduğunda Windows programları (özellikle Steam gibi kendini güncelleyenler) dosyalarını yazamaz ve açılmadan kapanır. Sistem Ayarları ▸ Genel ▸ Depolama bölümünden yer açıp yeniden deneyin."
    }

    static let gigabyte: Int64 = 1_000_000_000
}

/// Apple Silicon'da Intel (x86_64) kodunu çalıştıran çeviri katmanı.
/// Wine'ın macOS sürümleri Intel için derlendiğinden M serisi Mac'lerde Rosetta 2 şarttır.
enum Rosetta {
    static var isRequired: Bool { SystemInfo.isAppleSilicon }

    static func isInstalled() -> Bool {
        guard isRequired else { return true }
        if FileManager.default.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime") {
            return true
        }
        // Yedek kontrol: sistemdeki evrensel bir aracı Intel kipinde çalıştırmayı dene.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        process.arguments = ["-x86_64", "/usr/bin/true"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// macOS'in kendi yönetici parolası penceresini göstererek Rosetta 2'yi kurar.
    /// Kullanıcı Terminal'e dokunmaz; parola isteğini macOS gösterir.
    static func install() async throws {
        let command = "/usr/sbin/softwareupdate --install-rosetta --agree-to-license"
        let prompt = "ModelPC Win, Windows programlarını çalıştırabilmek için Rosetta 2'yi kurmak istiyor."
        let script = "do shell script \"\(command)\" with prompt \"\(prompt)\" with administrator privileges"
        let result = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/osascript"), arguments: ["-e", script])
        if result.status != 0 {
            if result.output.contains("-128") {
                throw AppError("Rosetta 2 kurulumu iptal edildi.")
            }
            throw AppError("Rosetta 2 kurulamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.\n\n\(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        guard isInstalled() else {
            throw AppError("Rosetta 2 kurulumu tamamlanmış görünüyor ama doğrulanamadı. Mac'inizi yeniden başlatıp tekrar deneyin.")
        }
    }
}
