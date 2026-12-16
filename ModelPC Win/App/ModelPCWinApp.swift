import SwiftUI
import AppKit

@main
struct ModelPCWinApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("ModelPC Win", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 760, minHeight: 560)
        }
        .defaultSize(width: 900, height: 620)

        Window("ModelPC Win Masaüstü", id: "desktop") {
            DesktopWindowView()
                .environmentObject(model)
                .frame(minWidth: 840, minHeight: 560)
        }
        .defaultSize(width: 1080, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Program Ekle…") { model.presentAddPanel() }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(!model.setupComplete)
                Button("Program Kur…") { model.presentInstallPanel() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!model.setupComplete)
                Button("Mağaza…") { model.presentStore() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(!model.setupComplete)
                Divider()
                Button("Masaüstü Ekranını Aç") { openWindow(id: "desktop") }
                    .keyboardShortcut("d", modifiers: [.command, .option])
                    .disabled(!model.setupComplete)
            }
            CommandMenu("Program") {
                Button("Çalıştır") { if let id = model.selection { model.run(id) } }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.selectedProgram == nil || model.selection.map(model.isRunning) == true)
                Button("Wine Sanal Masaüstünde Çalıştır") {
                    if let id = model.selection {
                        let raw = UserDefaults.standard.string(forKey: AppPreferences.Key.desktopResolution) ?? ""
                        model.runInVirtualDesktop(id, resolution: DesktopResolution(rawValue: raw) ?? .wxga800)
                    }
                }
                .disabled(model.selectedProgram == nil || model.selection.map(model.isRunning) == true)
                Button("Durdur") { if let id = model.selection { model.stop(id) } }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(model.selection.map(model.isRunning) != true)
                Divider()
                Button("Ayarlar…") { if let id = model.selection { model.sheet = .settings(id) } }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(model.selectedProgram == nil)
                Button("Günlüğü Göster") { if let id = model.selection { model.sheet = .log(id) } }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .disabled(model.selectedProgram == nil)
                Button("C: Sürücüsünü Finder'da Aç") { if let id = model.selection { model.revealDriveC(id) } }
                    .disabled(model.selectedProgram == nil)
                Button(model.selection.map(model.isPinnedToBar) == true ? "Çubuktan Kaldır" : "Çubuğa Sabitle") {
                    if let id = model.selection { model.toggleBarPin(id) }
                }
                .disabled(model.selectedProgram == nil)
                Button(model.selection.map(model.isDocked) == true ? "Dock'tan Kaldır" : "Dock'a Ekle") {
                    if let id = model.selection { model.toggleDock(id) }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model.selectedProgram == nil)
                Divider()
                Button("Listeden Kaldır…") { model.removalCandidate = model.selectedProgram }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(model.selectedProgram == nil)
            }
            CommandGroup(replacing: .help) {
                Button("Program Uyumluluk Veritabanı (Wine AppDB)") {
                    NSWorkspace.shared.open(URL(string: "https://appdb.winehq.org")!)
                }
                Button("DirectX 12 Desteği Ekle…") {
                    model.sheet = .directX12(model.programs.first { SteamSupport.isSteam($0.executableURL) }?.id)
                }
            }
        }

        Settings {
            AppSettingsView()
                .environmentObject(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Finder'da bir .exe'ye sağ tıklayıp "Birlikte Aç > ModelPC Win" seçildiğinde
    /// ya da Dock'taki bir program kısayoluna (modelpcwin://run/…) tıklandığında çağrılır.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            let model = AppModel.shared
            for id in urls.compactMap(DockLauncher.programID(from:)) {
                model.runFromLauncher(id)
            }
            let files = urls.filter(\.isFileURL)
            if !files.isEmpty {
                model.handleIncoming(urls: files)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    /// Dock simgesine sağ tıklayınca: son kullanılan programlar, Durdur, Program Ekle/Kur.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        AppModel.shared.dockMenu()
    }

    /// Kullanıcı Dock'tan bir program simgesini çıkarmış olabilir.
    func applicationDidBecomeActive(_ notification: Notification) {
        AppModel.shared.refreshDockState()
    }

    /// Pencere kapatılsa da çalışan Windows programları için uygulama açık kalır.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = AppModel.shared
        let running = model.programs.filter { model.isRunning($0.id) }
        let runningDesktops = model.activeWineDesktops.keys.map { "Wine Masaüstü (\(model.wineDesktopLabel(for: $0)))" }
        let allNames = running.map(\.name) + runningDesktops
        guard !allNames.isEmpty else { return .terminateNow }
        guard AppPreferences.confirmStopOnQuit else {
            Task { @MainActor in
                await model.stopAll()
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }

        let alert = NSAlert()
        alert.messageText = "Çalışan Windows programları var"
        alert.informativeText = "Çıkarsanız şu oturumlar kapatılacak: \(allNames.joined(separator: ", ")). Kaydedilmemiş verileriniz kaybolabilir."
        alert.addButton(withTitle: "Programları Kapat ve Çık")
        alert.addButton(withTitle: "Vazgeç")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }

        Task { @MainActor in
            await model.stopAll()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
