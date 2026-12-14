import Foundation
import AppKit

extension AppModel {
    // MARK: - Masaüstü penceresi ve Wine Sanal Masaüstü (explorer.exe)

    var isDesktopWindowVisible: Bool {
        NSApp.windows.contains { window in
            window.isVisible && (window.identifier?.rawValue.hasPrefix("desktop") == true || window.title == "ModelPC Win Masaüstü")
        }
    }

    var isAnyAppWindowVisible: Bool {
        isMainWindowVisible || isDesktopWindowVisible
    }

    var hasOpenModal: Bool {
        sheet != nil || alert != nil || installerChoice != nil || removalCandidate != nil
    }

    func isWindowVisible(_ target: AppWindowTarget) -> Bool {
        target == .main ? isMainWindowVisible : isDesktopWindowVisible
    }

    /// Açık sayfanın bulunduğu pencereyi öne getirir.
    func focusWindow(_ target: AppWindowTarget) {
        let prefix = target == .main ? "main" : "desktop"
        NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(prefix) == true }?.makeKeyAndOrderFront(nil)
    }

    func requestOpenDesktopWindow() {
        if let existing = NSApp.windows.first(where: {
            $0.identifier?.rawValue.hasPrefix("desktop") == true || $0.title == "ModelPC Win Masaüstü"
        }) {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        if !isMainWindowVisible {
            showMainWindow()
        }
        openDesktopRequest += 1
    }

    func showMainWindowFromDesktop() {
        if let existing = NSApp.windows.first(where: {
            $0.identifier?.rawValue.hasPrefix("main") == true || $0.title == "ModelPC Win"
        }) {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        showMainWindow()
    }

    func isWineDesktopRunning(_ environmentID: UUID) -> Bool {
        activeWineDesktops[environmentID] != nil
    }

    /// Belirtilen programı Wine Sanal Masaüstü (`explorer /desktop=...`) içinde çalıştırır.
    func runInVirtualDesktop(_ programID: UUID, resolution: DesktopResolution) {
        run(programID, virtualDesktop: resolution)
    }

    /// Gerçek Wine Sanal Masaüstü penceresini (`explorer.exe /desktop=...`) açar.
    /// `programID` verilirse o programın Windows alanında, verilmezse ortak Masaüstü alanında açılır.
    func openWineDesktop(forProgramID programID: UUID? = nil, resolution: DesktopResolution) {
        guard setupComplete else { return }

        let targetEnvID: UUID
        let targetProgram: WinProgram?
        if let programID, let program = program(programID) {
            targetEnvID = program.environmentID
            targetProgram = program
        } else {
            targetEnvID = resolveDesktopEnvironmentID()
            targetProgram = nil
        }

        guard activeWineDesktops[targetEnvID] == nil else {
            alert = AlertItem(title: "Wine Sanal Masaüstü zaten açık",
                              message: "“\(wineDesktopLabel(for: targetEnvID))” için sanal masaüstü penceresi şu anda çalışıyor.")
            return
        }

        if let problem = SystemInfo.diskSpaceProblem(needed: 2 * SystemInfo.gigabyte, for: "Wine Sanal Masaüstü açmak") {
            alert = AlertItem(title: "Diskte yer kalmadı", message: problem)
            return
        }

        activeWineDesktops[targetEnvID] = .preparing
        Task { await performOpenWineDesktop(envID: targetEnvID, program: targetProgram, resolution: resolution) }
    }

    private func resolveDesktopEnvironmentID() -> UUID {
        if let desktopEnvironmentID, environments[desktopEnvironmentID] != nil {
            return desktopEnvironmentID
        }
        let env = WinEnvironment()
        environments[env.id] = env
        desktopEnvironmentID = env.id
        save()
        return env.id
    }

    private func performOpenWineDesktop(envID: UUID, program: WinProgram?, resolution: DesktopResolution) async {
        let logURL = AppPaths.logs.appendingPathComponent("desktop-\(envID.uuidString).log")
        do {
            try await ensureEnvironment(envID)
            guard let env = environments[envID] else {
                activeWineDesktops[envID] = nil
                return
            }

            let settings = program?.effectiveSettings ?? AppPreferences.newProgramSettings
            if env.appliedSignature != settings.environmentSignature {
                try await EnvironmentService.apply(settings, to: env)
                environments[envID]?.appliedSignature = settings.environmentSignature
                save()
            }

            DriveMap.removeBroadDrives(in: env)
            if let program {
                try DiskAccess.sync(for: program, in: env)
                try DriveMap.grantAccess(to: program.executableURL, in: env)
            }

            if wineDesktopStopRequested.remove(envID) != nil {
                activeWineDesktops[envID] = nil
                return
            }

            let d = resolution.dimensions
            let arguments = ["explorer", "/desktop=ModelPCWin,\(d.width)x\(d.height)"]

            try? FileManager.default.removeItem(at: logURL)
            let header = """
            ModelPC Win — Wine Sanal Masaüstü (\(wineDesktopLabel(for: envID)))
            Tarih: \(Date().formatted(date: .abbreviated, time: .standard))
            Çözünürlük: \(d.width)x\(d.height)
            Komut: wine \(arguments.joined(separator: " "))
            ----------------------------------------------------------------

            """
            FileManager.default.createFile(atPath: logURL.path, contents: Data(header.utf8))
            let logHandle = try FileHandle.appending(to: logURL)

            MoltenVKPatch.apply()
            Wow64Patch.apply()

            let engine = WineEngine.standard
            let process = Process()
            process.executableURL = engine.wine
            process.arguments = arguments
            process.environment = engine.environment(for: env)
            process.currentDirectoryURL = env.driveC
            process.standardOutput = logHandle
            process.standardError = logHandle
            process.standardInput = FileHandle.nullDevice

            let waiter = ExitWaiter()
            process.terminationHandler = { waiter.finished($0.terminationStatus) }
            do {
                try process.run()
            } catch {
                try? logHandle.close()
                throw WineEngine.friendlyLaunchError(error)
            }

            wineDesktopProcesses[envID] = process
            if activeWineDesktops[envID] == .preparing {
                activeWineDesktops[envID] = .running
            }

            let status = await waiter.wait()
            let programRunningInSameEnv = programs.contains { $0.environmentID == envID && runStates[$0.id] != nil }
            if !programRunningInSameEnv {
                await engine.waitUntilIdle(env)
            }
            try? logHandle.close()

            wineDesktopProcesses[envID] = nil
            activeWineDesktops[envID] = nil
            let stoppedByUser = wineDesktopStopRequested.remove(envID) != nil

            if !stoppedByUser && status != 0 {
                let logText = Self.readLog(logURL)
                let diagnoses = LogAnalyzer.analyze(logText, exitCode: status)
                let reason = diagnoses.first?.explanation ?? "Wine Sanal Masaüstü beklenmedik şekilde kapandı (çıkış kodu: \(status))."
                alert = AlertItem(title: "Wine Sanal Masaüstü açılamadı", message: reason)
            }
        } catch {
            wineDesktopProcesses[envID] = nil
            activeWineDesktops[envID] = nil
            guard wineDesktopStopRequested.remove(envID) == nil else { return }
            showError("Wine Sanal Masaüstü açılamadı", error)
        }
    }

    func stopWineDesktop(_ environmentID: UUID) {
        Task { await stopAndWaitWineDesktop(environmentID) }
    }

    /// Masaüstünü kapatır ve kapanmasını en çok 20 saniye bekler. Kapandıysa (veya zaten kapalıysa) true döner.
    @discardableResult
    func stopAndWaitWineDesktop(_ environmentID: UUID) async -> Bool {
        guard activeWineDesktops[environmentID] != nil else { return true }
        wineDesktopStopRequested.insert(environmentID)
        activeWineDesktops[environmentID] = .stopping

        let programRunningInSameEnv = programs.contains { $0.environmentID == environmentID && runStates[$0.id] != nil }
        if !programRunningInSameEnv, let env = environments[environmentID] {
            await WineEngine.standard.killAll(env)
        }
        wineDesktopProcesses[environmentID]?.terminate()
        let deadline = Date().addingTimeInterval(20)
        while activeWineDesktops[environmentID] != nil, Date() < deadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return activeWineDesktops[environmentID] == nil
    }

    func stopAllWineDesktops() async {
        for envID in Array(activeWineDesktops.keys) {
            await stopAndWaitWineDesktop(envID)
        }
    }

    func wineDesktopLabel(for environmentID: UUID) -> String {
        if let program = programs.first(where: { $0.environmentID == environmentID }) {
            return program.name
        }
        return "Ortak Masaüstü"
    }

    /// Windows masaüstü klasörünü (`C:\users\<kullanıcı>\Desktop`) Finder'da açar.
    func revealWineDesktopFolder(forProgramID programID: UUID? = nil) {
        let envID: UUID
        if let programID, let program = program(programID) {
            envID = program.environmentID
        } else {
            envID = resolveDesktopEnvironmentID()
        }
        Task {
            do {
                try await ensureEnvironment(envID)
                guard let env = environments[envID] else { return }
                let usersDir = env.driveC.appendingPathComponent("users", isDirectory: true)
                let fm = FileManager.default
                let userName = NSUserName()
                let candidates = [
                    usersDir.appendingPathComponent(userName, isDirectory: true).appendingPathComponent("Desktop", isDirectory: true),
                    usersDir.appendingPathComponent("Public", isDirectory: true).appendingPathComponent("Desktop", isDirectory: true)
                ]
                let target = candidates.first(where: { fm.fileExists(atPath: $0.path) }) ?? candidates[0]
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                NSWorkspace.shared.open(target)
            } catch {
                showError("Masaüstü klasörü açılamadı", error)
            }
        }
    }
}
