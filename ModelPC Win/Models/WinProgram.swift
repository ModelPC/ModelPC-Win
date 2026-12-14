import Foundation

// MARK: - Program ayarları

enum WindowsVersion: String, Codable, CaseIterable, Identifiable {
    case win7, win10, win11

    var id: String { rawValue }

    var title: String {
        switch self {
        case .win7: return "Windows 7"
        case .win10: return "Windows 10"
        case .win11: return "Windows 11"
        }
    }

    /// Wine'ın `winecfg -v` komutunun beklediği ad.
    var wineName: String { rawValue }
}

enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    /// Program, normal Mac pencereleri içinde açılır. Tam ekran isteyen programlar ekranı ele geçirmez.
    case window
    /// Tam ekran isteyen programlar (genelde oyunlar) ekranın tamamını kullanır, çözünürlüğü değiştirebilir.
    case fullscreen
    /// Program, boyutu sabit tek bir pencerenin içinde çalışır (sanal masaüstü).
    case fixedWindow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .window: return "Pencerede"
        case .fullscreen: return "Tam ekran"
        case .fixedWindow: return "Sabit boyutlu pencere"
        }
    }

    var detail: String {
        switch self {
        case .window:
            return "Program normal Mac pencerelerinde açılır. Çoğu uygulama için en iyisidir."
        case .fullscreen:
            return "Tam ekran isteyen programlar (çoğunlukla oyunlar) ekranın tamamını kullanır."
        case .fixedWindow:
            return "Program, aşağıdaki boyutta tek bir pencerenin içinde çalışır. Tam ekranı zorlayan oyunlar için kullanışlıdır."
        }
    }
}

enum GraphicsBackend: String, Codable, CaseIterable, Identifiable {
    /// Wine'ın kendi DirectX → OpenGL/Vulkan çevirisi.
    case standard
    /// DirectX 10/11 → Vulkan → Metal (DXVK + MoltenVK).
    case dxvk
    /// Apple'ın Game Porting Toolkit'indeki DirectX 11/12 → Metal çevirisi.
    case d3dMetal
    /// DirectX 10/11 → Metal (açık kaynaklı DXMT).
    case dxmt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Varsayılan"
        case .dxvk: return "DXVK (DirectX 10/11)"
        case .d3dMetal: return "D3DMetal (DirectX 11/12)"
        case .dxmt: return "DXMT (DirectX 10/11, deneysel)"
        }
    }

    var detail: String {
        switch self {
        case .standard:
            return "Uygulamaların ve eski oyunların çoğu için uygundur."
        case .dxvk:
            return "DirectX 10/11 oyunlarında daha yüksek performans sağlayabilir. Önce “Ek bileşenler” bölümünden DXVK'yı kurun."
        case .d3dMetal:
            return "Apple'ın oyun çeviri katmanı. Yalnızca Apple Silicon Mac'lerde ve macOS 14 veya sonrasında çalışır. Önce “Ek bileşenler” bölümünden etkinleştirin."
        case .dxmt:
            return "DirectX 10/11'i doğrudan Metal'e çevirir. Deneyseldir: “Varsayılan” ile açılmayan oyunlarda deneyin. Apple Silicon ve macOS 15 gerekir. DirectX 12 oyunlarında işe yaramaz. Kurulumdan sonraki ilk açılış yarım dakika sürebilir."
        }
    }
}

struct ProgramSettings: Codable, Hashable {
    var windowsVersion: WindowsVersion = .win10
    var displayMode: DisplayMode = .window
    var fixedWindowWidth: Int = 1280
    var fixedWindowHeight: Int = 800
    var retinaMode: Bool = false
    var arguments: String = ""
    var graphics: GraphicsBackend = .standard
    /// Disk yolu ("/Volumes/…") → programa açık mı. Burada olmayan diskler varsayılana uyar (bkz. `DiskAccess`).
    var disks: [String: Bool] = [:]

    init() {}

    /// Ortamın (Windows alanının) kayıt defterine yazılması gereken ayarların özeti.
    /// Değiştiğinde, program başlatılmadan önce ayarlar yeniden uygulanır.
    var environmentSignature: String {
        // Sondaki sayı, her alana uygulanan ortak ayarlar değişince artırılır (2: çökme penceresi kapalı).
        "\(windowsVersion.rawValue)|\(displayMode.rawValue)|\(retinaMode)|2"
    }

    // Eski kayıt dosyalarında eksik alan olsa bile açılabilsin diye elle çözümlüyoruz.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        windowsVersion = try c.decodeIfPresent(WindowsVersion.self, forKey: .windowsVersion) ?? .win10
        displayMode = try c.decodeIfPresent(DisplayMode.self, forKey: .displayMode) ?? .window
        fixedWindowWidth = try c.decodeIfPresent(Int.self, forKey: .fixedWindowWidth) ?? 1280
        fixedWindowHeight = try c.decodeIfPresent(Int.self, forKey: .fixedWindowHeight) ?? 800
        retinaMode = try c.decodeIfPresent(Bool.self, forKey: .retinaMode) ?? false
        arguments = try c.decodeIfPresent(String.self, forKey: .arguments) ?? ""
        // Daha yeni bir sürümün eklediği bilinmeyen bir değer bütün listenin okunmasını engellemesin.
        graphics = (try? c.decodeIfPresent(GraphicsBackend.self, forKey: .graphics)) ?? .standard
        disks = try c.decodeIfPresent([String: Bool].self, forKey: .disks) ?? [:]
    }
}

// MARK: - Ek bileşenler

enum AddOn: String, Codable, CaseIterable, Identifiable {
    case visualCpp
    case dotNet8
    case dotNet10
    case dxvk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .visualCpp: return "Visual C++ 2015–2022 çalışma zamanı"
        case .dotNet8: return ".NET 8 Masaüstü çalışma zamanı"
        case .dotNet10: return ".NET 10 Masaüstü çalışma zamanı"
        case .dxvk: return "DXVK (DirectX 10/11 hızlandırma)"
        }
    }

    var detail: String {
        switch self {
        case .visualCpp:
            return "Pek çok program ve oyun bunu ister (msvcp140, vcruntime140 hataları). Microsoft'tan indirilir."
        case .dotNet8:
            return ".NET 8 ile yazılmış programlar için. Microsoft'tan indirilir."
        case .dotNet10:
            return ".NET 10 ile yazılmış programlar için. Microsoft'tan indirilir."
        case .dxvk:
            return "DirectX 10/11 oyunlarını Vulkan/Metal üzerinden çalıştırır. Kurduktan sonra Grafik ayarından “DXVK”yı seçin."
        }
    }

    var symbol: String {
        switch self {
        case .visualCpp: return "shippingbox"
        case .dotNet8, .dotNet10: return "square.stack.3d.up"
        case .dxvk: return "gamecontroller"
        }
    }
}

// MARK: - Program ve ortam kayıtları

struct WinProgram: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var executablePath: String
    var environmentID: UUID
    var settings: ProgramSettings = ProgramSettings()
    var addedAt: Date = Date()
    var lastRunFailed: Bool = false
    var lastRunAt: Date?

    init(name: String, executablePath: String, environmentID: UUID) {
        self.name = name
        self.executablePath = executablePath
        self.environmentID = environmentID
        self.settings = AppPreferences.newProgramSettings
    }

    var executableURL: URL { URL(fileURLWithPath: executablePath) }

    var isMSI: Bool { executableURL.pathExtension.lowercased() == "msi" }

    /// Alana uygulanacak ayarlar. Steam'de Retina her zaman kapalıdır: ayar tüm alana uygulanır ve tam ekran
    /// oyunların görüntüsü iki kat büyüyüp ekrandan taşar.
    var effectiveSettings: ProgramSettings {
        var result = settings
        if SteamSupport.isSteam(executableURL) { result.retinaMode = false }
        return result
    }

    var executableExists: Bool { FileManager.default.fileExists(atPath: executablePath) }

    var logURL: URL { AppPaths.logs.appendingPathComponent("\(id.uuidString).log") }

    var iconURL: URL { AppPaths.icons.appendingPathComponent("\(id.uuidString).png") }
}

/// Bir programın (veya bir kurulumdan gelen programların) kendine ait Windows alanı.
/// Teknik karşılığı Wine "prefix"idir; kullanıcıya bu terim gösterilmez.
struct WinEnvironment: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var isReady: Bool = false
    var addOns: Set<AddOn> = []
    var appliedSignature: String?

    init() {}

    var prefixURL: URL { AppPaths.environments.appendingPathComponent(id.uuidString, isDirectory: true) }
    var driveC: URL { prefixURL.appendingPathComponent("drive_c", isDirectory: true) }
    var setupLogURL: URL { AppPaths.logs.appendingPathComponent("ortam-\(id.uuidString).log") }
}
