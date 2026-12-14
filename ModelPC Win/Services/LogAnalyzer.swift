import Foundation

struct Diagnosis: Identifiable, Hashable {
    enum Severity: Int, Comparable {
        case info = 0, warning = 1, fatal = 2
        static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    var id: String { title }
    let severity: Severity
    let title: String
    let explanation: String
    /// Sorunu çözebilecek, tek tıkla kurulabilen ek bileşen.
    var addOn: AddOn? = nil
    /// Önerilen grafik ayarı değişikliği.
    var suggestedGraphics: GraphicsBackend? = nil
}

/// Wine çıktısındaki yaygın hataları tanıyıp anlaşılır Türkçe açıklamalara çevirir.
enum LogAnalyzer {
    static func analyze(_ log: String, exitCode: Int32?) -> [Diagnosis] {
        let lower = log.lowercased()
        var found: [Diagnosis] = []
        func add(_ d: Diagnosis) { if !found.contains(where: { $0.title == d.title }) { found.append(d) } }

        // 1) Eksik DLL dosyaları
        for dll in missingLibraries(in: log) {
            add(diagnosis(forMissingLibrary: dll))
        }

        // 2) .NET (modern) çalışma zamanı eksik
        if lower.contains("you must install or update .net") || lower.contains("to run this application, you must install .net")
            || lower.contains("hostfxr") || lower.contains("microsoft.windowsdesktop.app") || lower.contains("microsoft.netcore.app") {
            let major = firstMatch(#"(?:Microsoft\.WindowsDesktop\.App|Microsoft\.NETCore\.App)',? version '(\d+)"#, in: log) ?? ""
            switch major {
            case "8":
                add(Diagnosis(severity: .fatal, title: ".NET 8 gerekli",
                              explanation: "Bu program .NET 8 ile yazılmış ve bu çalışma zamanı kurulu değil.",
                              addOn: .dotNet8))
            case "10":
                add(Diagnosis(severity: .fatal, title: ".NET 10 gerekli",
                              explanation: "Bu program .NET 10 ile yazılmış ve bu çalışma zamanı kurulu değil.",
                              addOn: .dotNet10))
            case "":
                add(Diagnosis(severity: .fatal, title: ".NET çalışma zamanı gerekli",
                              explanation: "Bu program Microsoft .NET gerektiriyor. Önce .NET 8'i, olmazsa .NET 10'u kurmayı deneyin.",
                              addOn: .dotNet8))
            default:
                add(Diagnosis(severity: .fatal, title: ".NET \(major) gerekli",
                              explanation: "Bu program .NET \(major) gerektiriyor. Bu sürüm tek tıkla sunulmuyor; programın daha yeni bir sürümü varsa onu deneyin."))
            }
        }

        // 3) Eski .NET Framework
        if lower.contains("wine mono is not installed") || (lower.contains("err:mscoree") && !lower.contains("hostfxr")) {
            add(Diagnosis(severity: .warning, title: ".NET Framework uyumluluğu",
                          explanation: "Program .NET Framework kullanıyor. ModelPC Win, açık kaynaklı uyumlu bir sürümü otomatik olarak sağlar ancak bazı programlar (özellikle WPF arayüzlü olanlar) tam çalışmayabilir."))
        }

        // 4) Geçersiz / desteklenmeyen dosya
        if lower.contains("bad exe format") || lower.contains("not a valid win32 application")
            || lower.contains("c00000bb") || lower.contains("16-bit") {
            add(Diagnosis(severity: .fatal, title: "Desteklenmeyen program türü",
                          explanation: "Bu dosya geçerli bir Windows programı değil ya da desteklenmeyen bir türde (ör. 16 bit çok eski program veya yalnızca ARM işlemcili Windows için derlenmiş program)."))
        }

        // 5) Hile koruma (anti-cheat)
        let antiCheat = ["easyanticheat", "battleye", "beservice", "vgk.sys", "vanguard", "xigncode", "nprotect",
                         "gameguard", "ace-base", "faceit", "ricochet", "punkbuster", "mhyprot", "denuvo anti-cheat"]
        if let hit = antiCheat.first(where: lower.contains) {
            add(Diagnosis(severity: .fatal, title: "Hile koruma sistemi algılandı",
                          explanation: "Programın kullandığı hile koruma sistemi (\(hit)) Windows çekirdeğine sürücü yükler. Bu tür korumalar Wine ve dolayısıyla ModelPC Win altında çalışmaz; bu bir ayarla düzeltilemez."))
        }

        // 6) Sürücü gerektiren yazılım
        if lower.contains("ntoskrnl.exe") || (lower.contains(".sys") && (lower.contains("err:service") || lower.contains("driver"))) {
            add(Diagnosis(severity: .fatal, title: "Windows sürücüsü gerekiyor",
                          explanation: "Program bir Windows sürücüsü (.sys) yüklemeye çalışıyor. Donanım sürücüleri, kopya koruma sürücüleri ve benzerleri macOS üzerinde çalışamaz."))
        }

        // 7) Çökme
        if lower.contains("unhandled page fault") || lower.contains("unhandled exception") || lower.contains("stack overflow")
            || lower.contains("c0000005") {
            add(Diagnosis(severity: .fatal, title: "Program çöktü",
                          explanation: "Program çalışırken beklenmedik bir hatayla kapandı. Farklı bir Windows sürümü seçmeyi, Visual C++ bileşenini kurmayı veya grafik ayarını değiştirmeyi deneyin.",
                          addOn: lower.contains("msvcp") || lower.contains("vcruntime") ? .visualCpp : nil))
        }

        // 8) Grafik: Vulkan / DXVK
        if lower.contains("vkcreateinstance") || lower.contains("err:vulkan") || lower.contains("required vulkan extension")
            || (lower.contains("dxvk") && (lower.contains("failed") || lower.contains("err:"))) || lower.contains("[mvk-error]") {
            add(Diagnosis(severity: .warning, title: "Grafik hızlandırma başlatılamadı",
                          explanation: "Vulkan/DXVK katmanı bu programla çalışmadı. Ayarlar > Grafik bölümünden “Varsayılan”ı seçip yeniden deneyin.",
                          suggestedGraphics: .standard))
        }

        // DXMT: çizim yüzeyi oluşturulamadı
        if lower.contains("failed to create metal view") {
            add(Diagnosis(severity: .fatal, title: "DXMT bu programda görüntü oluşturamadı",
                          explanation: "Program DXMT ile çalışmıyor. Ayarlar > Grafik bölümünden “Varsayılan”ı seçip yeniden deneyin.",
                          suggestedGraphics: .standard))
        }

        // 9) DirectX 12
        if (lower.contains("d3d12") && (lower.contains("not found") || lower.contains("failed") || lower.contains("err:")))
            || lower.contains("vkd3d") && lower.contains("err") {
            add(Diagnosis(severity: .warning, title: "DirectX 12 gerekiyor olabilir",
                          explanation: SystemInfo.supportsD3DMetal
                              ? "DirectX 12 kullanan oyunlar en iyi D3DMetal ile çalışır. Ek bileşenlerden D3DMetal'i ekleyip Grafik ayarını “D3DMetal” yapın."
                              : "Bu program DirectX 12 istiyor olabilir. DirectX 12 desteği bu Mac'te sınırlıdır.",
                          suggestedGraphics: SystemInfo.supportsD3DMetal ? .d3dMetal : nil))
        }

        // 10) OpenGL
        if lower.contains("err:wgl") || lower.contains("wglcreatecontext") && lower.contains("fail") {
            add(Diagnosis(severity: .warning, title: "OpenGL sorunu",
                          explanation: "macOS, OpenGL'in yalnızca eski bir sürümünü destekler. OpenGL 4.2 ve üstünü isteyen programlar çalışmayabilir."))
        }

        // 11) Dosya bulunamadı
        if lower.contains("wine: cannot find") || lower.contains("could not find the file") || lower.contains("file not found") && lower.contains("wine:") {
            add(Diagnosis(severity: .fatal, title: "Dosya bulunamadı",
                          explanation: "Program dosyası taşınmış, silinmiş veya harici bir diskte olabilir. Programı listeden kaldırıp yeniden ekleyin."))
        }

        // 12) Ortam bozulması
        if lower.contains("could not load kernel32.dll") || lower.contains("wine client error") || lower.contains("could not load ntdll")
            || lower.contains("wineserver: could not") {
            add(Diagnosis(severity: .fatal, title: "Windows alanı bozulmuş olabilir",
                          explanation: "Programın Windows alanı düzgün başlatılamadı. Programı kaldırıp (verilerini silerek) yeniden eklemeyi deneyin."))
        }

        // 13) Rosetta
        if lower.contains("bad cpu type") || lower.contains("rosetta") && lower.contains("not") {
            add(Diagnosis(severity: .fatal, title: "Rosetta 2 gerekli",
                          explanation: "Windows uyumluluk motoru Intel işlemciler için derlenmiştir ve M serisi Mac'lerde Rosetta 2 gerektirir. Uygulamayı yeniden başlatıp kurulum sihirbazından Rosetta 2'yi kurun."))
        }

        // 14) Disk dolu
        if lower.contains("no space left on device") || lower.contains("disk full")
            || SystemInfo.freeDiskSpace < 2 * SystemInfo.gigabyte {
            add(Diagnosis(severity: .fatal, title: "Disk dolu",
                          explanation: "Mac'inizde yalnızca \(SystemInfo.freeDiskSpace.readableSize) boş alan var. Programlar dosyalarını yazamadığı için açılmadan kapanabilir. Sistem Ayarları ▸ Genel ▸ Depolama bölümünden yer açıp yeniden deneyin."))
        }

        // 14b) Steam kendini güncelleyemedi
        if lower.contains("couldn't update") || lower.contains("failed to unzip") || lower.contains("paket dosyası çıkartılamadı") {
            add(Diagnosis(severity: .fatal, title: "Steam kendini güncelleyemedi",
                          explanation: "Steam ilk açılışta yaklaşık 250 MB güncelleme indirip açar; bunun için diskte en az 2–3 GB boş alan ve internet bağlantısı gerekir. Yer açtıktan sonra Steam'i yeniden çalıştırın. Sorun sürerse Steam'i kaldırıp yeniden kurun."))
        }

        // 15) Eksik COM bileşeni
        if lower.contains("class not registered") || lower.contains("80040154") || lower.contains("regdb_e_classnotreg") {
            add(Diagnosis(severity: .warning, title: "Eksik Windows bileşeni",
                          explanation: "Program, Wine'da bulunmayan bir Windows bileşenini kullanmaya çalıştı. Program kısmen çalışabilir veya bazı özellikleri devre dışı kalabilir."))
        }

        // 16) Ağ / sertifika
        if lower.contains("err:winhttp") || lower.contains("err:wininet") || lower.contains("certificate verify") || lower.contains("schannel") && lower.contains("err") {
            add(Diagnosis(severity: .info, title: "İnternet bağlantısı sorunu",
                          explanation: "Program internete bağlanırken sorun yaşadı. Lisans veya oturum açma isteyen programlarda bu, açılışı engelleyebilir."))
        }

        // 17) Windows sürümü
        if lower.contains("requires windows") || lower.contains("unsupported operating system") || lower.contains("windows version") && lower.contains("not supported") {
            add(Diagnosis(severity: .warning, title: "Windows sürümü uyumsuz",
                          explanation: "Program farklı bir Windows sürümü istiyor olabilir. Ayarlar'dan Windows sürümünü değiştirip yeniden deneyin."))
        }

        // 18) Steam / tarayıcı tabanlı başlatıcılar
        if lower.contains("steamwebhelper") || lower.contains("cefsharp") || lower.contains("libcef") && lower.contains("err") {
            add(Diagnosis(severity: .warning, title: "Tarayıcı tabanlı arayüz sorunu",
                          explanation: "Programın gömülü tarayıcı bileşeni (Chromium/CEF) Wine altında sorun çıkarabilir. Pencere boş görünebilir veya açılmayabilir."))
        }

        // Hiçbir şey tanınmadıysa ama program hata koduyla kapandıysa
        if !found.contains(where: { $0.severity == .fatal }), let exitCode, exitCode != 0 {
            add(Diagnosis(severity: .warning, title: "Program beklenmedik şekilde kapandı",
                          explanation: "Program \(exitCode) koduyla kapandı. Aşağıdaki teknik günlük, sorunu araştırmak için kullanılabilir. Windows sürümünü değiştirmek veya Visual C++ bileşenini kurmak çoğu zaman işe yarar."))
        }

        return found.sorted { $0.severity > $1.severity }
    }

    /// "Library X.dll (which is needed by …) not found" satırlarındaki DLL adları.
    static func missingLibraries(in log: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"Library ([A-Za-z0-9_.\-]+\.dll) \(which is needed by (?:L"([^"]*)")?"#) else { return [] }
        // Programların yalnızca donanım bilgisi toplamak için açtığı yardımcı araçlar: DLL'leri eksik olsa da program çalışır.
        let harmlessNeeders = ["gldriverquery", "vulkandriverquery", "steamerrorreporter", "crashhandler", "steamsysinfo"]
        var names: [String] = []
        let range = NSRange(log.startIndex..., in: log)
        for match in regex.matches(in: log, range: range) {
            if let needer = Range(match.range(at: 2), in: log) {
                let module = String(log[needer]).lowercased()
                if harmlessNeeders.contains(where: module.contains) { continue }
            }
            if let r = Range(match.range(at: 1), in: log) {
                let name = String(log[r]).lowercased()
                if !names.contains(name) { names.append(name) }
            }
        }
        return names
    }

    private static func diagnosis(forMissingLibrary dll: String) -> Diagnosis {
        let base = dll.replacingOccurrences(of: ".dll", with: "")
        let vc14 = ["msvcp140", "vcruntime140", "concrt140", "vcomp140", "vccorlib140", "mfc140", "vcamp140", "ucrtbased"]
        if vc14.contains(where: base.hasPrefix) {
            return Diagnosis(severity: .fatal, title: "Visual C++ çalışma zamanı eksik",
                             explanation: "Program, Microsoft Visual C++ kitaplıklarına (\(dll)) ihtiyaç duyuyor. Aşağıdaki düğmeyle tek tıkla kurabilirsiniz.",
                             addOn: .visualCpp)
        }
        let oldVC = ["msvcr80", "msvcp80", "msvcr90", "msvcp90", "msvcr100", "msvcp100", "msvcr110", "msvcp110",
                     "msvcr120", "msvcp120", "mfc80", "mfc90", "mfc100", "mfc110", "mfc120"]
        if oldVC.contains(where: base.hasPrefix) {
            return Diagnosis(severity: .fatal, title: "Eski Visual C++ çalışma zamanı eksik",
                             explanation: "Program, Visual C++ 2005–2013 kitaplıklarından birine (\(dll)) ihtiyaç duyuyor. Bu sürümler tek tıkla sunulmuyor; programın kendi klasöründe “vcredist” kurulum dosyası varsa onu ModelPC Win ile aynı programın alanına kurmayı deneyin.")
        }
        let directX = ["d3dx9_", "d3dx10", "d3dx11", "d3dcompiler_4", "xinput1_", "xaudio2_", "x3daudio", "xapofx", "d3dcsx"]
        if directX.contains(where: base.hasPrefix) {
            return Diagnosis(severity: .fatal, title: "DirectX ek kitaplığı eksik",
                             explanation: "Program, eski DirectX ek kitaplıklarından birine (\(dll)) ihtiyaç duyuyor. Oyunun kendi klasöründeki “DirectX” kurulumunu (DXSETUP.exe) aynı programın alanına kurmayı deneyin.")
        }
        if base == "mscoree" {
            return Diagnosis(severity: .fatal, title: ".NET Framework eksik",
                             explanation: "Program .NET Framework gerektiriyor ve uyumluluk katmanı yüklenemedi. Programı kaldırıp yeniden eklemek çoğu zaman sorunu çözer.")
        }
        if base == "d3d12" || base == "d3d12core" || base == "dxcore" {
            return Diagnosis(severity: .fatal, title: "DirectX 12 gerekiyor",
                             explanation: SystemInfo.supportsD3DMetal
                                 ? "Bu program DirectX 12 istiyor. Ek bileşenlerden D3DMetal'i ekleyip Grafik ayarını “D3DMetal” yapın."
                                 : "Bu program DirectX 12 istiyor; bu Mac'te DirectX 12 desteği sınırlıdır.",
                             suggestedGraphics: SystemInfo.supportsD3DMetal ? .d3dMetal : nil)
        }
        return Diagnosis(severity: .fatal, title: "Gerekli dosya eksik: \(dll)",
                         explanation: "Program, bulunamayan “\(dll)” dosyasına ihtiyaç duyuyor. Program eksik kurulmuş olabilir ya da Wine'ın sağlamadığı bir Windows bileşeni gerektiriyor olabilir.")
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}
