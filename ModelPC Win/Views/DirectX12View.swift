import SwiftUI

/// DirectX 12 desteğini (Apple D3DMetal) üç adımda ekler: indir, seç, aç.
/// Apple bileşenin başka uygulamalarla dağıtılmasına izin vermediği için indirmeyi kullanıcı kendi hesabıyla yapar.
struct DirectX12View: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// D3DMetal'in açılacağı program (Steam); yoksa son adım yalnızca ayarın yerini söyler.
    let programID: UUID?

    private var program: WinProgram? { programID.flatMap(model.program) }
    private var isActive: Bool { program?.settings.graphics == .d3dMetal }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("DirectX 12 desteği ekle").font(.title3.weight(.semibold))
                Text("DirectX 12 oyunları Apple'ın D3DMetal bileşenini gerektirir. Apple bunu yalnızca kendi sitesinden, ücretsiz Apple hesabıyla indirmenize izin verir.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            Divider()

            if SystemInfo.supportsD3DMetal {
                VStack(alignment: .leading, spacing: 18) {
                    step(1, "Apple'dan indirin", done: model.d3dMetalInstalled,
                         "Açılan sayfada giriş yapıp “Evaluation environment for Windows games” adlı .dmg dosyasını indirin.") {
                        Button("İndirme Sayfasını Aç") { NSWorkspace.shared.open(D3DMetalInstaller.downloadPage) }
                    }
                    step(2, "İndirdiğiniz dosyayı seçin", done: model.d3dMetalInstalled,
                         model.d3dMetalJob ?? "ModelPC Win içindeki D3DMetal'i kendi klasörüne kopyalar. Eklediğinizde Apple'ın dosyadaki lisans koşullarını kabul etmiş olursunuz.") {
                        Button("Disk Görüntüsünü Seç…") { model.presentD3DMetalImport() }
                            .disabled(!model.setupComplete || model.d3dMetalInstalled || model.d3dMetalJob != nil)
                    }
                    step(3, program.map { "\($0.name) için açın" } ?? "Programınız için açın", done: isActive, activationText) {
                        if let program {
                            Button("D3DMetal'i Kullan") {
                                model.updateProgram(program.id) { $0.settings.graphics = .d3dMetal }
                            }
                            .disabled(!model.d3dMetalInstalled || isActive || model.isRunning(program.id))
                        }
                    }
                }
                .padding(16)
            } else {
                Label("D3DMetal yalnızca Apple Silicon Mac'lerde ve macOS 14 veya sonrasında çalışır; bu Mac'te kullanılamaz.",
                      systemImage: "xmark.circle")
                    .padding(16)
            }

            Divider()
            HStack(alignment: .top) {
                Text("Deneyseldir: D3DMetal bu uygulamadaki Wine sürümü için hazırlanmadı, oyun yine açılmayabilir. Sorun olursa Ayarlar ▸ Görüntü ve Grafik bölümünden eski ayara dönün.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Kapat") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 560)
        // Ana ekrana bağlı uyarılar bu sayfa açıkken görünmez; ekleme hataları burada gösterilir.
        .alert(item: $model.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("Tamam")))
        }
    }

    private var activationText: String {
        guard let program else { return "Programın Ayarlar ▸ Görüntü ve Grafik bölümünden “D3DMetal”i seçin." }
        if isActive { return "Açık. Oyunu \(program.name) üzerinden yeniden başlatın." }
        if model.isRunning(program.id) { return "Önce \(program.name) programını kapatın." }
        return "\(program.name) ve içinden açılan oyunlar D3DMetal ile çalışır."
    }

    private func step<Action: View>(_ number: Int, _ title: String, done: Bool, _ detail: String,
                                    @ViewBuilder action: () -> Action) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2)
                .foregroundStyle(done ? Color.green : Color.accentColor)
                .accessibilityLabel(done ? "Adım \(number), tamam" : "Adım \(number)")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            action()
        }
    }
}
