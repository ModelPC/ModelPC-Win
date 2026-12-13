import Foundation

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct ProcessOutput {
    let status: Int32
    let output: String
}

extension FileHandle {
    /// Dosyayı ekleme kipinde (O_APPEND) açar; aynı günlüğe yazan birden fazla süreç birbirinin üzerine yazmaz.
    static func appending(to url: URL) throws -> FileHandle {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw AppError("Günlük dosyası açılamadı: \(url.path)")
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}

/// Harici komutları (wine, tar, hdiutil, osascript…) bekleyerek çalıştırır.
enum ProcessRunner {
    /// - Parameters:
    ///   - logFile: Verilirse çıktı bu dosyanın sonuna eklenir; verilmezse çıktı toplanıp döndürülür.
    ///   - input: Komutun standart girdisine yazılacak metin (ör. lisans onayı için "Y").
    static func run(
        _ executable: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil,
        logFile: URL? = nil,
        input: String? = nil
    ) async throws -> ProcessOutput {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }

        let outputURL: URL
        let captureOutput: Bool
        if let logFile {
            outputURL = logFile
            captureOutput = false
        } else {
            outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("modelpc-\(UUID().uuidString).out")
            captureOutput = true
        }
        let handle = try FileHandle.appending(to: outputURL)
        process.standardOutput = handle
        process.standardError = handle

        let inputPipe: Pipe? = input == nil ? nil : Pipe()
        process.standardInput = inputPipe ?? FileHandle.nullDevice

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
                return
            }
            if let inputPipe, let input, let data = input.data(using: .utf8) {
                // Eski `write(_:)` süreç kapanmışsa Objective-C istisnası fırlatıp uygulamayı çökertir.
                try? inputPipe.fileHandleForWriting.write(contentsOf: data)
                try? inputPipe.fileHandleForWriting.close()
            }
        }
        try? handle.close()

        var text = ""
        if captureOutput {
            if let data = try? Data(contentsOf: outputURL) {
                text = String(decoding: data, as: UTF8.self)
            }
            try? FileManager.default.removeItem(at: outputURL)
        }
        return ProcessOutput(status: status, output: text)
    }

    /// Komut satırı argümanlarını, tırnak içindeki boşlukları koruyarak böler.
    /// Örn: `-w "C:\Oyun Klasörü" --fast` → ["-w", "C:\Oyun Klasörü", "--fast"]
    static func splitArguments(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?
        var hasToken = false
        for ch in text {
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
                hasToken = true
            } else if ch == " " || ch == "\t" || ch == "\n" {
                if hasToken || !current.isEmpty { result.append(current); current = ""; hasToken = false }
            } else {
                current.append(ch)
                hasToken = true
            }
        }
        if hasToken || !current.isEmpty { result.append(current) }
        return result
    }
}
