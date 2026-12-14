import Foundation
import AppKit
import UniformTypeIdentifiers

extension AppModel {
    func installAddOn(_ addOn: AddOn, environmentID: UUID) {
        guard addOnJobs[environmentID] == nil else { return }
        if let problem = SystemInfo.diskSpaceProblem(needed: 2 * SystemInfo.gigabyte, for: "Ek bileşen kurmak") {
            alert = AlertItem(title: "Diskte yer kalmadı", message: problem)
            return
        }
        addOnJobs[environmentID] = AddOnJob(title: addOn.title, message: "Hazırlanıyor…", fraction: nil)
        Task {
            do {
                try await ensureEnvironment(environmentID)
                guard let env = environments[environmentID] else { return }
                try await AddOnInstaller.install(addOn, in: env) { message, fraction in
                    Task { @MainActor in
                        guard AppModel.shared.addOnJobs[environmentID] != nil else { return }
                        AppModel.shared.addOnJobs[environmentID]?.message = message
                        AppModel.shared.addOnJobs[environmentID]?.fraction = fraction
                    }
                }
                environments[environmentID]?.addOns.insert(addOn)
                save()
                addOnJobs[environmentID] = nil
            } catch {
                addOnJobs[environmentID] = nil
                showError("\(addOn.title) kurulamadı", error)
            }
        }
    }

    /// Game Porting Toolkit disk görüntüsünü (veya açılmış diskini) seçtirip D3DMetal'i ekler.
    func presentD3DMetalImport() {
        let panel = NSOpenPanel()
        panel.title = "Game Porting Toolkit disk görüntüsünü seçin"
        panel.message = "Apple'dan indirdiğiniz “Evaluation environment for Windows games” .dmg dosyasını ya da bu disk açıldığında görünen klasörü seçin."
        panel.prompt = "Seç"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.diskImage, .folder, .volume]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        d3dMetalJob = "Başlıyor…"
        Task {
            do {
                try await D3DMetalInstaller.importToolkit(from: url) { message, _ in
                    Task { @MainActor in AppModel.shared.d3dMetalJob = message }
                }
                d3dMetalJob = nil
                d3dMetalInstalled = D3DMetalInstaller.isInstalled
            } catch {
                d3dMetalJob = nil
                d3dMetalInstalled = D3DMetalInstaller.isInstalled
                showError("D3DMetal eklenemedi", error)
            }
        }
    }

    func removeD3DMetal() {
        D3DMetalInstaller.remove()
        d3dMetalInstalled = false
        for program in programs where program.settings.graphics == .d3dMetal {
            updateProgram(program.id) { $0.settings.graphics = .standard }
        }
    }

    /// DXMT'yi indirip Wine'ın ayrı bir kopyasına kurar.
    func installDXMT() {
        guard dxmtJob == nil, !anyProgramRunning else { return }
        if let problem = SystemInfo.diskSpaceProblem(needed: 2 * SystemInfo.gigabyte, for: "DXMT kurmak") {
            alert = AlertItem(title: "Diskte yer kalmadı", message: problem)
            return
        }
        dxmtJob = AddOnJob(title: "DXMT", message: "Hazırlanıyor…", fraction: nil)
        Task {
            do {
                try await DXMTInstaller.install { message, fraction in
                    Task { @MainActor in
                        guard AppModel.shared.dxmtJob != nil else { return }
                        AppModel.shared.dxmtJob?.message = message
                        AppModel.shared.dxmtJob?.fraction = fraction
                    }
                }
            } catch {
                showError("DXMT kurulamadı", error)
            }
            dxmtJob = nil
            dxmtInstalled = DXMTInstaller.isInstalled
        }
    }

    func removeDXMT() {
        guard dxmtJob == nil, !anyProgramRunning else { return }
        DXMTInstaller.remove()
        dxmtInstalled = false
        for program in programs where program.settings.graphics == .dxmt {
            updateProgram(program.id) { $0.settings.graphics = .standard }
        }
    }
}
