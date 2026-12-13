import SwiftUI
import AppKit

/// "Kur" akışı: kurulum alanı hazırlanır → kurulum çalışır → kurulan programlar bulunur → seçilenler eklenir.
struct InstallFlowView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var session: InstallSession

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "shippingbox.fill")
                    .font(.title)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Program kuruluyor").font(.title3.weight(.semibold))
                    Text(session.installerName).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
            }
            .padding(16)
            Divider()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footer.padding(16)
        }
        .frame(width: 620, height: 460)
        .interactiveDismissDisabled()
    }

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .preparing:
            ProgressPane(title: "Kurulum alanı hazırlanıyor…",
                         detail: "Bu programa özel yeni bir Windows alanı oluşturuluyor. İlk seferde bir dakika kadar sürebilir.")
        case .running:
            ProgressPane(title: "Kurulum programı çalışıyor",
                         detail: "Açılan kurulum penceresindeki adımları tamamlayın. Kurulum bittiğinde kurulan programlar otomatik olarak aranacak.\n\nKurulum penceresi kapandığı hâlde burada beklemeye devam ediyorsa (ör. kurulan program kendiliğinden açıldıysa) “Kurulum Bitti” düğmesine basın.",
                         since: session.startedAt)
        case .scanning:
            ProgressPane(title: "Kurulan programlar aranıyor…", detail: "")
        case .choosing:
            candidateList
        case .failed(let message):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(.orange)
                Text("Kurulum başlatılamadı").font(.headline)
                Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).textSelection(.enabled)
            }
            .padding(24)
        }
    }

    @ViewBuilder private var candidateList: some View {
        if session.candidates.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                Text("Yeni bir program bulunamadı").font(.headline)
                Text("Kurulum iptal edilmiş veya program beklenmedik bir konuma kurulmuş olabilir. “Elle Seç…” ile programın .exe dosyasını C: sürücüsünde bulabilirsiniz.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }
            .padding(24)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Listeye eklenecek programları seçin")
                        .font(.headline)
                    Spacer()
                    let allSelected = session.selected.count == session.candidates.count
                    Button(allSelected ? "Seçimi Kaldır" : "Tümünü Seç") {
                        session.selected = allSelected ? [] : Set(session.candidates.map(\.id))
                    }
                    .buttonStyle(.link)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                List {
                    ForEach(session.candidates) { candidate in
                        CandidateRow(candidate: candidate, isOn: Binding(
                            get: { session.selected.contains(candidate.id) },
                            set: { on in
                                if on { session.selected.insert(candidate.id) } else { session.selected.remove(candidate.id) }
                            }))
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    @ViewBuilder private var footer: some View {
        HStack {
            Button(role: .destructive) { model.cancelInstall(session) } label: {
                Text(session.phase == .choosing ? "Vazgeç ve Sil" : "Kurulumu İptal Et")
            }
            Spacer()
            switch session.phase {
            case .running:
                Button("Kurulum Bitti") { session.continueManually() }
                    .keyboardShortcut(.defaultAction)
            case .choosing:
                Button("Elle Seç…") { model.chooseInstalledProgramManually(session) }
                Button(session.selected.count > 1 ? "Seçilenleri Ekle (\(session.selected.count))" : "Seçileni Ekle") {
                    model.finishInstall(session)
                }
                    .keyboardShortcut(.defaultAction)
                    .disabled(session.selected.isEmpty)
            case .failed:
                Button("Kapat") { model.cancelInstall(session) }
                    .keyboardShortcut(.defaultAction)
            default:
                EmptyView()
            }
        }
    }
}

private struct ProgressPane: View {
    let title: String
    let detail: String
    var since: Date?

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text(title).font(.headline)
            if let since {
                // Uzun süren kurulumlarda işin donmadığını gösterir.
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text("Geçen süre: \(Self.elapsed(from: since, to: context.date))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if !detail.isEmpty {
                Text(detail)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
        }
        .padding(24)
    }

    private static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return seconds < 60 ? "\(seconds) sn" : "\(seconds / 60) dk \(seconds % 60) sn"
    }
}

private struct CandidateRow: View {
    let candidate: InstallScanner.Candidate
    @Binding var isOn: Bool
    @State private var icon: NSImage?

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 10) {
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable().interpolation(.high)
                    } else {
                        Image(systemName: "macwindow").resizable().foregroundStyle(.secondary)
                    }
                }
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(candidate.name)
                        if candidate.fromShortcut {
                            Text("Başlat menüsünde")
                                .font(.caption2)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                        } else if candidate.isLikelyHelper {
                            Text("Yardımcı araç olabilir")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(candidate.url.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 2)
        .task(id: candidate.id) {
            let url = candidate.url
            let data = await Task.detached(priority: .utility) { PEReader(url: url)?.iconData() }.value
            if let data { icon = NSImage(data: data) }
        }
    }
}
