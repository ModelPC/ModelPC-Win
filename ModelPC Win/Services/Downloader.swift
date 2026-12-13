import Foundation
import CryptoKit

/// İndirilecek bir dosyanın kaynağı. `sha256` verilmişse dosya indirildikten sonra doğrulanır.
struct RemoteFile: Sendable {
    let url: URL
    let fileName: String
    let sha256: String?
    let size: Int64?

    init(_ url: String, fileName: String, sha256: String? = nil, size: Int64? = nil) {
        self.url = URL(string: url)!
        self.fileName = fileName
        self.sha256 = sha256
        self.size = size
    }

    var cachedURL: URL { AppPaths.downloads.appendingPathComponent(fileName) }
}

/// URLSession ile ilerleme bildirimli dosya indirme.
final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    typealias ProgressHandler = @Sendable (_ received: Int64, _ total: Int64) -> Void

    private let destination: URL
    private let onProgress: ProgressHandler
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var movedURL: URL?
    private var moveError: Error?
    private let lock = NSLock()

    private init(destination: URL, onProgress: @escaping ProgressHandler) {
        self.destination = destination
        self.onProgress = onProgress
    }

    /// Dosyayı indirir, (varsa) SHA-256 özetini doğrular ve yerel konumunu döndürür.
    /// Daha önce indirilmiş ve doğrulanmış bir kopya varsa yeniden indirmez.
    static func fetch(_ file: RemoteFile, onProgress: @escaping ProgressHandler) async throws -> URL {
        try FileManager.default.createDirectory(at: AppPaths.downloads, withIntermediateDirectories: true)
        let target = file.cachedURL

        if FileManager.default.fileExists(atPath: target.path) {
            if let expected = file.sha256 {
                if (try? sha256(of: target)) == expected.lowercased() { return target }
            } else if let attrs = try? FileManager.default.attributesOfItem(atPath: target.path),
                      let size = attrs[.size] as? Int64, size > 0,
                      let date = attrs[.modificationDate] as? Date,
                      Date().timeIntervalSince(date) < 7 * 24 * 3600 {
                // Özeti sabit olmayan (Microsoft'un "en son sürüm") dosyaları bir hafta önbellekte tut.
                return target
            }
            try? FileManager.default.removeItem(at: target)
        }

        let downloader = Downloader(destination: target, onProgress: onProgress)
        let url = try await downloader.start(file.url)

        if let expected = file.sha256 {
            let actual = try await Task.detached(priority: .utility) { try sha256(of: url) }.value
            guard actual == expected.lowercased() else {
                try? FileManager.default.removeItem(at: url)
                throw AppError("İndirilen dosya doğrulanamadı (bozuk veya değiştirilmiş olabilir). Lütfen tekrar deneyin.")
            }
        }
        return url
    }

    private func start(_ url: URL) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                lock.lock()
                self.continuation = continuation
                let configuration = URLSessionConfiguration.default
                configuration.timeoutIntervalForRequest = 60
                configuration.timeoutIntervalForResource = 60 * 60 * 2
                let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                let task = session.downloadTask(with: url)
                self.session = session
                self.task = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            lock.lock()
            let task = self.task
            lock.unlock()
            task?.cancel()
        }
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            moveError = AppError("Sunucu dosyayı vermedi (HTTP \(http.statusCode)).")
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            movedURL = destination
        } catch {
            moveError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()

        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                continuation?.resume(throwing: CancellationError())
            } else if nsError.domain == NSURLErrorDomain {
                continuation?.resume(throwing: AppError("İndirme başarısız oldu. İnternet bağlantınızı kontrol edip tekrar deneyin. (\(nsError.localizedDescription))"))
            } else {
                continuation?.resume(throwing: error)
            }
        } else if let moveError {
            continuation?.resume(throwing: moveError)
        } else if let movedURL {
            continuation?.resume(returning: movedURL)
        } else {
            continuation?.resume(throwing: AppError("İndirme tamamlanamadı."))
        }
    }

    // MARK: Doğrulama

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 4 * 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension Int64 {
    /// 12,3 MB biçiminde okunabilir boyut.
    var readableSize: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
