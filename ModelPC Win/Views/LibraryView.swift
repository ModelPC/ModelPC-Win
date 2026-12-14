import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if model.setupComplete {
                LibraryView()
            } else {
                SetupWizardView()
            }
        }
        .navigationTitle("ModelPC Win")
        .onChange(of: model.openDesktopRequest) { _ in
            guard model.setupComplete else { return }
            openWindow(id: "desktop")
        }
    }
}

/// Ana ekran: eklenen Windows programlarının ızgara görünümü.
struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isDropTargeted = false
    @State private var searchText = ""
    @AppStorage(AppPreferences.Key.librarySort) private var sort = LibrarySort.added
    @AppStorage(AppPreferences.Key.showProgramBar) private var showProgramBar = true

    private let columns = [GridItem(.adaptive(minimum: 128, maximum: 150), spacing: 16, alignment: .top)]

    private var visiblePrograms: [WinProgram] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matching = query.isEmpty ? model.programs : model.programs.filter {
            $0.name.localizedStandardContains(query) || $0.executableURL.lastPathComponent.localizedStandardContains(query)
        }
        // Liste zaten eklenme sırasında tutulur.
        return sort == .added ? matching : matching.sorted(by: sort.areInIncreasingOrder)
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if model.programs.isEmpty {
                    EmptyLibraryView(isDropTargeted: isDropTargeted)
                } else if visiblePrograms.isEmpty {
                    NoResultsView(query: searchText) { searchText = "" }
                } else {
                    programGrid
                }
            }
            // Izgara, yüzen program çubuğunun altından kayar; son sıra çubuğun üstünde kalır.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showProgramBar && !model.programs.isEmpty {
                    ProgramDockBar()
                }
            }
            RunningBar()
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.activeWindow = .main
            let files = urls.filter(\.isFileURL)
            model.handleIncoming(urls: files)
            return !files.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        .toolbar { LibraryToolbar(sort: $sort) }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Programlarda ara")
        .onExitCommand { model.selection = nil }
        .modifier(AppModalPresenter(window: .main))
    }

    private var programGrid: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .center, spacing: 22) {
                ForEach(visiblePrograms) { program in
                    ProgramTile(program: program)
                        .gesture(TapGesture(count: 2).onEnded { model.run(program.id) })
                        .simultaneousGesture(TapGesture().onEnded { model.selection = program.id })
                        .contextMenu { ProgramContextMenu(program: program) }
                        .help(tooltip(for: program))
                        // Program çubuğuna sürükleyip sabitlemek için.
                        .draggable(ProgramDragItem(id: program.id)) {
                            ProgramDragPreview(image: model.icons[program.id])
                        }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.selection = nil }
        )
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
    }

    private func tooltip(for program: WinProgram) -> String {
        var lines = [program.name]
        if let lastRun = program.lastRunAt {
            lines.append("Son çalıştırma: \(lastRun.formatted(.relative(presentation: .named)))")
        } else {
            lines.append("Henüz çalıştırılmadı")
        }
        if model.isDocked(program.id) { lines.append("Dock'ta") }
        lines.append(program.executablePath)
        return lines.joined(separator: "\n")
    }
}

private struct LibraryToolbar: ToolbarContent {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Binding var sort: LibrarySort

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if let program = model.selectedProgram {
                if model.isRunning(program.id) {
                    Button { model.stop(program.id) } label: { Label("Durdur", systemImage: "stop.fill") }
                        .help("Programı durdur")
                        .disabled(model.runStates[program.id] == .stopping)
                } else {
                    Button { model.run(program.id) } label: { Label("Çalıştır", systemImage: "play.fill") }
                        .help("Programı çalıştır")
                }
                Button { model.sheet = .settings(program.id) } label: { Label("Ayarlar", systemImage: "slider.horizontal.3") }
                    .help("Program ayarları")
                Button { model.toggleDock(program.id) } label: {
                    model.isDocked(program.id)
                        ? Label("Dock'tan Kaldır", systemImage: "dock.arrow.down.rectangle")
                        : Label("Dock'a Ekle", systemImage: "dock.arrow.up.rectangle")
                }
                .help(model.isDocked(program.id) ? "Programı Dock'tan kaldır" : "Programı Dock'a ekle; tek tıkla açılsın")
            }
            if model.programs.count > 1 {
                Menu {
                    Picker("Sırala", selection: $sort) {
                        ForEach(LibrarySort.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sırala", systemImage: "arrow.up.arrow.down")
                }
                .help("Programları sırala: \(sort.title)")
            }
            Button { openWindow(id: "desktop") } label: { Label("Masaüstü", systemImage: "desktopcomputer") }
                .help("Masaüstü ekranını ayrı pencerede aç")
            Button { model.presentStore() } label: { Label("Mağaza", systemImage: "bag") }
                .help("Ücretsiz Windows programlarını indirip kur")
            Button { model.presentInstallPanel() } label: { Label("Program Kur", systemImage: "shippingbox") }
                .help("Kurulum dosyası (setup.exe, .msi) çalıştır")
            Button { model.presentAddPanel() } label: { Label("Program Ekle", systemImage: "plus") }
                .help("Windows programı (.exe) ekle")
            AppSettingsButton()
        }
    }
}

/// Ana ekrandan uygulama Ayarlar penceresini açar (⌘, ile aynı).
struct AppSettingsButton: View {
    var body: some View {
        if #available(macOS 14.0, *) {
            SettingsLink { Label("Uygulama Ayarları", systemImage: "gearshape") }
                .help("ModelPC Win ayarları")
        } else {
            Button {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                NSApp.activate(ignoringOtherApps: true)
            } label: { Label("Uygulama Ayarları", systemImage: "gearshape") }
                .help("ModelPC Win ayarları")
        }
    }
}

struct ProgramContextMenu: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram

    var body: some View {
        if model.isRunning(program.id) {
            Button("Durdur") { model.stop(program.id) }
        } else {
            Button("Çalıştır") { model.run(program.id) }
            Button("Wine Sanal Masaüstünde Çalıştır") {
                let raw = UserDefaults.standard.string(forKey: AppPreferences.Key.desktopResolution) ?? ""
                let resolution = DesktopResolution(rawValue: raw) ?? .wxga800
                model.runInVirtualDesktop(program.id, resolution: resolution)
            }
        }
        Divider()
        Button("Ayarlar…") { model.sheet = .settings(program.id) }
        Button("Günlüğü Göster") { model.sheet = .log(program.id) }
        Button(model.isPinnedToBar(program.id) ? "Çubuktan Kaldır" : "Çubuğa Sabitle") { model.toggleBarPin(program.id) }
        Button(model.isDocked(program.id) ? "Dock'tan Kaldır" : "Dock'a Ekle") { model.toggleDock(program.id) }
        Divider()
        Button("C: Sürücüsünü Finder'da Aç") { model.revealDriveC(program.id) }
        Button("Dosyayı Finder'da Göster") {
            NSWorkspace.shared.activateFileViewerSelecting([program.executableURL])
        }
        Divider()
        Button("Listeden Kaldır…", role: .destructive) { model.removalCandidate = program }
    }
}

private struct EmptyLibraryView: View {
    @EnvironmentObject private var model: AppModel
    let isDropTargeted: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
            Text("Henüz program eklenmedi")
                .font(.title2.weight(.semibold))
            Text("Bir Windows programını (.exe) veya kurulum dosyasını (setup.exe, .msi) bu pencereye sürükleyip bırakın.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 12) {
                Button { model.presentAddPanel() } label: { Label("Program Ekle", systemImage: "plus") }
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                Button { model.presentInstallPanel() } label: { Label("Program Kur", systemImage: "shippingbox") }
                    .controlSize(.large)
                Button { model.presentStore() } label: { Label("Mağazaya Göz At", systemImage: "bag") }
                    .controlSize(.large)
            }
            .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .background((isDropTargeted ? Color.accentColor.opacity(0.06) : Color.clear),
                            in: RoundedRectangle(cornerRadius: 18))
                .padding(24)
        }
    }
}

/// Arama sonucu boşsa.
private struct NoResultsView: View {
    let query: String
    let clear: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("“\(query)” ile eşleşen program yok")
                .font(.title3.weight(.semibold))
            Text("Farklı bir ad deneyin veya aramayı temizleyin.")
                .foregroundStyle(.secondary)
            Button("Aramayı Temizle", action: clear)
                .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Alt çubuk: çalışan programlar ve Durdur düğmeleri.
struct RunningBar: View {
    @EnvironmentObject private var model: AppModel

    private var active: [WinProgram] { model.programs.filter { model.runStates[$0.id] != nil } }
    private var activeDesktops: [UUID] {
        model.activeWineDesktops.keys.sorted { $0.uuidString < $1.uuidString }
    }
    private var preparing: Int {
        model.preparingEnvironments.filter { id in
            !active.contains { $0.environmentID == id } && model.activeWineDesktops[id] == nil
        }.count
    }

    var body: some View {
        if !active.isEmpty || !activeDesktops.isEmpty || preparing > 0 {
            VStack(spacing: 0) {
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(active) { program in
                            HStack(spacing: 8) {
                                Button { model.selection = program.id } label: {
                                    HStack(spacing: 8) {
                                        stateIndicator(model.runStates[program.id])
                                        ProgramIcon(program: program, size: 18)
                                        Text(program.name).lineLimit(1)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Listede göster")
                                Text(stateText(model.runStates[program.id]))
                                    .foregroundStyle(.secondary)
                                Button("Durdur") { model.stop(program.id) }
                                    .controlSize(.small)
                                    .disabled(model.runStates[program.id] == .stopping)
                            }
                        }
                        ForEach(activeDesktops, id: \.self) { envID in
                            HStack(spacing: 8) {
                                stateIndicator(model.activeWineDesktops[envID])
                                Image(systemName: "desktopcomputer")
                                    .foregroundStyle(Color.accentColor)
                                Text("Wine Masaüstü (\(model.wineDesktopLabel(for: envID)))").lineLimit(1)
                                Text(stateText(model.activeWineDesktops[envID]))
                                    .foregroundStyle(.secondary)
                                Button("Durdur") { model.stopWineDesktop(envID) }
                                    .controlSize(.small)
                                    .disabled(model.activeWineDesktops[envID] == .stopping)
                            }
                        }
                        if preparing > 0 {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Windows alanı hazırlanıyor…").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
            .background(.bar)
        }
    }

    @ViewBuilder private func stateIndicator(_ state: RunState?) -> some View {
        switch state {
        case .running:
            Circle().fill(.green).frame(width: 8, height: 8)
        default:
            ProgressView().controlSize(.small)
        }
    }

    private func stateText(_ state: RunState?) -> String {
        switch state {
        case .preparing: return "Hazırlanıyor…"
        case .running: return "Çalışıyor"
        case .stopping: return "Durduruluyor…"
        case nil: return ""
        }
    }
}
