import SwiftUI

/// Program başına ayarlar: Windows sürümü, görüntü, Retina, parametreler, grafik ve ek bileşenler.
struct ProgramSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let programID: UUID
    @State private var name: String
    @State private var settings: ProgramSettings
    @State private var attachedDisks: [AttachedDisk] = []

    init(program: WinProgram) {
        programID = program.id
        _name = State(initialValue: program.name)
        _settings = State(initialValue: program.settings)
    }

    private var program: WinProgram? { model.program(programID) }
    private var environment: WinEnvironment? { program.flatMap(model.environment(for:)) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            TabView {
                generalTab.tabItem { Text("Genel") }
                displayTab.tabItem { Text("Görüntü ve Grafik") }
                disksTab.tabItem { Text("Diskler") }
                addOnsTab.tabItem { Text("Ek Bileşenler") }
                maintenanceTab.tabItem { Text("Bakım") }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            Divider()
            HStack {
                if let program, model.isRunning(program.id) {
                    Label("Değişiklikler program yeniden başlatıldığında geçerli olur.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Vazgeç") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Kaydet") { saveAndClose() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 600, height: 500)
    }

    private var header: some View {
        HStack(spacing: 14) {
            if let program { ProgramIcon(program: program, size: 48) }
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? "Adsız program" : name).font(.title3.weight(.semibold))
                Text(program?.executablePath ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
        }
        .padding(16)
    }

    // MARK: Genel

    private var generalTab: some View {
        Form {
            Section {
                TextField("Ad", text: $name)
            }
            Section {
                Picker("Windows sürümü", selection: $settings.windowsVersion) {
                    ForEach(WindowsVersion.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Program, Mac'inizi bu Windows sürümü olarak görür. Program sürüm uyarısı veriyorsa değiştirin.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                TextField("Başlatma parametreleri", text: $settings.arguments, prompt: Text("örn. -windowed -nosound"))
                    .font(.body.monospaced())
            } footer: {
                Text("Program her açıldığında bu parametreler eklenir. Boşluk içeren değerleri tırnak içine alın.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            dockSection
        }
        .formStyle(.grouped)
    }

    private var dockSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "dock.rectangle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.isDocked(programID) ? "Dock'ta" : "Dock'ta değil")
                    Text(model.isDocked(programID)
                         ? "Dock'taki simgesine tıklayınca program doğrudan açılır."
                         : "Ekleyince program, Dock'taki kendi simgesiyle tek tıkla açılır.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(model.isDocked(programID) ? "Dock'tan Kaldır" : "Dock'a Ekle") { model.toggleDock(programID) }
            }
            Toggle("Ana ekrandaki program çubuğuna sabitle", isOn: Binding(
                get: { model.isPinnedToBar(programID) },
                set: { $0 ? model.pinToBar(programID) : model.unpinFromBar(programID) }))
        } header: {
            Text("Dock")
        } footer: {
            Text("Kısayol, Uygulamalar ▸ ModelPC Win klasöründe oluşturulur; Spotlight ve Launchpad'de de görünür. Ekleyip kaldırırken Dock bir anlığına yenilenir.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Görüntü ve grafik

    private var displayTab: some View {
        Form {
            Section("Görüntü modu") {
                Picker("Görüntü modu", selection: $settings.displayMode) {
                    ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text(settings.displayMode.detail)
                    .font(.caption).foregroundStyle(.secondary)
                if settings.displayMode == .fixedWindow {
                    HStack {
                        TextField("Genişlik", value: $settings.fixedWindowWidth, format: .number.grouping(.never))
                            .frame(width: 90)
                        Text("×")
                        TextField("Yükseklik", value: $settings.fixedWindowHeight, format: .number.grouping(.never))
                            .frame(width: 90)
                        Text("piksel").foregroundStyle(.secondary)
                        Spacer()
                        Menu("Hazır Boyutlar") {
                            ForEach(Self.windowPresets, id: \.title) { preset in
                                Button(preset.title) {
                                    settings.fixedWindowWidth = preset.width
                                    settings.fixedWindowHeight = preset.height
                                }
                            }
                        }
                        .fixedSize()
                    }
                    .labelsHidden()
                    Text("Genişlik 640–7680, yükseklik 480–4320 piksel arasında olabilir.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Retina (yüksek çözünürlük) modu", isOn: isSteam ? .constant(false) : $settings.retinaMode)
                    .disabled(isSteam)
            } footer: {
                Text(isSteam ? "Steam'de kapalı tutulur: açıkken tam ekran oyunların görüntüsü ekrandan taşar." : "Açıkken program Mac ekranının tam çözünürlüğünde, keskin çizilir; yazılar büyütülür. Bazı eski programlar bu modda küçük veya bozuk görünebilir; öyleyse kapatın.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Grafik") {
                Picker("Grafik çevirisi", selection: $settings.graphics) {
                    ForEach(GraphicsBackend.allCases) { backend in
                        Text(backend.title).tag(backend)
                    }
                }
                Text(settings.graphics.detail)
                    .font(.caption).foregroundStyle(.secondary)
                if let warning = graphicsWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }

    private static let windowPresets: [(title: String, width: Int, height: Int)] = [
        ("1024 × 768 (4:3)", 1024, 768),
        ("1280 × 720 (HD)", 1280, 720),
        ("1280 × 800 (16:10)", 1280, 800),
        ("1600 × 900", 1600, 900),
        ("1920 × 1080 (Full HD)", 1920, 1080),
        ("2560 × 1440 (QHD)", 2560, 1440),
    ]

    private var graphicsWarning: String? {
        switch settings.graphics {
        case .standard: return nil
        case .dxvk:
            return environment?.addOns.contains(.dxvk) == true ? nil : "DXVK henüz kurulmadı. “Ek Bileşenler” sekmesinden kurun."
        case .d3dMetal:
            if !SystemInfo.supportsD3DMetal { return "Bu Mac D3DMetal'i desteklemiyor (Apple Silicon ve macOS 14+ gerekir)." }
            return model.d3dMetalInstalled ? nil : "D3DMetal henüz eklenmedi. “Ek Bileşenler” sekmesinden ekleyin."
        case .dxmt:
            if !SystemInfo.supportsDXMT { return "Bu Mac DXMT'yi desteklemiyor (Apple Silicon ve macOS 15+ gerekir)." }
            return model.dxmtInstalled ? nil : "DXMT henüz kurulmadı. “Ek Bileşenler” sekmesinden kurun."
        }
    }

    // MARK: Diskler

    private var isSteam: Bool { program.map { SteamSupport.isSteam($0.executableURL) } ?? false }

    private var disksTab: some View {
        Form {
            Section {
                if attachedDisks.isEmpty {
                    Text("Takılı harici disk veya bağlı ağ paylaşımı yok.").foregroundStyle(.secondary)
                }
                ForEach(attachedDisks) { disk in
                    Toggle(isOn: Binding(
                        get: { DiskAccess.isEnabled(disk.path, choices: settings.disks, isSteam: isSteam) },
                        set: { settings.disks[disk.path] = $0 })) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(disk.name)
                                Text(diskDetail(disk)).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: disk.isNetwork ? "externaldrive.connected.to.line.below" : "externaldrive")
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Programın görebildiği diskler")
                    Spacer()
                    Button("Yenile") { refreshDisks() }.controlSize(.small)
                }
            } footer: {
                Text(isSteam
                     ? "Steam, oyun kütüphanesi ekleyebilmeniz için takılı bütün diskleri görür; istemediklerinizi kapatın. Yeni bir disk taktıysanız Steam'i yeniden başlatın. NAS klasörünü önce Finder ▸ Git ▸ Sunucuya Bağlan ile açın. NAS'tan açılan oyunlar çok yavaş yüklenir; oynayacağınız oyunu Steam ▸ Ayarlar ▸ Depolama'dan Mac'e veya harici bir SSD'ye taşıyın."
                     : "Açtığınız diskin tamamı bu Windows programına görünür; yalnızca güvendiğiniz programlar için açın. NAS klasörünü önce Finder ▸ Git ▸ Sunucuya Bağlan ile açın.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshDisks() }
    }

    private func refreshDisks() {
        // Yanıt vermeyen bir ağ diski pencereyi dondurmasın.
        Task { attachedDisks = await Task.detached { DiskAccess.attachedDisks() }.value }
    }

    private func diskDetail(_ disk: AttachedDisk) -> String {
        let kind = disk.isNetwork ? "Ağ paylaşımı (NAS)" : "Harici disk"
        return disk.freeSpace.map { "\(kind) · \($0.readableSize) boş" } ?? kind
    }

    // MARK: Ek bileşenler

    private var addOnsTab: some View {
        Form {
            Section {
                ForEach(AddOn.allCases) { addOn in
                    addOnRow(addOn)
                }
            } header: {
                Text("Bu programa özel")
            } footer: {
                if let job = environment.flatMap({ model.addOnJobs[$0.id] }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(job.title).font(.caption.weight(.semibold))
                        if let fraction = job.fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        Text(job.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Yerleşik olarak gelenler") {
                builtInRow("DirectX 9/10/11/12 (temel)", "Windows uyumluluk motorunun kendi çevirisiyle sağlanır.")
                builtInRow(".NET Framework uyumluluğu", "Eski .NET Framework programları için açık kaynaklı uyumlu çalışma zamanı otomatik kurulur.")
                builtInRow("Internet Explorer bileşeni", "Kurulum programlarındaki web görünümleri için.")
            }

            Section {
                DXMTRow()
                d3dMetalRow
            } header: {
                Text("Tüm programlar için")
            } footer: {
                Text("Apple, D3DMetal'in başka uygulamalarla dağıtılmasına izin vermez. “Game Porting Toolkit”i Apple Developer sitesinden (ücretsiz Apple hesabıyla) kendiniz indirmeniz gerekir; ModelPC Win yalnızca içindeki dosyaları kullanır.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func addOnRow(_ addOn: AddOn) -> some View {
        let installed = environment?.addOns.contains(addOn) == true
        let busy = environment.map { model.addOnJobs[$0.id] != nil } ?? true
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: addOn.symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(addOn.title)
                Text(addOn.detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if installed {
                Label("Kurulu", systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.green)
                    .font(.callout)
            } else {
                Button("Kur") {
                    if let env = environment { model.installAddOn(addOn, environmentID: env.id) }
                }
                .disabled(busy || (program.map { model.isRunning($0.id) } ?? false))
            }
        }
        .padding(.vertical, 2)
    }

    private func builtInRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var d3dMetalRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "cpu")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text("D3DMetal (Apple Game Porting Toolkit)")
                Text("DirectX 11/12 oyunlarını doğrudan Metal'e çevirir.")
                    .font(.caption).foregroundStyle(.secondary)
                if let job = model.d3dMetalJob {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(job).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if SystemInfo.supportsD3DMetal && !model.d3dMetalInstalled {
                    Link("Game Porting Toolkit'i Apple'dan indir", destination: D3DMetalInstaller.downloadPage)
                        .font(.caption)
                }
            }
            Spacer()
            if !SystemInfo.supportsD3DMetal {
                Text("Bu Mac'te kullanılamaz")
                    .font(.callout).foregroundStyle(.secondary)
            } else if model.d3dMetalInstalled {
                VStack(alignment: .trailing, spacing: 4) {
                    Label("Eklendi", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.callout)
                    Button("Kaldır") { model.removeD3DMetal() }
                        .controlSize(.small)
                }
            } else {
                Button("Disk Görüntüsünü Seç…") { model.presentD3DMetalImport() }
                    .disabled(model.d3dMetalJob != nil)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Bakım

    private var maintenanceTab: some View {
        Form {
            Section {
                Button {
                    model.revealDriveC(programID)
                } label: {
                    Label("C: sürücüsünü Finder'da aç", systemImage: "folder")
                }
                Text("Programın gördüğü “C:” sürücüsü, Mac'te bir klasördür. Kayıtlı oyunları yedeklemek veya dosya eklemek için kullanabilirsiniz.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { model.sheet = .log(programID) }
                } label: {
                    Label("Günlüğü göster", systemImage: "doc.text.magnifyingglass")
                }
                Text("Program açılmazsa, son çalıştırmanın çıktısı ve olası nedenlerin Türkçe açıklaması burada yer alır.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button(role: .destructive) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { model.removalCandidate = model.program(programID) }
                } label: {
                    Label("Programı kaldır ve verilerini sil…", systemImage: "trash")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func saveAndClose() {
        var cleaned = settings
        cleaned.fixedWindowWidth = min(max(cleaned.fixedWindowWidth, 640), 7680)
        cleaned.fixedWindowHeight = min(max(cleaned.fixedWindowHeight, 480), 4320)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        model.updateProgram(programID) {
            $0.name = trimmedName
            $0.settings = cleaned
        }
        dismiss()
    }
}
