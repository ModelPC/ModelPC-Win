import SwiftUI

/// Mağaza: ücretsiz Windows programlarını resmi sitelerinden indirip kurar.
struct StoreView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var category: StoreCategory?
    @State private var query = ""

    private var visibleApps: [StoreApp] {
        StoreCatalog.apps.filter { app in
            (category == nil || app.category == category)
                && (query.isEmpty || app.name.localizedStandardContains(query) || app.summary.localizedStandardContains(query))
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                if visibleApps.isEmpty {
                    Text("“\(query)” ile eşleşen program yok.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(visibleApps) { app in
                            StoreAppCard(app: app)
                        }
                    }
                    .padding(16)
                }
            }
            Divider()
            footer
        }
        .frame(width: 720, height: 560)
        // Ana ekrana bağlı uyarılar bu pencere açıkken görünmez; indirme hataları ve bilgi mesajları burada gösterilir.
        .alert(item: $model.alert) { item in
            if item.offersDirectX12 {
                return Alert(title: Text(item.title), message: Text(item.message),
                             primaryButton: .default(Text("DirectX 12 Desteği Ekle…")) { model.sheet = .directX12(item.programID) },
                             secondaryButton: .cancel(Text("Tamam")))
            }
            return Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("Tamam")))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "bag.fill")
                    .font(.title)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mağaza").font(.title3.weight(.semibold))
                    Text("Windows programları resmi sitelerinden en yeni sürümüyle kurulur; oyunlar ModelPC Win'deki Steam'den.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Picker("Kategori", selection: $category) {
                    Text("Tümü").tag(StoreCategory?.none)
                    ForEach(StoreCategory.allCases) { Text($0.title).tag(StoreCategory?.some($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                TextField("Ara", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
            }
        }
        .padding(16)
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Wine uyumu programdan programa değişir. “Denendi” işaretliler bu Mac'te çalıştırıldı, diğerleri denenmedi. Valorant, Fortnite, Apex gibi hile korumalı oyunlar Wine'da çalışmadığı için listede yok.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Kapat") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(16)
    }
}

private struct StoreAppCard: View {
    @EnvironmentObject private var model: AppModel
    let app: StoreApp

    private var job: StoreJob? { model.storeJobs[app.id] }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 11)
                .fill(LinearGradient(colors: [Color.accentColor.opacity(0.85), Color.accentColor.opacity(0.55)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 48, height: 48)
                .overlay {
                    Image(systemName: app.symbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name).font(.headline)
                HStack(spacing: 6) {
                    Text(app.publisher).foregroundStyle(.secondary)
                    if app.verified {
                        Label("Denendi", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .help("ModelPC Win ile bu Mac'te kurulup çalıştırıldı")
                    }
                }
                .font(.caption)
                .lineLimit(1)
                Text(app.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(app.summary)  // kesilen açıklamanın (ör. grafik notu) tamamı
                if let job {
                    VStack(alignment: .leading, spacing: 4) {
                        if let fraction = job.fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        Text(job.message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
            actionButton
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var actionButton: some View {
        if job != nil {
            Button("İptal") { model.cancelStoreDownload(app) }
        } else if case .webPage = app.source {
            Button("İndirme Sayfası") { model.showStoreInfo(app) }
                .help("Resmi indirme sayfasını tarayıcıda açar")
        } else if case .steamGame(_, let free) = app.source {
            Button(free ? "Steam'de Kur" : "Steam'de Aç") { model.showStoreInfo(app) }
                .buttonStyle(.borderedProminent)
                .help(free ? "ModelPC Win'deki Steam'de oyunun kurulum penceresini açar"
                           : "ModelPC Win'deki Steam'de oyunun mağaza sayfasını açar; satın aldıktan sonra kurabilirsiniz")
        } else if case .unavailable = app.source {
            Button("Neden?") { model.showStoreInfo(app) }
                .help("Neden kurulamadığını ve Mac'teki seçenekleri gösterir")
        } else if model.isInLibrary(app) {
            Button("Yeniden Kur") { model.installFromStore(app) }
                .help("\(app.name) zaten listede. Yeni bir Windows alanına yeniden kurar.")
        } else {
            Button("Kur") { model.installFromStore(app) }
                .buttonStyle(.borderedProminent)
                .help("\(app.name) indirilip kurulur")
        }
    }
}
