import CryptoKit
import Foundation

/// A Wine runtime Vinum knows how to download and install.
public struct RuntimeCatalogEntry: Identifiable, Sendable {
    public enum Layout: Sendable {
        /// The archive is the whole runtime (e.g. Gcenx's `Wine Staging.app`).
        case selfContained
        /// A Sikarugir/Wineskin engine (`wswine.bundle/`). It ships without its support dylibs and
        /// loads them from `@loader_path/../../`, so they are copied in from the `requires` runtime.
        case wineskinEngine
    }

    /// The runtime folder name under Runtimes/, which is also what bottles store.
    public let id: String
    public let title: String
    /// A compact name for tight spaces such as the sidebar.
    public let shortTitle: String
    public let summary: String
    public let url: URL
    /// Lowercase hex SHA-256 of the archive, from the GitHub release's digest.
    public let sha256: String
    public let size: Int64
    public let layout: Layout
    /// A runtime that must be installed first (installed automatically).
    public let requires: String?
}

public enum RuntimeCatalog {
    public static let entries: [RuntimeCatalogEntry] = [
        RuntimeCatalogEntry(
            id: "11.21-staging",
            title: "Wine Staging 11.21",
            shortTitle: "Staging 11.21",
            summary: "Gcenx's build of Wine Staging. The default runtime for most apps.",
            url: URL(string: "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.21/wine-staging-11.21-osx64.tar.xz")!,
            sha256: "d7bcd5abf4df27aae397a7898aef074fea4a2e0b51e0a55aa9659517bbf9d452",
            size: 228_148_688,
            layout: .selfContained,
            requires: nil),
        RuntimeCatalogEntry(
            id: "crossover-24.0.7-oss",
            title: "CrossOver Wine 24.0.7 (open source)",
            shortTitle: "CrossOver 24",
            summary: "Open-source build of CodeWeavers' CrossOver Wine (Wine 9.0), from the Sikarugir project. Runs some older 32-bit games that crash on Wine Staging.",
            url: URL(string: "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineCX24.0.7_7.tar.xz")!,
            sha256: "203f9e9fd6c2cc77e6525d798a434ced326145db34a356355e05659d3445fd1c",
            size: 172_348_356,
            layout: .wineskinEngine,
            requires: "11.21-staging"),
    ]

    public static func entry(id: String) -> RuntimeCatalogEntry? {
        entries.first { $0.id == id }
    }
}

/// Downloads, verifies and unpacks catalog runtimes into `RuntimeManager.root`.
public struct RuntimeInstaller {
    public enum Stage: Sendable, Equatable {
        case downloading(String, fraction: Double?)  // runtime id, 0...1 when the size is known
        case verifying(String)
        case extracting(String)
    }

    public let runtimes: RuntimeManager
    /// Where archives are kept, one folder per runtime, e.g. `Vinum/Downloads/<id>/`.
    public let downloads: URL

    public init(runtimes: RuntimeManager, downloads: URL = RuntimeInstaller.defaultDownloads) {
        self.runtimes = runtimes
        self.downloads = downloads
    }

    public static var defaultDownloads: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vinum/Downloads", isDirectory: true)
    }

    public func isInstalled(_ entry: RuntimeCatalogEntry) -> Bool {
        runtimes.installedRuntimes().contains(entry.id)
    }

    /// Installs a runtime and anything it requires. Does nothing if it is already installed.
    public func install(_ entry: RuntimeCatalogEntry, progress: @escaping @Sendable (Stage) -> Void) async throws {
        if isInstalled(entry) { return }
        if let requirement = entry.requires {
            guard let required = RuntimeCatalog.entry(id: requirement) else {
                throw VinumError.installFailed("\(entry.title) needs unknown runtime '\(requirement)'")
            }
            try await install(required, progress: progress)
        }

        let fm = FileManager.default
        let folder = downloads.appendingPathComponent(entry.id, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let archive = folder.appendingPathComponent(entry.url.lastPathComponent)

        // Reuse a previous download only if it is intact.
        if !(fm.fileExists(atPath: archive.path) && (try? Self.sha256(ofFile: archive)) == entry.sha256) {
            try? fm.removeItem(at: archive)
            try await Downloader.download(entry.url, to: archive) { fraction in
                progress(.downloading(entry.id, fraction: fraction))
            }
            progress(.verifying(entry.id))
            let digest = try Self.sha256(ofFile: archive)
            guard digest == entry.sha256 else {
                try? fm.removeItem(at: archive)
                throw VinumError.installFailed(
                    "\(entry.title) download is corrupt (SHA-256 \(digest), expected \(entry.sha256)). Try again.")
            }
        }

        progress(.extracting(entry.id))
        // Unpack next to the archive, then move into Runtimes/ in one step, so a half-extracted
        // runtime never shows up in the runtime list.
        let staging = folder.appendingPathComponent("extract", isDirectory: true)
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try Self.runTar(archive: archive, into: staging)

        if entry.layout == .wineskinEngine {
            try addSupportLibraries(to: staging, from: entry.requires)
        }

        try fm.createDirectory(at: runtimes.root, withIntermediateDirectories: true)
        let target = runtimes.root.appendingPathComponent(entry.id, isDirectory: true)
        try? fm.removeItem(at: target)
        try fm.moveItem(at: staging, to: target)
        guard isInstalled(entry) else {
            throw VinumError.installFailed("\(entry.title) unpacked, but no Wine binary was found in \(target.path)")
        }
    }

    /// Copies the x86_64 support dylibs (libinotify, freetype, MoltenVK, gnutls, …) from the
    /// required runtime into `wswine.bundle/lib/`, and links them at the runtime root, which is
    /// where the engine's `@loader_path/../../` rpath points from `bin/`.
    private func addSupportLibraries(to staging: URL, from requirement: String?) throws {
        let fm = FileManager.default
        guard let requirement,
              let donorWine = runtimes.wineBinary(inRuntime: requirement) else {
            throw VinumError.installFailed("the engine needs support libraries from runtime '\(requirement ?? "?")'")
        }
        let donorLib = donorWine.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib", isDirectory: true)
        let engineLib = staging.appendingPathComponent("wswine.bundle/lib", isDirectory: true)
        guard fm.fileExists(atPath: engineLib.path) else {
            throw VinumError.installFailed("archive has no wswine.bundle/lib folder")
        }
        for name in try fm.contentsOfDirectory(atPath: donorLib.path) where name.hasSuffix(".dylib") {
            let destination = engineLib.appendingPathComponent(name)
            if !fm.fileExists(atPath: destination.path) {
                // copyItem keeps symlinks (libfoo.dylib -> libfoo.1.dylib) as symlinks.
                try fm.copyItem(at: donorLib.appendingPathComponent(name), to: destination)
            }
            let link = staging.appendingPathComponent(name)
            if (try? fm.destinationOfSymbolicLink(atPath: link.path)) == nil {
                try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "wswine.bundle/lib/\(name)")
            }
        }
    }

    private static func runTar(archive: URL, into folder: URL) throws {
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xJf", archive.path, "-C", folder.path]
        let errors = Pipe()
        tar.standardError = errors
        try tar.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        tar.waitUntilExit()
        guard tar.terminationStatus == 0 else {
            throw VinumError.installFailed("could not unpack \(archive.lastPathComponent): \(message)")
        }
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
