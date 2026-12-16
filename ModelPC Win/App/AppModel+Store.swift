import Foundation
import AppKit

/// Mağazadan indirilen bir programın durumu.
struct StoreJob: Equatable {
    var message: String
    /// nil: ilerleme bilinmiyor.
    var fraction: Double?
}

extension AppModel {
    func presentStore() {
        guard setupComplete else { return }
        sheet = .store
    }

    /// Mağaza programı bu listede zaten var mı (aynı adla eklenmiş bir program)?
    func isInLibrary(_ app: StoreApp) -> Bool {
        programs.contains { $0.name.localizedCaseInsensitiveContains(app.name) }
    }

    /// En yeni kurulum dosyasını bulur, indirir ve “Program Kur” akışını başlatır.
    func installFromStore(_ app: StoreApp) {
        guard storeJobs[app.id] == nil else { return }
        if let problem = SystemInfo.diskSpaceProblem(needed: 5 * SystemInfo.gigabyte, for: "Program kurmak") {
            alert = AlertItem(title: "Diskte yer kalmadı", message: problem)
            return
        }
        storeJobs[app.id] = StoreJob(message: "Sürüm bilgisi alınıyor…", fraction: nil)
        storeTasks[app.id] = Task {
            defer {
                storeJobs[app.id] = nil
                storeTasks[app.id] = nil
            }
            do {
                let download = try await StoreResolver.resolve(app)
                try Task.checkCancellation()
                let versionText = download.version.map { " \($0)" } ?? ""
                storeJobs[app.id] = StoreJob(message: "\(app.name)\(versionText) indiriliyor…", fraction: 0)
                // "install.exe" gibi genel adlar önbellekte karışmasın ve kurulum ekranında anlaşılsın.
                let fileName = download.fileName.lowercased().contains(app.id) ? download.fileName : "\(app.id)-\(download.fileName)"
                let file = RemoteFile(download.url.absoluteString, fileName: fileName, size: download.size)
                let id = app.id
                let local = try await Downloader.fetch(file) { received, total in
                    let expected = total > 0 ? total : (download.size ?? 0)
                    Task { @MainActor in
                        let model = AppModel.shared
                        guard model.storeJobs[id] != nil else { return }
                        let detail = expected > 0 ? "\(received.readableSize) / \(expected.readableSize)" : received.readableSize
                        model.storeJobs[id] = StoreJob(message: "\(app.name)\(versionText) indiriliyor… \(detail)",
                                                       fraction: expected > 0 ? Double(received) / Double(expected) : nil)
                    }
                }
                try Task.checkCancellation()
                if let executable = app.archiveExecutable {
                    try await installArchive(local, app: app, executable: executable)
                } else {
                    startInstall(local)
                }
            } catch is CancellationError {
                // Kullanıcı vazgeçti.
            } catch {
                showError("\(app.name) indirilemedi", error)
            }
        }
    }

    /// Kurulumsuz (zip) bir programı yeni bir Windows alanının C:\Program Files klasörüne açar ve listeye ekler.
    /// Bazı programların kurulum programı Wine'da çöker (ör. VS Code), zip sürümleri ise sorunsuz çalışır.
    private func installArchive(_ archive: URL, app: StoreApp, executable: String) async throws {
        let env = WinEnvironment()
        environments[env.id] = env
        save()
        do {
            storeJobs[app.id] = StoreJob(message: "Windows alanı hazırlanıyor…", fraction: nil)
            try await ensureEnvironment(env.id)
            try Task.checkCancellation()
            guard let ready = environments[env.id] else { throw CancellationError() }
            let folder = ready.driveC.appendingPathComponent("Program Files", isDirectory: true)
                .appendingPathComponent(app.name, isDirectory: true)
            storeJobs[app.id] = StoreJob(message: "\(app.name) açılıyor…", fraction: nil)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let result = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"),
                                                     arguments: ["-x", "-k", archive.path, folder.path])
            guard result.status == 0 else {
                throw AppError("Arşiv açılamadı. Diskte yeterli boş alan olduğundan emin olun.\n\n\(result.output)")
            }
            guard let exe = Self.findFile(named: executable, in: folder, maxDepth: 3) else {
                throw AppError("Arşivde \(executable) bulunamadı.")
            }
            let program = WinProgram(name: app.name, executablePath: exe.path, environmentID: env.id)
            programs.append(program)
            selection = program.id
            save()
            extractIcon(for: program)
            if case .store? = sheet { sheet = nil }
        } catch {
            // Yarım kalan alanı sil.
            if !programs.contains(where: { $0.environmentID == env.id }), let removed = environments.removeValue(forKey: env.id) {
                save()
                await EnvironmentService.delete(removed)
            }
            throw error
        }
    }

    nonisolated static func findFile(named name: String, in folder: URL, maxDepth: Int) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in enumerator {
            if enumerator.level > maxDepth { enumerator.skipDescendants(); continue }
            if url.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame { return url }
        }
        return nil
    }

    /// Mağazada kurulamayan programın düğmesi: indirme sayfasını açar ya da nedenini açıklar.
    func showStoreInfo(_ app: StoreApp) {
        switch app.source {
        case .webPage(let address, let hint):
            if let url = URL(string: address) { NSWorkspace.shared.open(url) }
            alert = AlertItem(title: "\(app.name) tarayıcıdan indirilecek", message: hint)
        case .unavailable(let reason):
            alert = AlertItem(title: "\(app.name) Wine'da çalışmıyor", message: reason)
        case .steamGame(let appID, let free):
            openInSteam(appID: appID, free: free, gameName: app.name)
        default:
            break
        }
    }

    /// ModelPC Win'deki Steam'de oyunun kurulum (ücretsiz) veya mağaza (ücretli) sayfasını açar.
    func openInSteam(appID: Int, free: Bool, gameName: String) {
        let url = free ? "steam://install/\(appID)" : "steam://store/\(appID)"
        guard let steam = programs.first(where: { SteamSupport.isSteam($0.executableURL) }) else {
            alert = AlertItem(title: "Önce Steam'i kurun",
                              message: "\(gameName) Steam üzerinden kurulur. Mağazanın Oyun bölümünden Steam'i kurup giriş yaptıktan sonra tekrar deneyin.")
            return
        }
        if case .store? = sheet { sheet = nil }
        selection = steam.id
        if isRunning(steam.id) {
            guard let env = environment(for: steam) else { return }
            Task { await self.sendToRunningSteam(url, steam: steam, env: env) }
        } else {
            run(steam.id, extraArguments: [url])
        }
    }

    /// Adresi açık olan Steam'e iletir (yeni bir steam.exe, adresi çalışan Steam'e aktarıp kapanır).
    func sendToRunningSteam(_ url: String, steam: WinProgram, env: WinEnvironment) async {
        let exe = steam.executableURL
        let engine: WineEngine = steam.settings.graphics == .d3dMetal && D3DMetalInstaller.isInstalled ? .d3dMetal : .standard
        _ = try? await engine.run([AppPaths.windowsPath(for: exe, environment: env), "-noverifyfiles", url], in: env,
                                  dllOverrides: [SteamSupport.disabledLibraries],
                                  currentDirectory: exe.deletingLastPathComponent())
    }

    /// Steam açıkken oyunları izler; açılır açılmaz çöken oyunu yeniden başlatır.
    func monitorSteamGames(_ steam: WinProgram, env: WinEnvironment) -> Task<Void, Never> {
        let log = SteamGameMonitor.logURL(steamExecutable: steam.executableURL)
        return Task { [weak self] in
            var monitor = SteamGameMonitor()
            var offset = SteamGameMonitor.size(of: log)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self, self.runStates[steam.id] == .running else { continue }
                let new = SteamGameMonitor.newLines(in: log, from: offset)
                offset = new.offset
                let directX12 = self.program(steam.id)?.settings.graphics == .d3dMetal
                for event in monitor.process(new.text, directX12Available: directX12) {
                    switch event {
                    case .retry(let appID, _):
                        // Steam'in oyunun kapandığını kaydetmesi için kısa bir süre tanı.
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled, self.runStates[steam.id] == .running else { return }
                        await self.sendToRunningSteam("steam://rungameid/\(appID)", steam: steam, env: env)
                    case .needsDirectX12(let appID):
                        let name = SteamGameMonitor.gameName(appID: appID, steamExecutable: steam.executableURL, environment: env) ?? "Oyun"
                        self.alert = .needsDirectX12(game: name, steamID: steam.id)
                    case .blockedByAntiCheat(let appID):
                        let name = SteamGameMonitor.gameName(appID: appID, steamExecutable: steam.executableURL, environment: env) ?? "Oyun"
                        self.alert = .blockedByAntiCheat(game: name, system: nil, steamID: steam.id)
                    case .gaveUp(let appID):
                        let name = SteamGameMonitor.gameName(appID: appID, steamExecutable: steam.executableURL, environment: env) ?? "Oyun"
                        let executable = steam.executableURL
                        let system = await Task.detached {
                            SteamGameMonitor.antiCheat(appID: appID, steamExecutable: executable, environment: env)
                        }.value
                        guard !Task.isCancelled else { return }
                        if let system {
                            self.alert = .blockedByAntiCheat(game: name, system: system, steamID: steam.id)
                            continue
                        }
                        self.alert = AlertItem(title: "“\(name)” açılamadı",
                                               message: "Oyun art arda \(SteamGameMonitor.maxRetries + 1) kez açılırken çöktü. Bu oyun Wine ile çalışmıyor olabilir. Biraz sonra yeniden deneyebilir ya da Steam'in ayarlarından Grafik seçeneğini değiştirebilirsiniz.",
                                               programID: steam.id, offersLog: true)
                    }
                }
            }
        }
    }

    func cancelStoreDownload(_ app: StoreApp) {
        storeTasks[app.id]?.cancel()
    }
}
