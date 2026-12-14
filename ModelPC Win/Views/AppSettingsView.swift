import SwiftUI
import AppKit

/// Uygulama geneli Ayarlar penceresi (ModelPC Win ▸ Ayarlar…, ⌘,).
struct AppSettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("Genel", systemImage: "gearshape") }
            GraphicsSettingsTab()
                .tabItem { Label("Grafik", systemImage: "cpu") }
            StorageSettingsTab()
                .tabItem { Label("Depolama", systemImage: "internaldrive") }
            AboutSettingsTab()
                .tabItem { Label("Hakkında", systemImage: "info.circle") }
        }
        .frame(width: 560, height: 500)
    }
}

// MARK: - Genel

private struct GeneralSettingsTab: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppPreferences.Key.showDockBadge) private var showDockBadge = true
    @AppStorage(AppPreferences.Key.showProgramBar) private var showProgramBar = true
    @AppStorage(AppPreferences.Key.defaultWindowsVersion) private var windowsVersion = WindowsVersion.win10.rawValue
    @AppStorage(AppPreferences.Key.defaultDisplayMode) private var displayMode = DisplayMode.window.rawValue
    @AppStorage(AppPreferences.Key.defaultRetina) private var retina = false
    @AppStorage(AppPreferences.Key.detectInstallers) private var detectInstallers = true
    @AppStorage(AppPreferences.Key.confirmStopOnQuit) private var confirmStopOnQuit = true

    var body: some View {
        Form {
            Section {
                Picker("Windows sürümü", selection: $windowsVersion) {
                    ForEach(WindowsVersion.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Görüntü modu", selection: $displayMode) {
                    ForEach(DisplayMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("Retina (yüksek çözünürlük) modu", isOn: $retina)
            } header: {
                Text("Yeni programlar için varsayılanlar")
            } footer: {
                Text("Bundan sonra eklenen programlar bu ayarlarla başlar. Mevcut programları kendi Ayarlar sayfalarından değiştirebilirsiniz.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Davranış") {
                Toggle("Kurulum dosyalarını otomatik algıla", isOn: $detectInstallers)
                Text("Açıkken setup.exe gibi dosyalar eklendiğinde “Kur” veya “Doğrudan ekle” seçeneği sorulur.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Çıkarken çalışan programlar için onay iste", isOn: $confirmStopOnQuit)
                Text("Kapalıyken uygulamadan çıkıldığında çalışan Windows programları sormadan kapatılır.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Ana ekranda program çubuğunu göster", isOn: $showProgramBar)
                Text("Pencerenin altındaki çubukta sabitlediğiniz ve çalışan programlar durur. Programları ızgaradan çubuğa sürükleyerek sabitleyin, çubukta sürükleyerek sıralayın.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Dock simgesinde çalışan program sayısını göster", isOn: $showDockBadge)
                    .onChange(of: showDockBadge) { _ in model.updateDockBadge() }
                LabeledContent {
                    Button("Finder'da Göster") { model.revealLauncherFolder() }
                } label: {
                    Text("Program kısayolları")
                    Text("\(model.dockedPrograms.count) program Dock'ta")
                }
            } header: {
                Text("Dock")
            } footer: {
                Text("Bir programı Dock'a eklemek için programa sağ tıklayıp “Dock'a Ekle”yi seçin. ModelPC Win'in Dock simgesine sağ tıklayarak da son kullanılan programları açabilirsiniz.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Grafik

private struct GraphicsSettingsTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "cpu")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("D3DMetal (Apple Game Porting Toolkit)").font(.headline)
                        Text("DirectX 11/12 oyunlarını doğrudan Metal'e çevirir. Eklendikten sonra her programın Ayarlar ▸ Grafik bölümünden seçilebilir.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        status
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Apple, D3DMetal'in başka uygulamalarla dağıtılmasına izin vermez. “Game Porting Toolkit”i Apple Developer sitesinden (ücretsiz Apple hesabıyla) indirip buradan seçin. Bu Wine sürümüyle uyumu deneyseldir.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                DXMTRow()
            }

            Section("Bu Mac") {
                LabeledContent("İşlemci", value: SystemInfo.isAppleSilicon ? "Apple Silicon" : "Intel")
                LabeledContent("macOS", value: ProcessInfo.processInfo.operatingSystemVersionString)
                LabeledContent("D3DMetal desteği", value: SystemInfo.supportsD3DMetal ? "Var" : "Yok (Apple Silicon + macOS 14 gerekir)")
                LabeledContent("DXMT desteği", value: SystemInfo.supportsDXMT ? "Var" : "Yok (Apple Silicon + macOS 15 gerekir)")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var status: some View {
        if !SystemInfo.supportsD3DMetal {
            Label("Bu Mac'te kullanılamaz", systemImage: "xmark.circle")
                .foregroundStyle(.secondary)
        } else if let job = model.d3dMetalJob {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(job).font(.callout).foregroundStyle(.secondary)
            }
        } else if model.d3dMetalInstalled {
            HStack {
                Label("Eklendi", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button("Kaldır") { model.removeD3DMetal() }
            }
        } else {
            HStack {
                Link("Apple'dan indir", destination: D3DMetalInstaller.downloadPage)
                Spacer()
                Button("Disk Görüntüsünü Seç…") { model.presentD3DMetalImport() }
                    .disabled(!model.setupComplete)
            }
        }
    }
}

// MARK: - Depolama

private struct StorageSettingsTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var usage: StorageUsage?
    @State private var confirmReinstall = false

    var body: some View {
        Form {
            Section {
                row("Windows uyumluluk motoru", usage?.wine)
                row("Programların Windows alanları (\(model.programs.count) program)", usage?.environments)
                row("İndirilen kurulum dosyaları", usage?.downloads)
                row("Günlükler", usage?.logs)
                LabeledContent("Toplam") {
                    Text(usage.map { $0.total.readableSize } ?? "Hesaplanıyor…").fontWeight(.semibold)
                }
            } header: {
                Text("Disk kullanımı")
            } footer: {
                Text(AppPaths.root.path)
                    .font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            StorageLocationSection(onChange: refresh)

            Section("Bakım") {
                HStack {
                    Button("Klasörü Finder'da Aç") { NSWorkspace.shared.open(AppPaths.root) }
                    Spacer()
                    Button("İndirme Önbelleğini Temizle") {
                        model.clearDownloadCache()
                        refresh()
                    }
                    .disabled((usage?.downloads ?? 0) == 0)
                    Button("Günlükleri Temizle") {
                        model.clearLogs()
                        refresh()
                    }
                    .disabled((usage?.logs ?? 0) == 0 || model.anyProgramRunning)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Button("Windows Uyumluluk Motorunu Yeniden Kur…", role: .destructive) { confirmReinstall = true }
                        .disabled(model.anyProgramRunning || !model.setupComplete)
                    Text("Sorun yaşıyorsanız kullanın. Motor silinip kurulum sihirbazı yeniden açılır; programlarınız ve verileri korunur.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .task { refresh() }
        .confirmationDialog("Windows uyumluluk motoru yeniden kurulsun mu?", isPresented: $confirmReinstall) {
            Button("Yeniden Kur", role: .destructive) { model.reinstallWine() }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Yaklaşık \((WineDistribution.archive.size ?? 0).readableSize) yeniden indirilecek. D3DMetal veya DXMT eklediyseniz yeniden eklemeniz gerekir.")
        }
    }

    private func row(_ title: String, _ value: Int64?) -> some View {
        LabeledContent(title) {
            Text(value.map { $0.readableSize } ?? "…")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func refresh() {
        Task { usage = await AppModel.measureStorage() }
    }
}

/// Windows alanlarının (programların C: sürücüleri) saklandığı konum.
private struct StorageLocationSection: View {
    @EnvironmentObject private var model: AppModel
    var onChange: () -> Void
    @State private var confirmReset = false

    var body: some View {
        Section {
            LabeledContent("Konum") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(locationTitle).fontWeight(.medium)
                    Text(StorageLocation.current.path)
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            if !StorageLocation.isAvailable {
                Label(StorageLocation.unavailableMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            if let free = StorageLocation.freeSpace(at: StorageLocation.customParent ?? AppPaths.root), StorageLocation.isAvailable {
                LabeledContent("Bu diskte boş alan", value: free.readableSize)
            }
            if let job = model.storageMove {
                VStack(alignment: .leading, spacing: 4) {
                    if let fraction = job.fraction { ProgressView(value: fraction) } else { ProgressView().progressViewStyle(.linear) }
                    Text(job.message).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Finder'da Göster") { NSWorkspace.shared.open(StorageLocation.current) }
                    .disabled(!StorageLocation.isAvailable)
                Spacer()
                if StorageLocation.isCustom {
                    Button("Varsayılana Döndür…") { confirmReset = true }
                        .disabled(model.storageMoveBlocker != nil)
                }
                Button("Konumu Değiştir…") { model.presentStorageLocationPicker() }
                    .disabled(model.storageMoveBlocker != nil)
            }
        } header: {
            Text("Windows alanlarının konumu")
        } footer: {
            Text(footerText).font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: model.storageMove == nil) { finished in if finished { onChange() } }  // macOS 13 uyumlu
        .confirmationDialog("Windows alanları varsayılan konuma taşınsın mı?", isPresented: $confirmReset) {
            Button("Mac'e Taşı") { model.changeStorageLocation(toParent: nil) }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Alanlar \(StorageLocation.defaultFolder.path) klasörüne geri taşınır. Mac'in diskinde yeterli boş alan olmalı.")
        }
    }

    private var locationTitle: String {
        guard let parent = StorageLocation.customParent else { return "Bu Mac (varsayılan)" }
        let parts = parent.pathComponents
        if parts.count > 2, parts[1] == "Volumes" { return "“\(parts[2])” diski" }
        return parent.lastPathComponent
    }

    private var footerText: String {
        if let blocker = model.storageMoveBlocker, model.storageMove == nil {
            return "Programların C: sürücüleri, kurdukları programlar ve oyunlar burada saklanır. Konumu değiştirmek için: \(blocker)"
        }
        return "Programların C: sürücüleri, kurdukları programlar ve oyunlar burada saklanır; en çok yer kaplayan klasör budur. Harici bir SSD seçebilirsiniz (APFS veya Mac OS Genişletilmiş). Ağ sürücüleri (NAS) desteklenmez. Mevcut alanlar yeni konuma taşınır; harici disk takılı değilken programlar açılmaz."
    }
}

// MARK: - Hakkında

private struct AboutSettingsTab: View {
    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
            Text("ModelPC Win").font(.title.weight(.semibold))
            Text("Sürüm \(appVersion)").foregroundStyle(.secondary)

            Form {
                LabeledContent("Windows uyumluluk motoru",
                               value: WineInstaller.installedBuild.map { "Wine \($0.replacingOccurrences(of: "_", with: " yapı "))" } ?? "Kurulu değil")
                LabeledContent("Kaynak", value: "Gcenx / macOS_Wine_builds")
                LabeledContent("Rosetta 2", value: Rosetta.isRequired ? (Rosetta.isInstalled() ? "Kurulu" : "Kurulu değil") : "Gerekmiyor (Intel)")
            }
            .formStyle(.grouped)
            .frame(maxHeight: 160)

            HStack(spacing: 16) {
                Link("Wine Projesi", destination: URL(string: "https://www.winehq.org")!)
                Link("Uyumluluk Veritabanı", destination: URL(string: "https://appdb.winehq.org")!)
            }
            .font(.callout)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
