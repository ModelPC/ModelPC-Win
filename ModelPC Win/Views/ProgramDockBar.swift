import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// Uygulama içinde sürüklenen program (ızgara → çubuk, çubuk içinde sıralama). Info.plist'te tanımlıdır.
    static let modelPCProgram = UTType(exportedAs: "com.modelpc.win.program")
}

/// Sürükle-bırak ile taşınan program kimliği.
struct ProgramDragItem: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .modelPCProgram)
    }
}

/// Sürüklenirken imlecin altında görünen simge.
struct ProgramDragPreview: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: "macwindow").resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: 48, height: 48)
    }
}

/// Ana ekranın altındaki, macOS Dock'una benzeyen program çubuğu.
/// Solda sabitlenen programlar (sürükleyerek sıralanır), ayraçtan sonra sabitlenmemiş ama çalışan programlar.
struct ProgramDockBar: View {
    @EnvironmentObject private var model: AppModel
    @State private var hovered: UUID?
    @State private var isDropTargeted = false
    @State private var availableWidth: CGFloat = 800

    private let spacing: CGFloat = 12

    private var pinned: [WinProgram] { model.barPrograms.compactMap(model.program) }
    private var runningExtras: [WinProgram] {
        model.programs.filter { model.isRunning($0.id) && !model.isPinnedToBar($0.id) }
    }

    /// Çok program sabitlendiğinde simgeler, çubuk pencereye sığacak kadar küçülür.
    private var iconSize: CGFloat {
        let count = CGFloat(pinned.count + runningExtras.count)
        guard count > 0 else { return 44 }
        let fitting = (availableWidth - 120) / count - spacing
        return min(44, max(24, fitting.rounded(.down)))
    }

    var body: some View {
        content
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.12),
                                  lineWidth: isDropTargeted ? 2 : 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            // Çubuğun boş bir yerine bırakılan program sona sabitlenir.
            .dropDestination(for: ProgramDragItem.self) { items, _ in
                items.forEach { model.pinToBar($0.id) }
                return !items.isEmpty
            } isTargeted: { isDropTargeted = $0 }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: model.barPrograms)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: runningExtras.map(\.id))
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: AvailableWidthKey.self, value: proxy.size.width)
                }
            }
            .onPreferenceChange(AvailableWidthKey.self) { availableWidth = $0 }
    }

    @ViewBuilder private var content: some View {
        if pinned.isEmpty && runningExtras.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "pin")
                Text(isDropTargeted ? "Bırakın, çubuğa sabitlensin" : "Sık kullandığınız programları buraya sürükleyin")
            }
            .font(.callout)
            .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
            .frame(height: 51)
            .padding(.horizontal, 8)
        } else {
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(Array(pinned.enumerated()), id: \.element.id) { index, program in
                    item(program, pinnedIndex: index)
                }
                if !runningExtras.isEmpty {
                    if !pinned.isEmpty {
                        Divider()
                            .frame(height: iconSize * 0.8)
                            .padding(.bottom, 10)
                    }
                    ForEach(runningExtras) { item($0, pinnedIndex: nil) }
                }
            }
        }
    }

    private func item(_ program: WinProgram, pinnedIndex: Int?) -> some View {
        DockBarItem(program: program,
                    pinnedIndex: pinnedIndex,
                    size: iconSize,
                    scale: magnification(for: program.id),
                    showsLabel: hovered == program.id) { inside in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                if inside { hovered = program.id } else if hovered == program.id { hovered = nil }
            }
        }
        .zIndex(hovered == program.id ? 1 : 0)
    }

    /// Üzerine gelinen simge ve komşuları büyür (macOS Dock'undaki gibi).
    private func magnification(for id: UUID) -> CGFloat {
        guard let hovered else { return 1 }
        let order = (pinned + runningExtras).map(\.id)
        guard let a = order.firstIndex(of: hovered), let b = order.firstIndex(of: id) else { return 1 }
        switch abs(a - b) {
        case 0: return 1.3
        case 1: return 1.12
        default: return 1
        }
    }
}

private struct AvailableWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 800
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Çubuktaki tek bir program: simge, çalışıyor noktası, üzerine gelince ad etiketi.
private struct DockBarItem: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram
    /// Sabitlenmişse çubuktaki sırası; çalıştığı için geçici olarak gösteriliyorsa nil.
    let pinnedIndex: Int?
    let size: CGFloat
    let scale: CGFloat
    let showsLabel: Bool
    let onHover: (Bool) -> Void

    @State private var bounce = false
    @State private var isDropTargeted = false

    private var state: RunState? { model.runStates[program.id] }
    private var isLaunching: Bool { state == .preparing }

    var body: some View {
        VStack(spacing: 3) {
            ProgramIcon(program: program, size: size)
                .opacity(program.executableExists ? 1 : 0.4)
                .scaleEffect(scale, anchor: .bottom)
                .offset(y: bounce ? -size * 0.25 : 0)
            Circle()
                .fill(Color.primary.opacity(state == nil ? 0 : 0.7))
                .frame(width: 4, height: 4)
        }
        .frame(width: size)
        .overlay(alignment: .top) {
            if showsLabel { label }
        }
        .overlay(alignment: .leading) {
            // Sürüklenen program bu simgenin önüne yerleşecek.
            if isDropTargeted {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 3, height: size)
                    .offset(x: -8, y: -4)
            }
        }
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .onTapGesture(perform: activate)
        .contextMenu { menu }
        .draggable(ProgramDragItem(id: program.id)) {
            ProgramDragPreview(image: model.icons[program.id])
        }
        .modifier(ReorderDrop(pinnedIndex: pinnedIndex, isTargeted: $isDropTargeted))
        .onAppear { if isLaunching { setBounce(true) } }
        .onChange(of: isLaunching) { setBounce($0) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { activate() }
    }

    private var label: some View {
        Text(program.name)
            .font(.callout)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
            .fixedSize()
            // Sıfır yükseklikli çerçeve: etiketin alt kenarı simgenin üst kenarına oturur ve yukarı taşar;
            // ardından büyümüş simgenin biraz üstüne kaydırılır.
            .frame(height: 0, alignment: .bottom)
            .offset(y: -(size * (scale - 1) + 8))
            .transition(.opacity)
            .allowsHitTesting(false)
    }

    @ViewBuilder private var menu: some View {
        if model.isRunning(program.id) {
            Button("Durdur") { model.stop(program.id) }
            Button("Listede Göster") { model.selection = program.id }
        } else {
            Button("Çalıştır") { model.run(program.id) }
        }
        Divider()
        Button("Ayarlar…") { model.sheet = .settings(program.id) }
        Button("Günlüğü Göster") { model.sheet = .log(program.id) }
        Divider()
        Button(pinnedIndex != nil ? "Çubuktan Kaldır" : "Çubuğa Sabitle") { model.toggleBarPin(program.id) }
        Button(model.isDocked(program.id) ? "macOS Dock'undan Kaldır" : "macOS Dock'una Ekle") { model.toggleDock(program.id) }
    }

    /// Tıklama: çalışmıyorsa çalıştırır, çalışıyorsa listede seçer.
    private func activate() {
        if model.isRunning(program.id) {
            model.selection = program.id
        } else {
            model.run(program.id)
        }
    }

    /// Program açılırken simge macOS Dock'undaki gibi zıplar.
    private func setBounce(_ on: Bool) {
        withAnimation(on ? .easeInOut(duration: 0.32).repeatForever(autoreverses: true) : .easeOut(duration: 0.2)) {
            bounce = on
        }
    }

    private var accessibilityText: String {
        switch state {
        case .running: return "\(program.name), çalışıyor"
        case .preparing: return "\(program.name), başlatılıyor"
        case .stopping: return "\(program.name), durduruluyor"
        case nil: return program.name
        }
    }
}

/// Sabitlenmiş bir simgenin üzerine bırakılan program, o simgenin önüne yerleşir.
private struct ReorderDrop: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let pinnedIndex: Int?
    @Binding var isTargeted: Bool

    func body(content: Content) -> some View {
        if let pinnedIndex {
            content.dropDestination(for: ProgramDragItem.self) { items, _ in
                for item in items.reversed() { model.pinToBar(item.id, at: pinnedIndex) }
                return !items.isEmpty
            } isTargeted: { isTargeted = $0 }
        } else {
            content
        }
    }
}
