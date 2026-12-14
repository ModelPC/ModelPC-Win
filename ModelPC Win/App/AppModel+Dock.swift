import Foundation
import AppKit

extension AppModel {
    // MARK: - Dock kısayolları

    func isDocked(_ programID: UUID) -> Bool { dockedPrograms.contains(programID) }

    /// Başlatıcısı Dock'a sabitlenmiş programları yeniden bulur.
    /// Kullanıcı Dock'tan bir simgeyi sürükleyip çıkarmış olabileceği için uygulama her öne geldiğinde çağrılır.
    func refreshDockState() {
        let pinned = DockPreferences.pinnedPaths()
        let docked = DockLauncher.allLaunchers().filter { pinned.contains($0.value.standardizedFileURL.path) }
        let ids = Set(docked.keys).intersection(programs.map(\.id))
        if ids != dockedPrograms { dockedPrograms = ids }
    }

    func toggleDock(_ programID: UUID) {
        if isDocked(programID) { removeFromDock(programID) } else { addToDock(programID) }
    }

    /// Program için başlatıcı oluşturur ve Dock'a sabitler.
    func addToDock(_ programID: UUID) {
        guard let program = program(programID) else { return }
        Task {
            // Simge henüz çıkarılmadıysa (program yeni eklendiyse) önce onu bekle.
            if icons[programID] == nil {
                let executable = program.executableURL
                let destination = program.iconURL
                let found = await Task.detached(priority: .userInitiated) {
                    IconExtractor.extractIcon(from: executable, to: destination)
                }.value
                if found, let image = NSImage(contentsOf: destination) { icons[programID] = image }
            }
            do {
                let app = try DockLauncher.create(for: program, icon: icons[programID])
                guard DockPreferences.add(app, label: program.name) else {
                    throw AppError("Dock ayarları yazılamadı. Kısayol \(DockLauncher.folder.path) klasöründe oluşturuldu; Dock'a oradan sürükleyebilirsiniz.")
                }
                DockPreferences.restartDock()
                dockedPrograms.insert(programID)
            } catch {
                showError("“\(program.name)” Dock'a eklenemedi", error)
            }
        }
    }

    /// Programı Dock'tan çıkarır ve başlatıcısını siler.
    func removeFromDock(_ programID: UUID) {
        dockedPrograms.remove(programID)
        guard let app = DockLauncher.launcher(for: programID) else { return }
        if DockPreferences.remove([app]) { DockPreferences.restartDock() }
        try? FileManager.default.removeItem(at: app)
    }

    /// Program yeniden adlandırıldığında başlatıcıyı yeni adla yeniden oluşturur; Dock'taki yeri korunur.
    func refreshLauncher(_ programID: UUID) {
        guard let program = program(programID), let old = DockLauncher.launcher(for: programID) else { return }
        let wasPinned = DockPreferences.contains(old)
        do {
            let new = try DockLauncher.create(for: program, icon: icons[programID])
            if wasPinned, DockPreferences.replace(old, with: new, label: program.name) {
                DockPreferences.restartDock()
            }
        } catch {
            showError("Dock kısayolu güncellenemedi", error)
        }
    }

    /// `modelpcwin://run/<kimlik>`: Dock'taki kısayola tıklandı.
    func runFromLauncher(_ programID: UUID) {
        guard setupComplete else {
            showMainWindow()
            return
        }
        guard let program = program(programID) else {
            alert = AlertItem(title: "Program artık listede değil",
                              message: "Bu kısayolun açtığı program ModelPC Win'den kaldırılmış. Kısayolu Dock'tan sürükleyip çıkarabilirsiniz.")
            return
        }
        selection = program.id
        if !isRunning(program.id) { run(program.id) }
    }

    func revealLauncherFolder() {
        try? FileManager.default.createDirectory(at: DockLauncher.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(DockLauncher.folder)
    }

    // MARK: - Uygulama içi program çubuğu

    func isPinnedToBar(_ programID: UUID) -> Bool { barPrograms.contains(programID) }

    /// Programı çubuğa sabitler; zaten sabitliyse verilen konuma taşır.
    /// `index`, bırakılan programın önüne yerleşeceği öğenin sırasıdır (nil: sona).
    func pinToBar(_ programID: UUID, at index: Int? = nil) {
        guard program(programID) != nil else { return }
        var list = barPrograms
        var target = index ?? list.count
        if let current = list.firstIndex(of: programID) {
            list.remove(at: current)
            if current < target { target -= 1 }
        }
        list.insert(programID, at: min(max(target, 0), list.count))
        guard list != barPrograms else { return }
        barPrograms = list
        save()
    }

    func unpinFromBar(_ programID: UUID) {
        guard isPinnedToBar(programID) else { return }
        barPrograms.removeAll { $0 == programID }
        save()
    }

    func toggleBarPin(_ programID: UUID) {
        if isPinnedToBar(programID) { unpinFromBar(programID) } else { pinToBar(programID) }
    }

    // MARK: - Ana pencere

    var isMainWindowVisible: Bool {
        NSApp.windows.contains { window in
            window.isVisible && (window.identifier?.rawValue.hasPrefix("main") == true || window.title == "ModelPC Win")
        }
    }

    /// Ana pencereyi öne getirir; kapatılmışsa yeniden açar (Dock simgesine tıklamakla aynı).
    func showMainWindow() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    // MARK: - Dock simgesi

    /// Dock simgesindeki rozet: çalışan program sayısı.
    func updateDockBadge(runningCount: Int? = nil) {
        let count = runningCount ?? runStates.count
        NSApplication.shared.dockTile.badgeLabel = AppPreferences.showDockBadge && count > 0 ? "\(count)" : nil
    }

    /// ModelPC Win'in Dock simgesine sağ tıklayınca açılan menü.
    func dockMenu() -> NSMenu? {
        guard setupComplete else { return nil }
        let menu = NSMenu()

        let recent = programs.sorted(by: LibrarySort.recent.areInIncreasingOrder).prefix(12)
        for program in recent {
            let running = isRunning(program.id)
            let item = MenuAction.item(program.name) { [weak self] in
                guard let self else { return }
                if running {
                    self.selection = program.id
                    self.showMainWindow()
                } else {
                    self.run(program.id)
                }
            }
            item.state = running ? .on : .off
            if let icon = icons[program.id]?.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            menu.addItem(item)
        }

        let active = programs.filter { isRunning($0.id) }
        if !active.isEmpty {
            menu.addItem(.separator())
            let stopMenu = NSMenu()
            for program in active {
                stopMenu.addItem(MenuAction.item(program.name) { [weak self] in self?.stop(program.id) })
            }
            if active.count > 1 {
                stopMenu.addItem(.separator())
                stopMenu.addItem(MenuAction.item("Tümünü Durdur") { [weak self] in
                    Task { await self?.stopAll() }
                })
            }
            let stopItem = NSMenuItem(title: "Durdur", action: nil, keyEquivalent: "")
            stopItem.submenu = stopMenu
            menu.addItem(stopItem)
        }

        if !programs.isEmpty { menu.addItem(.separator()) }
        menu.addItem(MenuAction.item("Program Ekle…") { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.presentAddPanel()
        })
        menu.addItem(MenuAction.item("Program Kur…") { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.presentInstallPanel()
        })
        menu.addItem(MenuAction.item("Mağaza…") { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.showMainWindow()
            self?.presentStore()
        })
        menu.addItem(MenuAction.item("Masaüstü Ekranını Aç") { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.requestOpenDesktopWindow()
        })
        return menu
    }
}

/// Kapanış (closure) çalıştıran menü öğesi. NSMenuItem hedefini zayıf tuttuğu için
/// eylem nesnesi `representedObject` içinde saklanır.
final class MenuAction: NSObject {
    private let handler: () -> Void

    private init(_ handler: @escaping () -> Void) { self.handler = handler }

    @objc private func perform(_ sender: Any?) { handler() }

    static func item(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(handler)
        let item = NSMenuItem(title: title, action: #selector(perform(_:)), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        return item
    }
}
