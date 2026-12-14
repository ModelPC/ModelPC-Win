import Foundation
import AppKit

/// Bir sürecin bitişini, bitiş anından bağımsız olarak güvenle bekler.
final class ExitWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?

    func finished(_ value: Int32) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: value)
        } else {
            status = value
            lock.unlock()
        }
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            lock.lock()
            if let status {
                lock.unlock()
                continuation.resume(returning: status)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }
}

/// Bir programın nasıl başlatılacağı.
struct LaunchPlan {
    func appending(_ extra: [String]) -> LaunchPlan {
        LaunchPlan(engine: engine, arguments: arguments + extra, dllOverrides: dllOverrides,
                   extraEnvironment: extraEnvironment, workingDirectory: workingDirectory)
    }

    let engine: WineEngine
    let arguments: [String]
    let dllOverrides: [String]
    let extraEnvironment: [String: String]
    let workingDirectory: URL
}

extension AppModel {
    // MARK: - Çalıştırma

    /// - Parameter extraArguments: Bu çalıştırmaya özel ek argümanlar (ör. Steam'e `steam://install/730`).
    /// - Parameter virtualDesktop: Verilirse programın görüntü ayarından bağımsız olarak Wine Sanal Masaüstü penceresinde başlatır.
    func run(_ programID: UUID, extraArguments: [String] = [], virtualDesktop: DesktopResolution? = nil) {
        guard let program = program(programID), runStates[programID] == nil else { return }
        guard program.executableExists else {
            alert = AlertItem(title: "“\(program.name)” bulunamadı",
                              message: "Program dosyası taşınmış veya silinmiş olabilir:\n\(program.executablePath)\n\nProgramı listeden kaldırıp yeniden ekleyin.")
            return
        }
        if let problem = SystemInfo.diskSpaceProblem(needed: 2 * SystemInfo.gigabyte, for: "Programın güvenle çalışması") {
            alert = AlertItem(title: "Diskte yer kalmadı", message: problem)
            return
        }
        runStates[programID] = .preparing
        Task { await self.performRun(programID, extraArguments: extraArguments, virtualDesktop: virtualDesktop) }
    }

    private func performRun(_ programID: UUID, extraArguments: [String] = [], virtualDesktop: DesktopResolution? = nil) async {
        guard let initial = program(programID) else { runStates[programID] = nil; return }
        let logURL = initial.logURL
        do {
            try await ensureEnvironment(initial.environmentID)
            guard let program = program(programID), let env = environments[program.environmentID] else {
                runStates[programID] = nil
                return
            }

            // Windows sürümü / Retina / görüntü modu değiştiyse kayıt defterine uygula.
            let settings = program.effectiveSettings
            if env.appliedSignature != settings.environmentSignature {
                try await EnvironmentService.apply(settings, to: env)
                environments[env.id]?.appliedSignature = settings.environmentSignature
                save()
            }

            var plan = try launchPlan(for: program, in: env, virtualDesktop: virtualDesktop)
            if !extraArguments.isEmpty { plan = plan.appending(extraArguments) }

            // Hazırlık sürerken "Durdur"a basıldıysa programı hiç başlatma.
            if stopRequested.remove(programID) != nil {
                runStates[programID] = nil
                return
            }

            try? FileManager.default.removeItem(at: logURL)
            let header = """
            ModelPC Win — \(program.name)
            Tarih: \(Date().formatted(date: .abbreviated, time: .standard))
            Dosya: \(program.executablePath)
            Windows sürümü: \(program.settings.windowsVersion.title), Görüntü: \(program.settings.displayMode.title), Retina: \(settings.retinaMode ? "açık" : "kapalı"), Grafik: \(program.settings.graphics.title)
            Komut: wine \(plan.arguments.joined(separator: " "))
            ----------------------------------------------------------------

            """
            FileManager.default.createFile(atPath: logURL.path, contents: Data(header.utf8))
            let logHandle = try FileHandle.appending(to: logURL)

            MoltenVKPatch.apply()
            Wow64Patch.apply()
            // Steam henüz kapalıyken oyunların başlatma seçeneklerini hazırla (ör. CS2 → -vulkan, Cyberpunk → --launcher-skip).
            // D3DMetal seçiliyse oyunlar DirectX 11/12'yi onun üzerinden kullanır (yalnızca -vulkan eklenmez).
            if SteamSupport.isSteam(program.executableURL) {
                SteamLaunchOptions.apply(steamExecutable: program.executableURL,
                                         includeRenderer: program.settings.graphics != .d3dMetal)
            }

            let process = Process()
            process.executableURL = plan.engine.wine
            process.arguments = plan.arguments
            process.environment = plan.engine.environment(for: env, dllOverrides: plan.dllOverrides, extra: plan.extraEnvironment)
            process.currentDirectoryURL = plan.workingDirectory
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
            processes[programID] = process
            if runStates[programID] == .preparing { runStates[programID] = .running }
            let startedAt = Date()
            let gameMonitor = SteamSupport.isSteam(program.executableURL) ? monitorSteamGames(program, env: env) : nil

            let status = await waiter.wait()
            // Program kendinden başka süreçler başlattıysa (başlatıcılar, kurulumlar) onları da bekle.
            // Aynı alanda Wine Sanal Masaüstü açıksa alan hiç boşalmaz; program o zaman kendi süreciyle birlikte biter.
            if activeWineDesktops[env.id] == nil { await plan.engine.waitUntilIdle(env) }
            gameMonitor?.cancel()
            try? logHandle.close()

            processes[programID] = nil
            runStates[programID] = nil
            let stoppedByUser = stopRequested.remove(programID) != nil
            let duration = Date().timeIntervalSince(startedAt)

            let logText = Self.readLog(logURL)
            let diagnoses = LogAnalyzer.analyze(logText, exitCode: stoppedByUser ? nil : status)
            let hasFatal = diagnoses.contains { $0.severity == .fatal }
            let failed = !stoppedByUser && (status != 0 || (hasFatal && duration < 30))

            updateProgram(programID) {
                $0.lastRunFailed = failed
                $0.lastRunAt = Date()
            }
            // Steam güncellemeyi kurduktan sonra kendini yeniden başlatırken Wine'da bir kez çöker;
            // ikinci açılış sorunsuzdur. Kullanıcıya hata göstermeden bir kez daha başlat.
            if failed, !updateRestarts.contains(programID), Self.endedWithSelfUpdate(logText) {
                updateRestarts.insert(programID)
                run(programID)
                return
            }
            updateRestarts.remove(programID)
            if failed {
                let reason = diagnoses.first?.explanation ?? "Program beklenmedik şekilde kapandı."
                alert = AlertItem(title: "“\(program.name)” düzgün çalışmadı", message: reason,
                                  programID: programID, offersLog: true)
            }
        } catch {
            processes[programID] = nil
            runStates[programID] = nil
            // Kullanıcı hazırlık sırasında durdurduysa bu bir hata değildir.
            guard stopRequested.remove(programID) == nil else { return }
            updateProgram(programID) { $0.lastRunFailed = true }
            showError("Program başlatılamadı", error, programID: programID,
                      offersLog: FileManager.default.fileExists(atPath: logURL.path))
        }
    }

    func launchPlan(for program: WinProgram, in env: WinEnvironment, virtualDesktop: DesktopResolution? = nil) throws -> LaunchPlan {
        var engine = WineEngine.standard
        var overrides: [String] = []
        var extra: [String: String] = [:]

        switch program.settings.graphics {
        case .standard:
            // DXVK bu alana kurulu olsa bile Wine'ın kendi DirectX'i kullanılsın.
            overrides = ["d3d10core,d3d11=b"]
        case .dxvk:
            guard env.addOns.contains(.dxvk) else {
                throw AppError("DXVK bu programın alanına henüz kurulmadı. Ayarlar > Ek bileşenler bölümünden DXVK'yı kurun ya da Grafik ayarını “Varsayılan” yapın.")
            }
            overrides = ["d3d10core,d3d11=n,b"]
            extra["DXVK_ASYNC"] = "1"
            extra["MVK_CONFIG_RESUME_LOST_DEVICE"] = "1"
        case .d3dMetal:
            guard SystemInfo.supportsD3DMetal else {
                throw AppError("D3DMetal yalnızca Apple Silicon Mac'lerde ve macOS 14 veya sonrasında çalışır. Grafik ayarını “Varsayılan” yapın.")
            }
            guard D3DMetalInstaller.isInstalled else {
                throw AppError("D3DMetal henüz eklenmedi. Ayarlar > Ek bileşenler bölümünden Game Porting Toolkit disk görüntüsünü seçin.")
            }
            engine = .d3dMetal
            overrides = ["dxgi,d3d9,d3d10core,d3d11,d3d12=b"]
            extra["ROSETTA_ADVERTISE_AVX"] = "1"
        case .dxmt:
            guard SystemInfo.supportsDXMT else {
                throw AppError("DXMT yalnızca Apple Silicon Mac'lerde ve macOS 15 veya sonrasında çalışır. Grafik ayarını “Varsayılan” yapın.")
            }
            guard dxmtJob == nil, DXMTInstaller.isInstalled else {
                throw AppError("DXMT henüz kurulmadı. Ayarlar > Ek bileşenler bölümünden DXMT'yi kurun ya da Grafik ayarını “Varsayılan” yapın.")
            }
            try DXMTInstaller.prepare(env)
            engine = .dxmt
            overrides = [DXMTInstaller.dllOverrides]
            extra = DXMTInstaller.environment
        }

        let executable = program.executableURL
        if SteamSupport.isSteam(executable) { overrides.append(SteamSupport.disabledLibraries) }
        // Programa yalnızca kendi klasörünü aç; Mac'in geri kalanı Windows tarafında görünmez.
        DriveMap.removeBroadDrives(in: env)
        // Harici diskler ve ağ paylaşımları: Steam'de hepsi, diğer programlarda ayarlardan açılanlar.
        try DiskAccess.sync(for: program, in: env)
        try DriveMap.grantAccess(to: executable, in: env)
        let windowsPath = AppPaths.windowsPath(for: executable, environment: env)
        var arguments: [String]
        if program.isMSI {
            arguments = ["msiexec", "/i", windowsPath]
        } else if let virtualDesktop {
            let d = virtualDesktop.dimensions
            arguments = ["explorer", "/desktop=ModelPCWin,\(d.width)x\(d.height)", windowsPath]
        } else if program.settings.displayMode == .fixedWindow {
            let width = min(max(program.settings.fixedWindowWidth, 640), 7680)
            let height = min(max(program.settings.fixedWindowHeight, 480), 4320)
            arguments = ["explorer", "/desktop=ModelPCWin,\(width)x\(height)", windowsPath]
        } else {
            arguments = [windowsPath]
        }
        var userArguments = ProcessRunner.splitArguments(program.settings.arguments)
        // Steam'in arayüzü Wine'da ancak bu hazırlıkla görünür (yoksa pencere siyah kalır).
        if SteamSupport.isSteam(executable), SteamSupport.prepare(steamExecutable: executable) {
            let lowered = Set(userArguments.map { $0.lowercased() })
            userArguments += SteamSupport.launchArguments.filter { !lowered.contains($0) }
        } else if !program.isMSI, ChromiumSupport.isChromiumApp(executable) {
            // Electron/Chromium programlarının penceresi Wine'da ancak bu seçeneklerle çizilir.
            let lowered = Set(userArguments.map { $0.lowercased() })
            userArguments += ChromiumSupport.launchArguments.filter { !lowered.contains($0) }
        }
        arguments += userArguments

        return LaunchPlan(engine: engine, arguments: arguments, dllOverrides: overrides,
                          extraEnvironment: extra, workingDirectory: executable.deletingLastPathComponent())
    }

    /// Programı (ve aynı Windows alanındaki diğer süreçleri) durdurur.
    func stop(_ programID: UUID) {
        Task { await stopAndWait(programID) }
    }

    /// Programı durdurur ve alanındaki bütün süreçler kapanana kadar bekler.
    func stopAndWait(_ programID: UUID) async {
        guard let program = program(programID), let env = environment(for: program) else { return }
        for other in programs where other.environmentID == program.environmentID && runStates[other.id] != nil {
            stopRequested.insert(other.id)
            runStates[other.id] = .stopping
        }
        for other in programs where other.environmentID == program.environmentID && SteamSupport.isSteam(other.executableURL) {
            await closeSteam(other, env: env)
        }
        // Alandaki her şey kapanacağı için açık sanal masaüstü de kapanır; bunu hata sayma.
        if activeWineDesktops[env.id] != nil {
            wineDesktopStopRequested.insert(env.id)
            activeWineDesktops[env.id] = .stopping
        }
        await WineEngine.standard.killAll(env)
        if D3DMetalInstaller.isInstalled { await WineEngine.d3dMetal.killAll(env) }
        for other in programs where other.environmentID == program.environmentID {
            processes[other.id]?.terminate()
        }
        wineDesktopProcesses[env.id]?.terminate()
    }

    /// Steam'den düzgünce kapanmasını ister ve en çok 20 saniye bekler. Steam zorla kapatılırsa o sırada yazdığı
    /// oyun kaydı (appmanifest) kaybolabilir; dosyaları diskte dursa bile oyun "kurulu değil" görünür.
    private func closeSteam(_ steam: WinProgram, env: WinEnvironment) async {
        guard let process = processes[steam.id], process.isRunning else { return }
        Task { await self.sendToRunningSteam("-shutdown", steam: steam, env: env) }
        let deadline = Date().addingTimeInterval(20)
        while process.isRunning, Date() < deadline {
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    func stopAll() async {
        var closed: Set<UUID> = []
        for program in programs where runStates[program.id] != nil && closed.insert(program.environmentID).inserted {
            await stopAndWait(program.id)
        }
        await stopAllWineDesktops()
    }

    /// Program kapanmadan hemen önce kendi güncellemesini kurup yeniden başlamaya çalıştı mı?
    static func endedWithSelfUpdate(_ log: String) -> Bool {
        let tail = log.suffix(20_000).lowercased()
        let markers = ["güncelleme tamamlandı, steam başlatılıyor", "update complete, launching steam"]
        return markers.contains { tail.contains($0) }
    }

    /// Günlüğün son ~400 KB'ını okur.
    static func readLog(_ url: URL, limit: Int = 400_000) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(limit) ? size - UInt64(limit) : 0
        try? handle.seek(toOffset: start)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
