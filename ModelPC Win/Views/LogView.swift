import SwiftUI
import AppKit

/// "Günlüğü göster": olası nedenlerin Türkçe açıklaması + ham çıktı.
struct LogView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let programID: UUID
    @State private var text = ""
    @State private var shownText = ""
    @State private var diagnoses: [Diagnosis] = []
    @State private var copied = false
    @State private var errorsOnly = false

    private var program: WinProgram? { model.program(programID) }
    private var isRunning: Bool { model.isRunning(programID) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Günlük").font(.title3.weight(.semibold))
                    Text(program?.name ?? "").foregroundStyle(.secondary)
                }
                if isRunning {
                    Label("Canlı", systemImage: "circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.green.opacity(0.12), in: Capsule())
                        .help("Program çalışırken günlük kendiliğinden yenilenir")
                }
                Spacer()
                Toggle("Yalnızca hatalar", isOn: $errorsOnly)
                    .toggleStyle(.checkbox)
                    .disabled(text.isEmpty)
                    .help("Yalnızca hata içeren satırları göster")
                Button { reload() } label: { Label("Yenile", systemImage: "arrow.clockwise") }
            }
            .padding(16)

            Divider()

            if !diagnoses.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Olası nedenler").font(.headline)
                        ForEach(diagnoses) { DiagnosisCard(diagnosis: $0, programID: programID) }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                Divider()
            } else if !text.isEmpty {
                Label("Bilinen bir hata kalıbı bulunamadı. Ayrıntılar aşağıdaki teknik çıktıda.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }

            if text.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Henüz günlük yok. Program çalıştırıldığında çıktısı burada görünür.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geometry in
                    ScrollView([.vertical, .horizontal]) {
                        Text(shownText.isEmpty ? "Hata içeren satır bulunamadı." : shownText)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .topLeading)
                    }
                }
                .background(Color(nsColor: .textBackgroundColor))
            }

            Divider()
            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(shownText, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                } label: { Label(copied ? "Kopyalandı" : "Kopyala", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    .disabled(shownText.isEmpty)
                    .help(errorsOnly ? "Gösterilen hata satırlarını kopyala" : "Günlüğün tamamını kopyala")
                Button {
                    if let url = program?.logURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                } label: { Label("Finder'da Göster", systemImage: "folder") }
                    .disabled(text.isEmpty)
                Spacer()
                if isRunning {
                    Button { model.stop(programID) } label: { Label("Durdur", systemImage: "stop.fill") }
                        .disabled(model.runStates[programID] == .stopping)
                } else {
                    Button { model.run(programID) } label: { Label("Yeniden Çalıştır", systemImage: "play.fill") }
                        .disabled(program == nil)
                        .help("Değişiklikleri denemek için programı yeniden çalıştır")
                }
                Button("Kapat") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 720, height: 500)
        // Program çalışırken günlüğü iki saniyede bir yeniler; program kapanınca son hâlini okur.
        .task(id: isRunning) {
            reload()
            while isRunning && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                reload()
            }
        }
        .onChange(of: errorsOnly) { _ in updateShownText() }
    }

    private func reload() {
        guard let program else { return }
        var content = AppModel.readLog(program.logURL)
        if content.isEmpty, let env = model.environment(for: program) {
            content = AppModel.readLog(env.setupLogURL)
        }
        guard content != text else { return }
        text = content
        diagnoses = LogAnalyzer.analyze(content, exitCode: nil)
        updateShownText()
    }

    private func updateShownText() {
        guard errorsOnly else {
            shownText = text
            return
        }
        shownText = text.split(separator: "\n", omittingEmptySubsequences: true)
            .filter(Self.isErrorLine)
            .joined(separator: "\n")
    }

    /// Wine hata satırları "0024:err:module:…" biçimindedir; "wine: …" satırları da genelde ölümcül hatadır.
    private static func isErrorLine(_ line: Substring) -> Bool {
        let lower = line.lowercased()
        return lower.contains(":err:") || lower.hasPrefix("wine:") || lower.contains("error")
            || lower.contains("exception") || lower.contains("fatal") || lower.contains("unhandled")
    }
}

private struct DiagnosisCard: View {
    @EnvironmentObject private var model: AppModel
    let diagnosis: Diagnosis
    let programID: UUID

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(diagnosis.title).font(.body.weight(.semibold))
                Text(diagnosis.explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let addOn = diagnosis.addOn, let program = model.program(programID),
                       model.environment(for: program)?.addOns.contains(addOn) != true {
                        Button("\(addOn.title) kur") {
                            model.installAddOn(addOn, environmentID: program.environmentID)
                        }
                        .disabled(model.addOnJobs[program.environmentID] != nil)
                    }
                    if let graphics = diagnosis.suggestedGraphics, let program = model.program(programID),
                       program.settings.graphics != graphics {
                        Button("Grafiği “\(graphics.title)” yap") {
                            model.updateProgram(programID) { $0.settings.graphics = graphics }
                        }
                    }
                    if let program = model.program(programID), let job = model.addOnJobs[program.environmentID] {
                        ProgressView().controlSize(.small)
                        Text(job.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private var icon: String {
        switch diagnosis.severity {
        case .fatal: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private var color: Color {
        switch diagnosis.severity {
        case .fatal: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}
