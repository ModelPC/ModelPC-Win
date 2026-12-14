import Foundation

/// Uygulama geneli tercihler (UserDefaults). Ayarlar penceresinden değiştirilir.
enum AppPreferences {
    enum Key {
        static let defaultWindowsVersion = "defaultWindowsVersion"
        static let defaultDisplayMode = "defaultDisplayMode"
        static let defaultRetina = "defaultRetina"
        static let detectInstallers = "detectInstallers"
        static let confirmStopOnQuit = "confirmStopOnQuit"
        static let showDockBadge = "showDockBadge"
        static let showProgramBar = "showProgramBar"
        static let librarySort = "librarySort"
        static let desktopWallpaper = "desktopWallpaper"
        static let desktopResolution = "desktopResolution"
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.defaultWindowsVersion: WindowsVersion.win10.rawValue,
            Key.defaultDisplayMode: DisplayMode.window.rawValue,
            Key.defaultRetina: false,
            Key.detectInstallers: true,
            Key.confirmStopOnQuit: true,
            Key.showDockBadge: true,
            Key.showProgramBar: true,
            Key.librarySort: LibrarySort.added.rawValue,
            Key.desktopWallpaper: DesktopWallpaper.windowsBlue.rawValue,
            Key.desktopResolution: DesktopResolution.wxga800.rawValue,
        ])
    }

    /// Yeni eklenen programların başlangıç ayarları.
    static var newProgramSettings: ProgramSettings {
        let defaults = UserDefaults.standard
        var settings = ProgramSettings()
        settings.windowsVersion = WindowsVersion(rawValue: defaults.string(forKey: Key.defaultWindowsVersion) ?? "") ?? .win10
        settings.displayMode = DisplayMode(rawValue: defaults.string(forKey: Key.defaultDisplayMode) ?? "") ?? .window
        settings.retinaMode = defaults.bool(forKey: Key.defaultRetina)
        return settings
    }

    static var detectInstallers: Bool { UserDefaults.standard.bool(forKey: Key.detectInstallers) }
    static var confirmStopOnQuit: Bool { UserDefaults.standard.bool(forKey: Key.confirmStopOnQuit) }
    static var showDockBadge: Bool { UserDefaults.standard.bool(forKey: Key.showDockBadge) }
}

/// Ana ekrandaki programların sıralaması.
enum LibrarySort: String, CaseIterable, Identifiable {
    case added
    case name
    case recent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .added: return "Eklenme sırası"
        case .name: return "Ad"
        case .recent: return "Son kullanılan"
        }
    }

    func areInIncreasingOrder(_ a: WinProgram, _ b: WinProgram) -> Bool {
        switch self {
        case .added:
            return a.addedAt < b.addedAt
        case .name:
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        case .recent:
            // Hiç çalıştırılmamışlar sona, kendi aralarında ada göre.
            switch (a.lastRunAt, b.lastRunAt) {
            case let (x?, y?) where x != y: return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }
}

/// Masaüstü penceresinin arka plan teması.
enum DesktopWallpaper: String, CaseIterable, Identifiable {
    case windowsBlue
    case midnight
    case emerald
    case graphite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .windowsBlue: return "Windows Mavisi"
        case .midnight: return "Gece Laciverti"
        case .emerald: return "Zümrüt Yeşili"
        case .graphite: return "Grafit Koyu"
        }
    }
}

/// Wine Sanal Masaüstü (explorer.exe /desktop) çözünürlük seçenekleri.
enum DesktopResolution: String, CaseIterable, Identifiable {
    case xga768 = "1024x768"
    case hd720 = "1280x720"
    case wxga800 = "1280x800"
    case hd900 = "1600x900"
    case fhd1080 = "1920x1080"

    var id: String { rawValue }

    var dimensions: (width: Int, height: Int) {
        switch self {
        case .xga768: return (1024, 768)
        case .hd720: return (1280, 720)
        case .wxga800: return (1280, 800)
        case .hd900: return (1600, 900)
        case .fhd1080: return (1920, 1080)
        }
    }

    var title: String {
        let d = dimensions
        switch self {
        case .xga768: return "\(d.width) × \(d.height) (4:3)"
        case .hd720: return "\(d.width) × \(d.height) (HD)"
        case .wxga800: return "\(d.width) × \(d.height) (16:10)"
        case .hd900: return "\(d.width) × \(d.height)"
        case .fhd1080: return "\(d.width) × \(d.height) (Full HD)"
        }
    }

    var shortTitle: String {
        let d = dimensions
        return "\(d.width)×\(d.height)"
    }
}
