# ModelPC Win

Windows programlarını (.exe, .msi) macOS'ta çalıştıran, Swift + SwiftUI ile yazılmış yerel bir Mac uygulaması.
Arka planda **Wine** kullanır; uygulama Wine'ı kendisi indirir, kurar ve yönetir. Kullanıcı Terminal'e, Homebrew'a
veya başka bir araca hiç dokunmaz.

- Apple Silicon (M serisi) ve Intel Mac'lerde çalışır (evrensel ikili: `arm64` + `x86_64`).
- En düşük sistem: **macOS 13 Ventura**. (D3DMetal için macOS 14 + Apple Silicon gerekir.)
- Arayüzün tamamı Türkçedir; açık ve koyu temayı destekler.
- **Mağaza:** 7-Zip, Notepad++, VLC, VS Code gibi ücretsiz programları resmi kaynaklarından indirip kurar; Steam oyunlarını Steam'de açar.
- **Steam desteği:** siyah pencere sorununu giderir; harici diskleri ve bağlı NAS paylaşımlarını Steam'e gösterir.
- **Masaüstü penceresi:** programları Başlat menüsü ve görev çubuğu olan ayrı bir pencereden açar; Wine Sanal Masaüstü'nü başlatır (⌥⌘D).

## İndirme ve kurulum

1. [Releases](https://github.com/ModelPC/ModelPC-Win/releases/latest) sayfasından en yeni `.dmg` dosyasını indirip açın.
2. **ModelPC Win**'i **Uygulamalar** kısayolunun üzerine sürükleyin.
3. Uygulama Apple tarafından notarize edilmediği için ilk açılışta uyarı çıkar: Sistem Ayarları ▸ Gizlilik ve Güvenlik ▸ **Yine de Aç**.
4. İlk açılış sihirbazı Wine'ı (~185 MB) indirip kurar.

ModelPC Win; Valve, Microsoft, Apple veya mağazada adı geçen diğer şirketlerle bağlantılı değildir.

---

## 1. Proje yapısı

```
ModelPC Win/
├── Support/
│   ├── Info.plist                    Uygulama adı, "Birlikte aç" dosya türleri, izin açıklamaları
│   ├── ModelPCWin.entitlements       Sanal alan (App Sandbox) KAPALI
│   ├── paketle.sh                    Sürümü yükseltir, derler ve .dmg paketler
│   ├── MoltenVK/                     Düzeltilmiş MoltenVK'nin kaynağı ve derleme adımları
│   ├── DXMT/                         DXMT köprüsünün kaynağı ve çizim testi
│   └── SteamWebHelperWrapper/        Steam sarmalayıcısının kaynağı (wrapper.c + minilink.py)
├── ModelPC Win/
│   ├── App/
│   │   ├── ModelPCWinApp.swift       @main, pencere, menü çubuğu, AppDelegate ("Birlikte aç", çıkışta durdurma)
│   │   ├── AppModel.swift            Merkezi durum, kalıcılık, program ekleme/kaldırma, Windows alanı hazırlama
│   │   ├── AppModel+Run.swift        Çalıştırma, Durdur, başlatma komutu, hata tespiti
│   │   ├── AppModel+Install.swift    "Kur" akışı (setup.exe / .msi → kurulan programı bulma)
│   │   ├── AppModel+AddOns.swift     Ek bileşen ve D3DMetal kurulumu
│   │   ├── AppModel+Store.swift      Mağazadan indirme ve kurma, oyunları Steam'de açma
│   │   ├── AppModel+StorageLocation.swift  Windows alanlarını başka diske taşıma
│   │   └── AppModel+Dock.swift       Dock'a ekle/kaldır, Dock menüsü, Dock rozeti, kısayoldan çalıştırma
│   ├── Models/
│   │   └── WinProgram.swift          Program, ayarlar, Windows alanı ve ek bileşen modelleri
│   ├── Services/
│   │   ├── AppPaths.swift            Klasörler, Mac ↔ Windows yol dönüşümü ve sürücü harfleri
│   │   ├── SystemInfo.swift          Apple Silicon algılama, Rosetta 2 denetimi ve kurulumu
│   │   ├── ProcessRunner.swift       Harici komut çalıştırma, argüman bölme, günlüğe ekleme
│   │   ├── Downloader.swift          İlerlemeli indirme + SHA-256 doğrulama
│   │   ├── WineEngine.swift          Sabitlenmiş Wine sürümü/kaynağı, Wine ortam değişkenleri
│   │   ├── WineInstaller.swift       Wine'ı indirme, açma, yerleştirme, doğrulama
│   │   ├── EnvironmentService.swift  Windows alanı oluşturma, Windows sürümü/Retina/görüntü ayarları
│   │   ├── AddOnInstaller.swift      Visual C++, .NET 8/10, DXVK, D3DMetal (GPTK)
│   │   ├── PEReader.swift            .exe içinden simge ve ürün adı okuma (dosya çalıştırılmaz)
│   │   ├── InstallScanner.swift      .lnk kısayol okuma, kurulumdan sonra yeni programları bulma
│   │   ├── LogAnalyzer.swift         Wine çıktısındaki yaygın hatalar → Türkçe açıklama
│   │   ├── StoreCatalog.swift        Mağaza listesi ve en yeni sürümü bulan çözümleyici
│   │   ├── SteamSupport.swift        Steam arayüzünün çizilmesi için sarmalayıcı ve seçenekler
│   │   ├── SteamLaunchOptions.swift  Oyunlara gereken başlatma seçenekleri (CS2 → -vulkan)
│   │   ├── DXMTInstaller.swift       DXMT'yi (DirectX 10/11 → Metal) Wine'ın ayrı bir kopyasına kurma
│   │   ├── MoltenVKPatch.swift       Wine'daki MoltenVK'yi düzeltilmiş sürümle değiştirme
│   │   ├── SteamGameMonitor.swift    Açılırken çöken Steam oyunlarını bulup yeniden başlatma; DirectX 12 ve hile koruması uyarıları
│   │   ├── ChromiumSupport.swift     Electron/Chromium programlarını algılama ve seçenekleri
│   │   ├── StorageLocation.swift     Windows alanlarının konumu, disk denetimi ve güvenli taşıma
│   │   ├── DiskAccess.swift          Harici diskleri ve NAS paylaşımlarını programlara açma
│   │   └── DockLauncher.swift        Program başına başlatıcı .app ve macOS Dock listesi (persistent-apps)
│   ├── Views/
│   │   ├── SetupWizardView.swift     İlk açılış sihirbazı
│   │   ├── LibraryView.swift         Ana ekran (ızgara), sürükle-bırak, araç çubuğu, çalışanlar çubuğu
│   │   ├── ProgramDockBar.swift      Ana ekranın altındaki Dock benzeri program çubuğu
│   │   ├── ProgramTile.swift         Simge + ad + durum
│   │   ├── ProgramSettingsView.swift Program ayarları ve ek bileşenler
│   │   ├── AppSettingsView.swift     Uygulama Ayarları (⌘,): varsayılanlar, D3DMetal, depolama, hakkında
│   │   ├── StoreView.swift           Mağaza sayfası
│   │   ├── DirectX12View.swift       DirectX 12 (D3DMetal) desteğini ekleme adımları
│   │   ├── LogView.swift             "Günlüğü göster" + olası nedenler
│   │   └── InstallFlowView.swift     Kurulum akışı ekranı
│   └── Assets.xcassets               Uygulama simgesi ve vurgu rengi
└── README.md
```

İstenen özelliklerin koddaki yeri:

| # | Özellik | Nerede |
|---|---------|--------|
| 1 | İlk açılış sihirbazı (Rosetta 2 + Wine, ilerleme çubuğu) | `SetupWizardView.swift`, `SystemInfo.swift`, `WineInstaller.swift` |
| 2 | Simgeli ızgara, simge .exe'den çıkarılır | `LibraryView.swift`, `ProgramTile.swift`, `PEReader.swift` |
| 3 | "Program Ekle" düğmesi ve sürükle-bırak | `LibraryView.swift` (`dropDestination`), `AppModel.handleIncoming` |
| 4 | Her programa ayrı Windows alanı | `AppModel.addProgram`, `EnvironmentService.create` |
| 5 | Çift tık ile çalıştırma, durum, "Durdur" | `AppModel+Run.swift`, `RunningBar`, araç çubuğu |
| 6 | setup.exe / .msi için "Kur" akışı | `AppModel+Install.swift`, `InstallScanner.swift`, `InstallFlowView.swift` |
| 7 | Windows 7/10/11, pencere/tam ekran, Retina, parametreler | `ProgramSettingsView.swift`, `EnvironmentService.apply` |
| 8 | Visual C++, .NET, DXVK, D3DMetal | `AddOnInstaller.swift`, "Ek Bileşenler" sekmesi |
| 9 | C: sürücüsünü Finder'da açma | `AppModel.revealDriveC` |
| 10 | Günlük kaydı, "Günlüğü göster", Türkçe hata açıklaması | `AppModel+Run.swift`, `LogView.swift`, `LogAnalyzer.swift` |
| 11 | Listeden kaldırma + alanı tamamen silme | `AppModel.remove`, `EnvironmentService.delete` |
| 12 | Finder'da "Birlikte aç" | `Support/Info.plist` (`CFBundleDocumentTypes`), `AppDelegate.application(_:open:)` |
| 13 | Programı Dock'a ekleme (kendi simgesiyle, tek tıkla açılır) | `DockLauncher.swift`, `AppModel+Dock.swift`, `Info.plist` (`CFBundleURLTypes` → `modelpcwin://`) |
| 14 | Dock simgesine sağ tık menüsü (son kullanılanlar, Durdur, Program Ekle/Kur) ve çalışan program rozeti | `AppModel.dockMenu`, `AppDelegate.applicationDockMenu` |
| 15 | Arama, sıralama, günlükte canlı yenileme ve "Yalnızca hatalar" süzgeci | `LibraryView.swift`, `LogView.swift` |
| 16 | Uygulama içi program çubuğu (sabitleme, sürükleyerek sıralama, büyüme, çalışıyor noktası) | `ProgramDockBar.swift`, `AppModel+Dock.swift` (`pinToBar`), `library.json` (`bar`) |
| 17 | Mağaza (kategoriler, arama, ilerleme, zip sürümleri, Steam oyunları) | `StoreCatalog.swift`, `StoreView.swift`, `AppModel+Store.swift` |
| 18 | Windows alanlarının konumunu değiştirme (APFS / Mac OS Genişletilmiş; NAS ve exFAT kabul edilmez) | `StorageLocation.swift`, Ayarlar ▸ Depolama |
| 19 | Program başına disk erişimi; Steam takılı diskleri ve NAS'ı görür | `DiskAccess.swift`, program ayarları ▸ Diskler |

---

## 2. Wine sürümü ve kaynağı

| | |
|---|---|
| **Sürüm** | Wine **11.0** (kararlı / *stable* dal) |
| **Kaynak** | Gcenx tarafından macOS için derlenen hazır Wine yapıları — GitHub: `Gcenx/macOS_Wine_builds`, sürüm etiketi **`11.0_1`** (yayın tarihi 16 Nisan 2026) |
| **Dosya** | `wine-stable-11.0_1-osx64.tar.xz` — 185.303.032 bayt (~185 MB) |
| **Adres** | https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-osx64.tar.xz |
| **SHA-256** | `b50dc50ec7f41d58b115a6b685d4d1315ba3c797bd3aa0f49213f2703cb82388` |
| **Mimari** | Intel `x86_64`. Apple Silicon'da **Rosetta 2** ile çalışır. 32 ve 64 bit Windows programlarını tek `wine` yükleyicisiyle (WoW64) çalıştırır. |
| **İçindekiler** | Wine Mono 10.4.1 (.NET Framework uyumluluğu), Wine Gecko 2.47.4 (Internet Explorer bileşeni), MoltenVK (Vulkan → Metal) |
| **Kurulduğu yer** | `~/Library/Application Support/ModelPC Win/Wine/` |

Uygulama bu adresi ve özeti `WineEngine.swift` içinde **sabit** tutar. İndirilen dosyanın SHA-256 özeti eşleşmezse
kurulum yapılmaz. Arşiv açıldıktan sonra `wine --version` ile çalıştığı doğrulanır ve arşiv silinir.
Sürümü yükseltmek için yalnızca `WineDistribution` içindeki dört değeri (etiket, adres, boyut, SHA-256) güncellemek yeterlidir;
uygulama farklı bir yapı algıladığında sihirbazı yeniden gösterir.

Ek bileşenlerin kaynakları:

| Bileşen | Kaynak | Doğrulama |
|---|---|---|
| Visual C++ 2015–2022 (x86 + x64) | Microsoft kalıcı bağlantıları `https://aka.ms/vc14/vc_redist.x86.exe`, `…x64.exe` | HTTPS (Microsoft her zaman en son sürümü verir, özet sabitlenemez) |
| .NET 8 / .NET 10 Masaüstü | `https://aka.ms/dotnet/8.0/windowsdesktop-runtime-win-x64.exe` (ve x86, 10.0) | HTTPS (en son yama) |
| DXVK (macOS uyarlaması) | `Gcenx/DXVK-macOS` sürüm `v1.10.3-20230507-repack` | SHA-256 `acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477` |
| DXMT | `3Shain/dxmt` sürüm `v0.81` | SHA-256 `476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3` |
| D3DMetal | Apple **Game Porting Toolkit** — kullanıcı developer.apple.com'dan kendisi indirir | Apple, D3DMetal'in başka uygulamalarla dağıtılmasına izin vermediği için uygulama bunu indiremez; kullanıcının seçtiği .dmg'den kopyalanır |

---

## 3. Kullanım ipuçları

- **Kurulum dosyaları:** `setup.exe` veya `.msi` sürüklendiğinde uygulama "Kur ve kurulan programı ekle" seçeneği sunar. Kurulum bitince
  Başlat menüsü kısayolları ve yeni `.exe` dosyaları taranır, ana program önceden işaretli gelir.
- **Kurulum bekliyorsa:** Kurulum programı son ekranda kurulan programı kendiliğinden açtıysa "Kurulum Bitti" düğmesine basın.
- **"Birlikte aç":** Finder'da bir `.exe` dosyasına sağ tıklayın → Birlikte Aç → ModelPC Win. Varsayılan yapmak için: dosya ▸ Bilgi Al ▸ Birlikte aç ▸ ModelPC Win ▸ *Tümünü Değiştir*.
- **Aynı kurulumdan gelen programlar** (ör. bir oyun ve ayar aracı) aynı Windows alanını paylaşır; "Durdur" o alandaki tüm süreçleri kapatır.
- **Dock:** Programa sağ tıklayın → **Dock'a Ekle** (veya araç çubuğu, Program menüsü ⇧⌘D, Ayarlar ▸ Genel). Program, Dock'ta kendi
  simgesiyle durur ve tek tıkla açılır. Kısayol `~/Applications/ModelPC Win/` klasöründe oluşturulduğu için Spotlight ve Launchpad'de de görünür.
  Ekleme ve kaldırma sırasında Dock bir anlığına yenilenir. Program yeniden adlandırılırsa kısayol da güncellenir (Dock'taki yeri korunur);
  program listeden kaldırılırsa kısayolu da silinir. ModelPC Win'in kendi Dock simgesine sağ tıklayarak son kullanılan programları açabilir,
  çalışanları durdurabilirsiniz; simgedeki rozet çalışan program sayısını gösterir (Ayarlar ▸ Genel ▸ Dock'tan kapatılabilir).
- **Program çubuğu:** Ana ekranın altındaki çubuk, macOS Dock'unun pencere içindeki karşılığıdır. Bir programı ızgaradan çubuğa
  sürükleyin (veya sağ tık ▸ **Çubuğa Sabitle**); çubukta sürükleyerek sıralayın, sağ tık ▸ **Çubuktan Kaldır** ile çıkarın.
  Tek tık programı çalıştırır; çalışan programların altında nokta görünür, açılırken simge zıplar. Sabitlenmemiş ama çalışan
  programlar ayraçtan sonra geçici olarak görünür. Ayarlar ▸ Genel ▸ Dock'tan gizlenebilir.

- **Steam oyunları:** Steam'in oyun içi arayüzü (Shift+Tab) 32 bit oyunların açılmasını engellediği için kapalıdır; Retina da Steam'de
  kapalı tutulur. 32 bit oyunlar açılışta rastgele çökebilir; uygulama böyle bir oyunu en fazla üç kez kendiliğinden yeniden başlatır.
- **Counter-Strike 2:** Vulkan kipinde (`-vulkan`) açılır; seçenek Steam'e otomatik eklenir. Haritaya ilk giriş birkaç dakika sürebilir.
  Çevrimdışı botlarla denendi; çevrimiçi maçta denenmedi.

---

## 4. İzinler ve nedenleri

| İzin / ayar | Değer | Neden |
|---|---|---|
| **App Sandbox** | **Kapalı** (`com.apple.security.app-sandbox = false`) | Uygulama, kendi paketinin dışındaki çalıştırılabilir dosyaları (`wine`, `wineserver`) başlatır; bunları internetten indirip `~/Library/Application Support` altına kurar; kullanıcının herhangi bir konumdaki `.exe` dosyasını Windows programına açar; Rosetta için `softwareupdate`'i çağırır. Sanal alan içinde bunların hiçbiri yapılamaz. Bu nedenle uygulama **Mac App Store'da dağıtılamaz** (CrossOver ve Whisky gibi benzer araçlar da sanal alan dışındadır). |
| **Hardened Runtime** | Açık | Başka süreçlerin uygulamaya kod eklemesini engeller. Gerekli izinler (Apple Events, kamera, mikrofon) `ModelPCWin.entitlements` içinde bildirilir. |
| **İmzalama** | "Sign to Run Locally" (ad-hoc) | Kendi Mac'inizde çalıştırmak için yeterlidir. Başka bir Mac'e kopyalanırsa Gatekeeper "geliştirici doğrulanamadı" der: sağ tık ▸ Aç veya Sistem Ayarları ▸ Gizlilik ve Güvenlik ▸ *Yine de Aç*. Sorunsuz dağıtım için Developer ID ile imzalayıp notarize edin. |
| **Yönetici parolası** | Yalnızca Rosetta 2 kurulurken, bir kez | `softwareupdate --install-rosetta` yönetici yetkisi ister; parola macOS'un kendi penceresinde girilir, uygulama parolayı görmez. |
| **Ağ** | Giden bağlantı | Wine, DXVK, Visual C++ ve .NET'i indirmek için (sanal alan kapalı olduğundan ayrı bir yetki gerekmez). |
| **Masaüstü / Belgeler / İndirilenler / harici ve ağ diskleri** | macOS ilk erişimde sorar | Bu klasörlerdeki `.exe` dosyalarını Wine okuyacağı için macOS izni "ModelPC Win" adına ister. `Info.plist`'te Türkçe açıklamaları vardır. |
| **Mikrofon / Kamera** | macOS ilk kullanımda sorar | Çalıştırılan bir Windows programı (sesli/görüntülü görüşme) bunları kullanırsa izin ModelPC Win adına istenir. |
| **Dosya türleri** | `com.microsoft.windows-executable`, `com.microsoft.msi-installer` (rol: *Viewer*, sıra: *Alternate*) | Finder'ın "Birlikte aç" listesinde görünmek için. *Alternate* olduğundan .exe dosyalarının varsayılan uygulamasını kendiliğinden ele geçirmez. |

---

## 5. Çalışmayacak (veya sorun çıkarabilecek) program türleri

ModelPC Win, Windows'un kendisini değil, Wine'ın Windows API'lerini yeniden uyguladığı katmanı kullanır. Dürüst olmak gerekirse:

**Çalışmaz:**
- **Çekirdek düzeyinde hile koruması olan oyunlar:** Valorant (Vanguard), Fortnite, Call of Duty (Ricochet), PUBG, Apex Legends, Rainbow Six Siege, League of Legends, FACEIT, ESEA vb. EasyAntiCheat / BattlEye kullanan çevrimiçi oyunların çoğu. Bu korumalar Windows çekirdeğine sürücü yükler; macOS'ta mümkün değildir. Hesap yasaklanma riski de vardır. PUBG kapandığında ve klasöründe BattlEye / Easy Anti-Cheat bulunan bir Steam oyunu art arda çöktüğünde uygulama nedenini söyler.
- **Sürücü (.sys) gerektiren yazılımlar:** donanım sürücüleri, yazıcı/tarayıcı sürücüleri, USB lisans anahtarı (dongle) isteyen programlar, VPN istemcileri (TAP/WireGuard sürücüsü), virüsten koruma yazılımları, disk/bölümleme araçları, sanal sürücü (ISO bağlama) araçları, oyun kumandası/RGB yazılımları, bazı kopya koruma sistemleri (eski SecuROM/StarForce).
- **Windows'un sistem bileşenlerine bağımlı yazılımlar:** Windows Mağazası (UWP/MSIX) uygulamaları, Hyper-V/WSL, sistem bakım ve kayıt defteri temizleme araçları, Windows güncellemeleri.
- **16 bit (Windows 3.x dönemi) programlar** ve yalnızca **ARM64 Windows** için derlenmiş programlar.
- **AVX-512 isteyen** programlar (Rosetta 2 desteklemez). AVX2 isteyenler yalnızca macOS 15+ Rosetta'da ve kısmen çalışabilir.

**Çalışabilir ama garanti yok:**
- **DirectX 12 oyunları:** yalnızca Apple Silicon'da D3DMetal ile. ⚠️ Apple'ın D3DMetal'i CrossOver tabanlı Wine için hazırlanmıştır; bu uygulamanın kullandığı **resmi Wine 11.0 ile uyumu deneyseldir** — bazı oyunlarda hiç açılmayabilir. Intel Mac'lerde DirectX 12 desteği yok sayılmalıdır. Cyberpunk 2077 gibi yalnızca DirectX 12 ile çalışan bilinen Steam oyunları açılırken çökerse uygulama nedenini söyler ve bileşeni ekleme adımlarını gösterir (Yardım ▸ DirectX 12 Desteği Ekle…).
- **DXVK:** macOS uyarlaması yalnızca **DirectX 10/11** içindir ve deneyseldir (MoltenVK'nın Vulkan desteği sınırlı).
- **DXMT:** DirectX 10/11'i doğrudan Metal'e çevirir (deneysel; Apple Silicon ve macOS 15+). Steam'de seçilirse Steam'den açılan oyunlarda da geçerlidir; Counter-Strike 2 yine Vulkan ile açılır (değiştirmek için oyunun Steam'deki başlatma seçeneklerine `-dx11` yazın).
- **OpenGL 4.2+ veya Vulkan'a doğrudan ihtiyaç duyan** programlar (macOS OpenGL 4.1'de kalmıştır).
- **Büyük ticari paketler:** Microsoft Office 2016 ve sonrası, Adobe Creative Cloud, AutoCAD, Visual Studio — çoğunlukla kurulmaz veya düzgün çalışmaz.
- **WPF arayüzlü .NET Framework** programları (açık kaynaklı Mono katmanı WPF'i kısmen destekler) ve CEF tabanlı başlatıcılar (Epic, Battle.net, EA app: açılabilir ama pencereleri boş kalabilir). Steam ve Electron programları (ör. VS Code) için gereken ayarlar otomatik uygulanır.
- **"Sabit boyutlu pencere"** modu Wine'ın sanal masaüstüne dayanır; macOS sürücüsünde her programla aynı sonucu vermeyebilir.

Bir programın Wine ile çalışıp çalışmadığını önceden görmek için: **Yardım ▸ Program Uyumluluk Veritabanı (Wine AppDB)**.

---

## 6. Diskte neler oluşur, nasıl tamamen kaldırılır

```
~/Library/Application Support/ModelPC Win/
  Wine/              ~670 MB Windows uyumluluk motoru
  Wine-D3DMetal/     ~0      D3DMetal eklendiyse (APFS klonu, neredeyse yer kaplamaz)
  Wine-DXMT/         ~60 MB  DXMT kurulduysa (APFS klonu + DXMT dosyaları)
  Environments/<id>/ her programın Windows alanı (C: sürücüsü = drive_c)
  Downloads/         indirilen Visual C++/.NET/DXVK kurulum dosyaları (önbellek)
  Logs/              program çıktıları
  Icons/             .exe dosyalarından çıkarılan simgeler
  library.json       program listesi ve ayarları

~/Applications/ModelPC Win/
  <Program adı>.app  "Dock'a Ekle" ile oluşturulan küçük başlatıcılar (her biri birkaç KB)
```

Uygulamada bir programı **Listeden Kaldır** dediğinizde o programın Windows alanı (kurulu dosyalar, kayıtlı oyunlar,
ayarlar) tamamen silinir; Mac'teki orijinal `.exe` dosyanız silinmez. Uygulamayı tamamen kaldırmak için uygulamayı
Çöp Sepeti'ne atın ve Finder'da **Git ▸ Klasöre Git…** ile yukarıdaki klasörleri silin (Dock'a eklenmiş kısayolları önce Dock'tan sürükleyip çıkarın).

---

## 7. Test durumu

- Proje Xcode 27.2 / macOS 26.6 üzerinde **Debug ve evrensel Release (arm64 + x86_64) olarak hatasız derlendi**.
- Wine çalıştırılmadan test edilebilen parçalar ayrı bir test programıyla doğrulandı: .exe'den simge ve ürün adı çıkarma
  (Wine içindeki gerçek Windows programlarıyla), `.lnk` kısayol okuma, Mac ↔ Windows yol dönüşümü, argüman bölme,
  günlük analizi (eksik Visual C++, .NET 8, çökme, hile koruması, geçersiz program), ayar dosyası uyumluluğu.
- Uygulama içinden uçtan uca denendi (Apple M2, macOS 26.6, Rosetta 2 kurulu):
  - Sihirbaz: Wine 11.0 indirildi, SHA-256 doğrulandı, kuruldu, `wine --version` → `wine-11.0`. ✅
  - Finder "Birlikte aç" (`open -a`): .exe listeye eklendi, simge ve ürün adı .exe'den çıkarıldı. ✅
  - Windows alanı oluşturma: ~25 saniye, .NET uyumluluk katmanı (Mono) otomatik kuruldu. ✅
  - Çalıştırma ve durdurma (Wine'ın Not Defteri ile): "Çalışıyor" rozeti, araç çubuğu ve alt çubukta "Durdur"; durdurunca süreç kapandı, hata uyarısı çıkmadı. ✅
  - Ayarlar: Windows 11 (CurrentBuild 22000), Retina (`RetinaMode=y`, DPI 192) ve görüntü modu kayıt defterine yazıldı. ✅
  - Ek bileşenler: DXVK (kitaplıklar 64/32 bit klasörlere kopyalandı) ve Visual C++ 2022 (Microsoft kurucusu Wine içinde ~12 sn'de kuruldu). ✅
  - Günlük ekranı ve "Listeden Kaldır" (Windows alanı, simge ve günlükler silindi). ✅
- Test sırasında bulunup düzeltilenler: MoltenVK bilgi çıktısının yanlış "grafik hatası" uyarısı üretmesi, günlük/ayar sayfalarının
  pencereden taşması, erişilebilirlik ile program seçilememesi.
- Dock özelliği (Xcode 27.2 / macOS 26.6): başlatıcı paketi (Info.plist, çalıştırılabilir betik, 5 boyutlu .icns), aynı ad çakışması,
  yeniden adlandırma, `modelpcwin://run/<kimlik>` adresinin çözümlenmesi ve Dock listesine ekleme/yer değiştirme/kaldırma ayrı bir test
  programıyla (gerçek Dock yerine sahte bir ayar alanında) doğrulandı ✅. Betik tabanlı başlatıcının macOS tarafından açıldığı ve gerçek Dock
  listesinin okunabildiği denendi ✅. Gerçek Dock'a ekleme ve Dock simgesinden program açma uygulama içinden elle denenmelidir.
- Program çubuğu: Wine içindeki gerçek programların simgeleriyle ekran dışında çizilip (açık/koyu tema, büyüme ve ad etiketi,
  çalışıyor noktaları, boş hâl) incelendi ✅. Sürükle-bırak ile sabitleme/sıralama ve sağ tık menüsü uygulama içinden elle denenmelidir.
- Gerçek programlarla denendi: Steam (kurulum, güncelleme, giriş ve NAS'taki oyun kütüphanesinin yüklenmesi), 7-Zip (mağazadan kurulum ve
  çalıştırma) ve Visual Studio Code (zip sürümü). ✅
- Windows alanlarını taşıma ve disk eşleme kodu, sahte alanlar ve geçici disk görüntüleriyle ayrı test programlarında doğrulandı ✅.
- **Denenmeyenler:** mağazadaki diğer programlar ve oyunların kendisi, Claude'un Windows sürümü, .NET 8/10 kurulumu, D3DMetal
  (Game Porting Toolkit gerektirir), "Tam ekran" ve "Sabit boyutlu pencere" modları. Sorun çıkarsa **Günlüğü Göster** ekranındaki çıktı teşhis için yeterlidir.

---

## Lisans

ModelPC Win [MIT lisansı](LICENSE) ile dağıtılır.

Wine, DXVK, DXMT, Visual C++, .NET, D3DMetal ve mağazadaki programlar bu lisansın kapsamında değildir; uygulamayla birlikte dağıtılmaz,
kendi kaynaklarından indirilir ve kendi lisanslarına tabidir.

Uygulama, düzeltilmiş bir [MoltenVK](https://github.com/KhronosGroup/MoltenVK) kitaplığı içerir (Apache 2.0; bkz. `Support/MoltenVK/README.md`
ve `ModelPC Win/Resources/MoltenVK-LICENSE.txt`).
