import SwiftUI

/// DXMT'nin durumu ve kurma/kaldırma düğmesi (Ayarlar ▸ Grafik ve programların "Ek Bileşenler" sekmesi).
struct DXMTRow: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "cube.transparent")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text("DXMT (deneysel)")
                Text("DirectX 10/11 oyunlarını doğrudan Metal'e çevirir. GitHub'dan indirilir (35 MB); kurduktan sonra programın Grafik ayarından “DXMT”yi seçin.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let job = model.dxmtJob {
                    if let fraction = job.fraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Text(job.message).font(.caption).foregroundStyle(.secondary)
                } else if SystemInfo.supportsDXMT, model.anyProgramRunning {
                    Text("Kurmak veya kaldırmak için önce açık programları kapatın.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !SystemInfo.supportsDXMT {
                Text("Bu Mac'te kullanılamaz")
                    .font(.callout).foregroundStyle(.secondary)
            } else if model.dxmtInstalled {
                VStack(alignment: .trailing, spacing: 4) {
                    Label("Kurulu", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.callout)
                    Button("Kaldır") { model.removeDXMT() }
                        .controlSize(.small)
                        .disabled(model.anyProgramRunning || model.dxmtJob != nil)
                }
            } else {
                Button("Kur") { model.installDXMT() }
                    .disabled(!model.setupComplete || model.anyProgramRunning || model.dxmtJob != nil)
            }
        }
        .padding(.vertical, 2)
    }
}
