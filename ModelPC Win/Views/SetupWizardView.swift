import SwiftUI

/// İlk açılış sihirbazı: Rosetta 2 ve Windows uyumluluk motoru (Wine) denetimi ve kurulumu.
@MainActor
final class SetupController: ObservableObject {
    enum StepState: Equatable {
        case notNeeded
        case missing
        case working(String, Double?)
        case done
        case failed(String)
    }

    @Published var rosetta: StepState = .missing
    @Published var wine: StepState = .missing
    @Published var isBusy = false

    init() { refresh() }

    func refresh() {
        rosetta = Rosetta.isRequired ? (Rosetta.isInstalled() ? .done : .missing) : .notNeeded
        wine = WineInstaller.isInstalled ? .done : .missing
    }

    var allDone: Bool {
        (rosetta == .done || rosetta == .notNeeded) && wine == .done
    }

    var hasFailure: Bool { isFailed(rosetta) || isFailed(wine) }

    func installAll() {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            if rosetta == .missing || isFailed(rosetta) {
                await installRosetta()
                guard rosetta == .done else { return }
            }
            if wine == .missing || isFailed(wine) {
                await installWine()
            }
        }
    }

    private func isFailed(_ state: StepState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    private func installRosetta() async {
        rosetta = .working("macOS yönetici parolanızı isteyecek…", nil)
        do {
            try await Rosetta.install()
            rosetta = .done
        } catch {
            rosetta = .failed(error.localizedDescription)
        }
    }

    private func installWine() async {
        wine = .working("İndirme başlıyor…", 0)
        do {
            try await WineInstaller.install { phase in
                Task { @MainActor in self.apply(phase) }
            }
            wine = .done
        } catch is CancellationError {
            wine = .missing
        } catch {
            wine = .failed(error.localizedDescription)
        }
    }

    private func apply(_ phase: WineInstaller.Phase) {
        guard case .working(_, let oldFraction) = wine else { return }
        switch phase {
        case .downloading(let received, let total):
            let fraction = total > 0 ? Double(received) / Double(total) : nil
            if let fraction, let oldFraction, abs(fraction - oldFraction) < 0.004, fraction < 1 { return }
            let text = total > 0 ? "İndiriliyor… \(received.readableSize) / \(total.readableSize)" : "İndiriliyor… \(received.readableSize)"
            wine = .working(text, fraction)
        case .extracting:
            wine = .working("Dosyalar açılıyor…", nil)
        case .checking:
            wine = .working("Denetleniyor…", nil)
        }
    }
}

struct SetupWizardView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var setup = SetupController()

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            VStack(spacing: 10) {
                Image(systemName: "pc")
                    .font(.system(size: 52, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                Text("ModelPC Win'e hoş geldiniz")
                    .font(.largeTitle.weight(.semibold))
                Text("Windows programlarını Mac'inizde çalıştırmak için birkaç bileşenin bir kez kurulması gerekiyor. Bu işlem internet hızınıza göre birkaç dakika sürer.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }
            .padding(.bottom, 28)

            VStack(spacing: 0) {
                if setup.rosetta != .notNeeded {
                    SetupStepRow(
                        title: "Rosetta 2",
                        detail: "M serisi işlemcili Mac'lerde Intel uygulamalarını çalıştıran Apple bileşeni. Kurulum sırasında macOS parolanızı ister.",
                        state: setup.rosetta)
                    Divider().padding(.leading, 56)
                }
                SetupStepRow(
                    title: "Windows uyumluluk motoru",
                    detail: "Wine \(WineDistribution.displayVersion) — yaklaşık \((WineDistribution.archive.size ?? 0).readableSize) indirilir ve yalnızca bu uygulama için kurulur. Ek bir araç (Homebrew vb.) gerekmez.",
                    state: setup.wine)
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
            .frame(maxWidth: 560)

            Spacer(minLength: 24)

            HStack {
                if setup.isBusy {
                    Label("Kurulum sürerken uygulamayı kapatmayın.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if setup.hasFailure {
                    Label("İnternet bağlantınızı denetleyip yeniden deneyin.", systemImage: "wifi.exclamationmark")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if !SystemInfo.isAppleSilicon {
                    Label("Intel Mac algılandı — Rosetta 2 gerekmez.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if setup.allDone {
                    Button("Başla") { model.finishSetup() }
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.large)
                } else {
                    Button(setup.isBusy ? "Kuruluyor…" : setup.hasFailure ? "Yeniden Dene" : "Kur") { setup.installAll() }
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.large)
                        .disabled(setup.isBusy)
                }
            }
            .frame(maxWidth: 560)
            .padding(.bottom, 28)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { setup.refresh() }
    }
}

private struct SetupStepRow: View {
    let title: String
    let detail: String
    let state: SetupController.StepState

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            statusIcon
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text(statusText)
                        .font(.callout)
                        .foregroundStyle(statusColor)
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if case .working(let message, let fraction) = state {
                    VStack(alignment: .leading, spacing: 4) {
                        if let fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                if case .failed(let message) = state {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
    }

    @ViewBuilder private var statusIcon: some View {
        switch state {
        case .done, .notNeeded:
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
        case .working:
            ProgressView().controlSize(.small)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.orange)
        case .missing:
            Image(systemName: "arrow.down.circle").font(.title2).foregroundStyle(.secondary)
        }
    }

    private var statusText: String {
        switch state {
        case .done: return "Kurulu"
        case .notNeeded: return "Gerekmiyor"
        case .working: return "Kuruluyor"
        case .failed: return "Kurulamadı"
        case .missing: return "Kurulacak"
        }
    }

    private var statusColor: Color {
        switch state {
        case .done, .notNeeded: return .green
        case .failed: return .orange
        default: return .secondary
        }
    }
}
