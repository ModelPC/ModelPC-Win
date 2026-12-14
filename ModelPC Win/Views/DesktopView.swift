import SwiftUI
import AppKit

/// Ayrı pencerede açılan Masaüstü ekranı: masaüstü kısayolları, Wine Sanal Masaüstü (explorer.exe),
/// görev çubuğu, Başlat menüsü ve canlı saat.
struct DesktopWindowView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.setupComplete {
                DesktopView()
            } else {
                SetupWizardView()
            }
        }
        .navigationTitle("ModelPC Win Masaüstü")
    }
}

struct DesktopView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppPreferences.Key.desktopWallpaper) private var wallpaperRaw = DesktopWallpaper.windowsBlue.rawValue
    @AppStorage(AppPreferences.Key.desktopResolution) private var resolutionRaw = DesktopResolution.wxga800.rawValue

    @State private var showStartMenu = false
    @State private var startSearch = ""
    @State private var isDropTargeted = false

    private var wallpaper: DesktopWallpaper {
        DesktopWallpaper(rawValue: wallpaperRaw) ?? .windowsBlue
    }

    private var resolution: DesktopResolution {
        DesktopResolution(rawValue: resolutionRaw) ?? .wxga800
    }

    private let shortcutColumns = [GridItem(.adaptive(minimum: 104, maximum: 118), spacing: 14, alignment: .top)]

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                desktopSurface
                DesktopTaskbar(
                    showStartMenu: $showStartMenu,
                    wallpaperRaw: $wallpaperRaw,
                    resolutionRaw: $resolutionRaw,
                    resolution: resolution,
                    onOpenStore: openStore,
                    onOpenMain: { model.showMainWindowFromDesktop() }
                )
            }

            if showStartMenu {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { closeStartMenu() }

                HStack {
                    DesktopStartMenu(
                        searchText: $startSearch,
                        resolution: resolution,
                        onDismiss: closeStartMenu,
                        onOpenStore: openStore,
                        onAddProgram: addProgram,
                        onInstallProgram: installProgram,
                        onOpenMain: {
                            closeStartMenu()
                            model.showMainWindowFromDesktop()
                        }
                    )
                    .padding(.leading, 12)
                    .padding(.bottom, 58)
                    Spacer()
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: showStartMenu)
        .dropDestination(for: URL.self) { urls, _ in
            model.activeWindow = .desktop
            let files = urls.filter(\.isFileURL)
            model.handleIncoming(urls: files)
            return !files.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        .onExitCommand {
            if showStartMenu {
                closeStartMenu()
            } else {
                model.selection = nil
            }
        }
        .modifier(AppModalPresenter(window: .desktop))
    }

    private var desktopSurface: some View {
        ZStack(alignment: .top) {
            DesktopWallpaperView(wallpaper: wallpaper)
                .contentShape(Rectangle())
                .onTapGesture {
                    model.selection = nil
                    closeStartMenu()
                }
                .contextMenu { desktopBackgroundMenu }

            VStack(spacing: 0) {
                if !model.activeWineDesktops.isEmpty {
                    activeWineDesktopBanner
                }

                ScrollView {
                    LazyVGrid(columns: shortcutColumns, alignment: .leading, spacing: 18) {
                        SystemDesktopShortcut(
                            title: "Wine Masaüstü",
                            subtitle: resolution.shortTitle,
                            systemImage: "desktopcomputer",
                            tint: Color(red: 0.14, green: 0.52, blue: 0.94),
                            isRunning: !model.activeWineDesktops.isEmpty
                        ) {
                            model.activeWindow = .desktop
                            model.openWineDesktop(resolution: resolution)
                        }
                        .contextMenu { wineDesktopMenu }

                        SystemDesktopShortcut(
                            title: "Mağaza",
                            subtitle: nil,
                            systemImage: "bag.fill",
                            tint: Color(red: 0.20, green: 0.65, blue: 0.45),
                            isRunning: false
                        ) {
                            openStore()
                        }

                        ForEach(model.programs) { program in
                            DesktopProgramShortcut(program: program)
                                .gesture(TapGesture(count: 2).onEnded {
                                    model.activeWindow = .desktop
                                    model.run(program.id)
                                })
                                .simultaneousGesture(TapGesture().onEnded {
                                    model.selection = program.id
                                    closeStartMenu()
                                })
                                .contextMenu { programMenu(program) }
                                .draggable(ProgramDragItem(id: program.id)) {
                                    ProgramDragPreview(image: model.icons[program.id])
                                }
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if model.programs.isEmpty {
                    emptyHintBanner
                        .padding(.bottom, 18)
                }
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                    .padding(14)
                    .allowsHitTesting(false)
            }
        }
    }

    private var activeWineDesktopBanner: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(model.activeWineDesktops.keys.sorted(by: { $0.uuidString < $1.uuidString })), id: \.self) { envID in
                    let state = model.activeWineDesktops[envID]
                    HStack(spacing: 8) {
                        if state == .running {
                            Circle().fill(Color.green).frame(width: 8, height: 8)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Text("Wine Sanal Masaüstü (\(model.wineDesktopLabel(for: envID)))")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.white)
                        Text(state == .preparing ? "Başlatılıyor…" : state == .stopping ? "Durduruluyor…" : resolution.shortTitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                        Button("Durdur") {
                            model.stopWineDesktop(envID)
                        }
                        .controlSize(.small)
                        .disabled(state == .stopping)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.45), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
    }

    private var emptyHintBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "desktopcomputer")
                .font(.title2)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("Masaüstünüz hazır")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Buraya .exe / .msi dosyası sürükleyin veya “Başlat”tan program ekleyin ya da Wine Masaüstü'nü açın.")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            Button("Program Ekle") { addProgram() }
            Button("Mağaza") { openStore() }
                .buttonStyle(.borderedProminent)
        }
        .padding(14)
        .background(.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.16)))
        .padding(.horizontal, 22)
    }

    // MARK: - Menüler

    @ViewBuilder private var desktopBackgroundMenu: some View {
        Button("Wine Sanal Masaüstünü Aç (\(resolution.shortTitle))") {
            model.activeWindow = .desktop
            model.openWineDesktop(resolution: resolution)
        }
        Menu("Wine Masaüstü Çözünürlüğü") {
            ForEach(DesktopResolution.allCases) { item in
                Button {
                    resolutionRaw = item.rawValue
                } label: {
                    if item == resolution {
                        Label(item.title, systemImage: "checkmark")
                    } else {
                        Text(item.title)
                    }
                }
            }
        }
        Divider()
        Button("Program Ekle…") { addProgram() }
        Button("Program Kur…") { installProgram() }
        Button("Mağaza…") { openStore() }
        Divider()
        Menu("Arka Plan") {
            ForEach(DesktopWallpaper.allCases) { theme in
                Button {
                    wallpaperRaw = theme.rawValue
                } label: {
                    if theme == wallpaper {
                        Label(theme.title, systemImage: "checkmark")
                    } else {
                        Text(theme.title)
                    }
                }
            }
        }
        Button("Masaüstü Klasörünü Finder'da Aç") {
            model.activeWindow = .desktop
            model.revealWineDesktopFolder()
        }
        Divider()
        Button("Kütüphane Penceresini Göster") { model.showMainWindowFromDesktop() }
    }

    @ViewBuilder private var wineDesktopMenu: some View {
        Button("Ortak Wine Masaüstünü Aç (\(resolution.shortTitle))") {
            model.activeWindow = .desktop
            model.openWineDesktop(resolution: resolution)
        }
        if !model.programs.isEmpty {
            Menu("Bir Programın Alanında Aç") {
                ForEach(model.programs) { program in
                    Button(program.name) {
                        model.activeWindow = .desktop
                        model.openWineDesktop(forProgramID: program.id, resolution: resolution)
                    }
                }
            }
        }
        Divider()
        Button("Masaüstü Klasörünü Finder'da Aç") {
            model.activeWindow = .desktop
            model.revealWineDesktopFolder()
        }
    }

    @ViewBuilder private func programMenu(_ program: WinProgram) -> some View {
        if model.isRunning(program.id) {
            Button("Durdur") { model.stop(program.id) }
        } else {
            Button("Çalıştır") {
                model.activeWindow = .desktop
                model.run(program.id)
            }
            Button("Wine Sanal Masaüstünde Çalıştır (\(resolution.shortTitle))") {
                model.activeWindow = .desktop
                model.runInVirtualDesktop(program.id, resolution: resolution)
            }
        }
        Button("Bu Programın Wine Masaüstünü Aç") {
            model.activeWindow = .desktop
            model.openWineDesktop(forProgramID: program.id, resolution: resolution)
        }
        Divider()
        Button("Ayarlar…") {
            model.activeWindow = .desktop
            model.sheet = .settings(program.id)
        }
        Button("Günlüğü Göster") {
            model.activeWindow = .desktop
            model.sheet = .log(program.id)
        }
        Button(model.isPinnedToBar(program.id) ? "Görev Çubuğundan Kaldır" : "Görev Çubuğuna Sabitle") {
            model.toggleBarPin(program.id)
        }
        Divider()
        Button("C: Sürücüsünü Finder'da Aç") {
            model.activeWindow = .desktop
            model.revealDriveC(program.id)
        }
        Button("Dosyayı Finder'da Göster") {
            NSWorkspace.shared.activateFileViewerSelecting([program.executableURL])
        }
        Divider()
        Button("Listeden Kaldır…", role: .destructive) {
            model.activeWindow = .desktop
            model.removalCandidate = program
        }
    }

    // MARK: - Eylemler

    private func closeStartMenu() {
        showStartMenu = false
        startSearch = ""
    }

    private func openStore() {
        closeStartMenu()
        model.activeWindow = .desktop
        model.presentStore()
    }

    private func addProgram() {
        closeStartMenu()
        model.activeWindow = .desktop
        model.presentAddPanel()
    }

    private func installProgram() {
        closeStartMenu()
        model.activeWindow = .desktop
        model.presentInstallPanel()
    }
}

// MARK: - Arka Plan

private struct DesktopWallpaperView: View {
    let wallpaper: DesktopWallpaper

    var body: some View {
        ZStack {
            LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [glowColor.opacity(0.45), .clear],
                center: UnitPoint(x: 0.25, y: 0.25),
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [secondaryGlowColor.opacity(0.35), .clear],
                center: UnitPoint(x: 0.78, y: 0.72),
                startRadius: 20,
                endRadius: 480
            )
        }
    }

    private var gradientColors: [Color] {
        switch wallpaper {
        case .windowsBlue:
            return [Color(red: 0.05, green: 0.14, blue: 0.34), Color(red: 0.07, green: 0.27, blue: 0.56), Color(red: 0.04, green: 0.12, blue: 0.26)]
        case .midnight:
            return [Color(red: 0.07, green: 0.08, blue: 0.14), Color(red: 0.12, green: 0.16, blue: 0.28), Color(red: 0.05, green: 0.06, blue: 0.10)]
        case .emerald:
            return [Color(red: 0.04, green: 0.20, blue: 0.22), Color(red: 0.06, green: 0.34, blue: 0.32), Color(red: 0.03, green: 0.14, blue: 0.16)]
        case .graphite:
            return [Color(red: 0.14, green: 0.15, blue: 0.17), Color(red: 0.22, green: 0.23, blue: 0.26), Color(red: 0.10, green: 0.11, blue: 0.13)]
        }
    }

    private var glowColor: Color {
        switch wallpaper {
        case .windowsBlue: return Color(red: 0.22, green: 0.62, blue: 0.98)
        case .midnight: return Color(red: 0.35, green: 0.45, blue: 0.90)
        case .emerald: return Color(red: 0.15, green: 0.76, blue: 0.64)
        case .graphite: return Color(red: 0.45, green: 0.52, blue: 0.62)
        }
    }

    private var secondaryGlowColor: Color {
        switch wallpaper {
        case .windowsBlue: return Color(red: 0.12, green: 0.80, blue: 0.92)
        case .midnight: return Color(red: 0.55, green: 0.30, blue: 0.78)
        case .emerald: return Color(red: 0.25, green: 0.58, blue: 0.85)
        case .graphite: return Color(red: 0.35, green: 0.40, blue: 0.48)
        }
    }
}

// MARK: - Masaüstü Kısayolları

private struct SystemDesktopShortcut: View {
    let title: String
    let subtitle: String?
    let systemImage: String
    let tint: Color
    let isRunning: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 52, height: 52)
                    .overlay {
                        Image(systemName: systemImage)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.32), radius: 5, y: 2)

                if isRunning {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        .offset(x: 3, y: 3)
                }
            }

            VStack(spacing: 1) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .frame(width: 104)
        .background(Color.white.opacity(isHovered ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2, perform: action)
        .help("\(title) (çift tıklayarak açın)")
    }
}

private struct DesktopProgramShortcut: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram
    @State private var isHovered = false

    private var isSelected: Bool { model.selection == program.id }
    private var runState: RunState? { model.runStates[program.id] }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                ProgramIcon(program: program, size: 52)
                    .opacity(program.executableExists ? 1 : 0.45)
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            }
            .overlay(alignment: .bottomLeading) {
                Image(systemName: "arrow.up.right.square.fill")
                    .font(.system(size: 13))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.primary, Color.white.opacity(0.92))
                    .offset(x: -2, y: 2)
            }
            .overlay(alignment: .bottomTrailing) {
                if runState == .running {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        .offset(x: 3, y: 3)
                } else if runState != nil {
                    ProgressView()
                        .controlSize(.mini)
                        .padding(2)
                        .background(.regularMaterial, in: Circle())
                        .offset(x: 4, y: 4)
                } else if program.lastRunFailed {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .orange)
                        .offset(x: 4, y: 4)
                }
            }

            Text(program.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(isSelected ? Color.accentColor.opacity(0.85) : .clear, in: RoundedRectangle(cornerRadius: 4))
                .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .frame(width: 104)
        .background(
            Color.white.opacity(isSelected ? 0.18 : isHovered ? 0.11 : 0),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.35), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help("\(program.name) — Çift tıklayarak çalıştırın")
    }
}

// MARK: - Görev Çubuğu

private struct DesktopTaskbar: View {
    @EnvironmentObject private var model: AppModel
    @Binding var showStartMenu: Bool
    @Binding var wallpaperRaw: String
    @Binding var resolutionRaw: String
    let resolution: DesktopResolution
    let onOpenStore: () -> Void
    let onOpenMain: () -> Void

    @State private var showRunningPopover = false

    private var pinnedPrograms: [WinProgram] { model.barPrograms.compactMap(model.program) }
    private var runningExtras: [WinProgram] {
        model.programs.filter { model.isRunning($0.id) && !model.isPinnedToBar($0.id) }
    }
    private var taskbarPrograms: [WinProgram] { pinnedPrograms + runningExtras }
    private var activeCount: Int { model.runStates.count + model.activeWineDesktops.count }

    var body: some View {
        HStack(spacing: 8) {
            // Başlat düğmesi
            Button {
                showStartMenu.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(red: 0.32, green: 0.72, blue: 1.0))
                    Text("Başlat")
                        .font(.callout.weight(.semibold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(showStartMenu ? Color.white.opacity(0.22) : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white.opacity(showStartMenu ? 0.3 : 0.1), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .help("Başlat menüsünü aç")

            Divider()
                .frame(height: 22)
                .overlay(Color.white.opacity(0.18))

            // Sabitlenen ve çalışan programlar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(taskbarPrograms) { program in
                        TaskbarProgramButton(program: program, resolution: resolution)
                    }

                    if !model.activeWineDesktops.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 14))
                                .foregroundStyle(Color(red: 0.45, green: 0.80, blue: 1.0))
                            Text("Wine Masaüstü")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(alignment: .bottom) {
                            Capsule()
                                .fill(Color.green)
                                .frame(width: 18, height: 2.5)
                                .padding(.bottom, 1)
                        }
                        .onTapGesture { showRunningPopover.toggle() }
                    }
                }
            }
            .dropDestination(for: ProgramDragItem.self) { items, _ in
                items.forEach { model.pinToBar($0.id) }
                return !items.isEmpty
            }

            Spacer(minLength: 8)

            // Sistem tepsisi
            HStack(spacing: 8) {
                if activeCount > 0 {
                    Button {
                        showRunningPopover.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(Color.green).frame(width: 7, height: 7)
                            Text("\(activeCount) çalışıyor")
                                .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .popover(isPresented: $showRunningPopover, arrowEdge: .top) {
                        RunningProcessesPopover()
                            .environmentObject(model)
                    }
                }

                Menu {
                    Button("Ortak Wine Masaüstünü Aç (\(resolution.shortTitle))") {
                        model.activeWindow = .desktop
                        model.openWineDesktop(resolution: resolution)
                    }
                    if !model.programs.isEmpty {
                        Menu("Programın Alanında Aç") {
                            ForEach(model.programs) { program in
                                Button(program.name) {
                                    model.activeWindow = .desktop
                                    model.openWineDesktop(forProgramID: program.id, resolution: resolution)
                                }
                            }
                        }
                    }
                    Divider()
                    Menu("Çözünürlük: \(resolution.shortTitle)") {
                        ForEach(DesktopResolution.allCases) { item in
                            Button {
                                resolutionRaw = item.rawValue
                            } label: {
                                if item == resolution {
                                    Label(item.title, systemImage: "checkmark")
                                } else {
                                    Text(item.title)
                                }
                            }
                        }
                    }
                    Menu("Arka Plan") {
                        ForEach(DesktopWallpaper.allCases) { theme in
                            Button {
                                wallpaperRaw = theme.rawValue
                            } label: {
                                if theme.rawValue == wallpaperRaw {
                                    Label(theme.title, systemImage: "checkmark")
                                } else {
                                    Text(theme.title)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "display")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Wine Sanal Masaüstü (explorer.exe)")

                Button(action: onOpenStore) {
                    Image(systemName: "bag")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Mağaza")

                Button(action: onOpenMain) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Program Kütüphanesi (Ana Pencere)")

                Divider()
                    .frame(height: 22)
                    .overlay(Color.white.opacity(0.18))

                TaskbarClock()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(Color(red: 0.07, green: 0.09, blue: 0.14).opacity(0.88))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1)
        }
    }
}

private struct TaskbarProgramButton: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram
    let resolution: DesktopResolution
    @State private var isHovered = false

    private var runState: RunState? { model.runStates[program.id] }
    private var isSelected: Bool { model.selection == program.id }

    var body: some View {
        HStack(spacing: 6) {
            ProgramIcon(program: program, size: 22)
            Text(program.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: 110, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Color.white.opacity(runState != nil ? 0.16 : isHovered || isSelected ? 0.12 : 0.05),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(alignment: .bottom) {
            if let runState {
                Capsule()
                    .fill(runState == .running ? Color.green : Color.orange)
                    .frame(width: 18, height: 2.5)
                    .padding(.bottom, 1)
            } else if model.isPinnedToBar(program.id) {
                Capsule()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 6, height: 2.5)
                    .padding(.bottom, 1)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            model.activeWindow = .desktop
            if model.isRunning(program.id) {
                model.selection = program.id
            } else {
                model.run(program.id)
            }
        }
        .contextMenu {
            if model.isRunning(program.id) {
                Button("Durdur") { model.stop(program.id) }
            } else {
                Button("Çalıştır") {
                    model.activeWindow = .desktop
                    model.run(program.id)
                }
                Button("Wine Sanal Masaüstünde Çalıştır") {
                    model.activeWindow = .desktop
                    model.runInVirtualDesktop(program.id, resolution: resolution)
                }
            }
            Divider()
            Button("Ayarlar…") {
                model.activeWindow = .desktop
                model.sheet = .settings(program.id)
            }
            Button(model.isPinnedToBar(program.id) ? "Görev Çubuğundan Kaldır" : "Görev Çubuğuna Sabitle") {
                model.toggleBarPin(program.id)
            }
        }
        .help(runState == .running ? "\(program.name) (çalışıyor)" : program.name)
    }
}

private struct TaskbarClock: View {
    private static let turkishLocale = Locale(identifier: "tr_TR")

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let date = context.date
            VStack(alignment: .trailing, spacing: 1) {
                Text(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Self.turkishLocale)))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                Text(date.formatted(.dateTime.day().month(.abbreviated).year().locale(Self.turkishLocale)))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 4)
        }
    }
}

// MARK: - Çalışan Programlar Açılır Penceresi

private struct RunningProcessesPopover: View {
    @EnvironmentObject private var model: AppModel

    private var runningPrograms: [WinProgram] {
        model.programs.filter { model.runStates[$0.id] != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Çalışan Oturumlar")
                    .font(.headline)
                Spacer()
                if runningPrograms.count + model.activeWineDesktops.count > 1 {
                    Button("Tümünü Durdur") {
                        Task { await model.stopAll() }
                    }
                    .controlSize(.small)
                }
            }

            Divider()

            if runningPrograms.isEmpty && model.activeWineDesktops.isEmpty {
                Text("Şu anda çalışan program yok.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(runningPrograms) { program in
                    HStack(spacing: 8) {
                        ProgramIcon(program: program, size: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(program.name).lineLimit(1)
                            Text(stateLabel(model.runStates[program.id]))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Durdur") { model.stop(program.id) }
                            .controlSize(.small)
                            .disabled(model.runStates[program.id] == .stopping)
                    }
                }

                ForEach(Array(model.activeWineDesktops.keys.sorted(by: { $0.uuidString < $1.uuidString })), id: \.self) { envID in
                    HStack(spacing: 8) {
                        Image(systemName: "desktopcomputer")
                            .frame(width: 22, height: 22)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Wine Masaüstü (\(model.wineDesktopLabel(for: envID)))").lineLimit(1)
                            Text(stateLabel(model.activeWineDesktops[envID]))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Durdur") { model.stopWineDesktop(envID) }
                            .controlSize(.small)
                            .disabled(model.activeWineDesktops[envID] == .stopping)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func stateLabel(_ state: RunState?) -> String {
        switch state {
        case .preparing: return "Hazırlanıyor…"
        case .running: return "Çalışıyor"
        case .stopping: return "Durduruluyor…"
        case nil: return ""
        }
    }
}

// MARK: - Başlat Menüsü

private struct DesktopStartMenu: View {
    @EnvironmentObject private var model: AppModel
    @Binding var searchText: String
    let resolution: DesktopResolution
    let onDismiss: () -> Void
    let onOpenStore: () -> Void
    let onAddProgram: () -> Void
    let onInstallProgram: () -> Void
    let onOpenMain: () -> Void

    private var filteredPrograms: [WinProgram] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return model.programs }
        return model.programs.filter {
            $0.name.localizedStandardContains(query) || $0.executableURL.lastPathComponent.localizedStandardContains(query)
        }
    }

    private var activeCount: Int {
        model.runStates.count + model.activeWineDesktops.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Arama kutusu
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Programlarda ara…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Hızlı İşlemler
            VStack(alignment: .leading, spacing: 8) {
                Text("Hızlı Erişim")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                    StartQuickTile(title: "Mağaza", symbol: "bag.fill", tint: .green, action: onOpenStore)
                    StartQuickTile(title: "Program Kur", symbol: "shippingbox.fill", tint: .orange, action: onInstallProgram)
                    StartQuickTile(title: "Program Ekle", symbol: "plus.app.fill", tint: .blue, action: onAddProgram)
                    StartQuickTile(title: "Wine Masaüstü", symbol: "desktopcomputer", tint: .indigo) {
                        onDismiss()
                        model.activeWindow = .desktop
                        model.openWineDesktop(resolution: resolution)
                    }
                    StartQuickTile(title: "Kütüphane", symbol: "square.grid.2x2.fill", tint: .teal, action: onOpenMain)
                    StartSettingsTile(onBeforeOpen: onDismiss)
                }
            }

            Divider()

            // Programlar
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Programlar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(filteredPrograms.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if filteredPrograms.isEmpty {
                    Text(model.programs.isEmpty ? "Henüz program eklenmedi." : "Eşleşen program yok.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(filteredPrograms) { program in
                                StartProgramRow(program: program, resolution: resolution, onAction: onDismiss)
                            }
                        }
                    }
                    .frame(maxHeight: 210)
                }
            }

            Divider()

            // Alt bilgi ve durdurma
            HStack {
                Label("Wine \(WineDistribution.displayVersion)", systemImage: "laptopcomputer")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                if activeCount > 0 {
                    Button {
                        Task { await model.stopAll() }
                    } label: {
                        Label("Tümünü Durdur (\(activeCount))", systemImage: "stop.circle")
                            .font(.caption.weight(.medium))
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(16)
        .frame(width: 410)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 22, y: 8)
    }
}

private struct StartQuickTile: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(isHovered ? 0.11 : 0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct StartSettingsTile: View {
    let onBeforeOpen: () -> Void
    @State private var isHovered = false

    var body: some View {
        Group {
            if #available(macOS 14.0, *) {
                SettingsLink {
                    labelContent
                }
                .simultaneousGesture(TapGesture().onEnded { onBeforeOpen() })
            } else {
                Button {
                    onBeforeOpen()
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    labelContent
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var labelContent: some View {
        HStack(spacing: 8) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Color.gray.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("Ayarlar")
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(isHovered ? 0.11 : 0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct StartProgramRow: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram
    let resolution: DesktopResolution
    let onAction: () -> Void
    @State private var isHovered = false

    private var isRunning: Bool { model.isRunning(program.id) }

    var body: some View {
        HStack(spacing: 10) {
            ProgramIcon(program: program, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(program.name)
                    .font(.callout)
                    .lineLimit(1)
                if isRunning {
                    Text("Çalışıyor")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            }
            Spacer()
            if isRunning {
                Button("Durdur") {
                    model.stop(program.id)
                }
                .controlSize(.small)
            } else {
                Button {
                    onAction()
                    model.activeWindow = .desktop
                    model.runInVirtualDesktop(program.id, resolution: resolution)
                } label: {
                    Image(systemName: "display")
                }
                .buttonStyle(.borderless)
                .help("Wine Sanal Masaüstünde Çalıştır (\(resolution.shortTitle))")

                Button {
                    onAction()
                    model.activeWindow = .desktop
                    model.run(program.id)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderless)
                .help("Çalıştır")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(isHovered ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            if isRunning {
                model.selection = program.id
                onAction()
            } else {
                onAction()
                model.activeWindow = .desktop
                model.run(program.id)
            }
        }
    }
}
