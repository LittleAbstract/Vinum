import CryptoKit
import Foundation

/// Downloads a file and checks its SHA-256, shared by the runtime, graphics and helper installers.
public enum Download {
    /// Fetches `url` into `destination`, reusing an existing file only if its digest matches.
    /// A mismatched download is deleted and throws `VinumError.installFailed`.
    public static func fetchVerified(
        _ url: URL,
        sha256 expected: String,
        to archive: URL,
        name: String,
        progress: @escaping @Sendable (Stage) -> Void
    ) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: archive.path), (try? sha256(ofFile: archive)) == expected {
            return
        }
        try? fm.removeItem(at: archive)
        try await Downloader.download(url, to: archive) { fraction in
            progress(.downloading(name, fraction: fraction))
        }
        progress(.verifying(name))
        let digest = try sha256(ofFile: archive)
        guard digest == expected else {
            try? fm.removeItem(at: archive)
            throw VinumError.installFailed(
                "\(name) download is corrupt (SHA-256 \(digest), expected \(expected)). Try again.")
        }
    }

    public enum Stage: Sendable, Equatable {
        case downloading(String, fraction: Double?)  // item name, 0...1 when the size is known
        case verifying(String)
    }

    /// SHA-256 of a file, read in chunks so a 200 MB archive is never held in memory at once.
    public static func sha256(ofFile url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One file download with progress, built on a URLSession download task.
private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: (Double?) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var moveError: Error?
    private var lastReported = -1.0

    private init(destination: URL, onProgress: @escaping (Double?) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    static func download(_ url: URL, to destination: URL, onProgress: @escaping (Double?) -> Void) async throws {
        let delegate = Downloader(destination: destination, onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            delegate.continuation = continuation
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { onProgress(nil); return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        // Report about every 1%, not on every packet.
        if fraction - lastReported >= 0.01 || fraction >= 1 {
            lastReported = fraction
            onProgress(fraction)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The temporary file is deleted when this method returns, so move it now.
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            moveError = VinumError.installFailed("download failed: HTTP \(http.statusCode)")
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            moveError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error ?? moveError {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
        continuation = nil
    }
}
