import SwiftUI

/// Izgaradaki tek bir program: simge, ad ve durum.
struct ProgramTile: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram
    @State private var isHovered = false

    private var isSelected: Bool { model.selection == program.id }
    private var runState: RunState? { model.runStates[program.id] }
    private var isPreparing: Bool { model.preparingEnvironments.contains(program.environmentID) }

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                ProgramIcon(program: program, size: 64)
                    .opacity(program.executableExists ? 1 : 0.4)
                badge
                    .offset(x: 6, y: 4)
            }
            .frame(width: 84, height: 78)
            .background(Color.primary.opacity(isSelected ? 0.10 : isHovered ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 12))

            Text(program.name)
                .font(.callout)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))

            Text(statusText)
                .font(.caption)
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .frame(height: 14)
        }
        .frame(width: 128)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(program.name), \(statusText)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        // VoiceOver ve klavye erişimi: varsayılan eylem seçer, ek eylem çalıştırır.
        .accessibilityAction { model.selection = program.id }
        .accessibilityAction(named: Text("Çalıştır")) { model.run(program.id) }
    }

    @ViewBuilder private var badge: some View {
        if runState == .running {
            Image(systemName: "play.circle.fill")
                .font(.system(size: 20))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .green)
        } else if runState != nil || isPreparing {
            ProgressView()
                .controlSize(.small)
                .padding(3)
                .background(.regularMaterial, in: Circle())
        } else if program.lastRunFailed {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 20))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .orange)
        }
    }

    private var statusText: String {
        switch runState {
        case .running: return "Çalışıyor"
        case .preparing: return "Başlatılıyor…"
        case .stopping: return "Durduruluyor…"
        case nil:
            if isPreparing { return "Hazırlanıyor…" }
            if !program.executableExists { return "Dosya bulunamadı" }
            if program.lastRunFailed { return "Açılamadı" }
            return ""
        }
    }

    private var statusColor: Color {
        switch runState {
        case .running: return .green
        case nil where program.lastRunFailed || !program.executableExists: return .orange
        default: return .secondary
        }
    }
}

struct ProgramIcon: View {
    @EnvironmentObject private var model: AppModel
    let program: WinProgram
    let size: CGFloat

    var body: some View {
        if let image = model.icons[program.id] {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(LinearGradient(colors: [Color.accentColor.opacity(0.85), Color.accentColor.opacity(0.55)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.86, height: size * 0.86)
                .overlay {
                    Image(systemName: program.isMSI ? "shippingbox.fill" : "macwindow")
                        .font(.system(size: size * 0.4, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(width: size, height: size)
        }
    }
}
