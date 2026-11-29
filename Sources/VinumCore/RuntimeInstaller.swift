import Foundation

/// A Wine runtime Vinum knows how to download and install.
public struct RuntimeCatalogEntry: Identifiable, Sendable {
    public enum Layout: Sendable {
        /// The archive is the whole runtime (e.g. Gcenx's `Wine Staging.app`).
        case selfContained
        /// A Sikarugir/Wineskin engine (`wswine.bundle/`). It ships without its support dylibs and
        /// loads them from `@loader_path/../../`, so they are copied in from the `requires` runtime.
        case wineskinEngine
        /// The archive is a set of Wine builtin DLLs (e.g. DXMT's `x86_64-unix/`, `x86_64-windows/`,
        /// `i386-windows/`). The `requires` runtime is cloned (APFS clone, no extra disk space)
        /// and the archive's files are laid over its `lib/wine/`.
        case builtinOverlay
        /// Not a Wine runtime: a graphics DLL pack (e.g. DXVK's `x64/` and `x32/`), installed under
        /// `Graphics/<id>` and copied into bottles by `GraphicsBackendInstaller`.
        case graphicsPack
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

    /// True for entries that are Wine runtimes, false for graphics packs such as DXVK.
    public var isWineRuntime: Bool { layout != .graphicsPack }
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
        RuntimeCatalogEntry(
            id: "crossover-24.0.7-dxmt",
            title: "CrossOver Wine 24.0.7 + DXMT 0.80",
            shortTitle: "CrossOver 24 + DXMT",
            summary: "CrossOver Wine with DXMT, which runs Direct3D 10 and 11 games (32- and 64-bit) straight on Metal. Used by the DXMT graphics option.",
            url: URL(string: "https://github.com/3Shain/dxmt/releases/download/v0.80/dxmt-v0.80-builtin.tar.gz")!,
            sha256: "8f260e36b5739e68f3bad613381441385c4dc7b85b78ba8de653d5a6a264529d",
            size: 18_681_669,
            layout: .builtinOverlay,
            requires: "crossover-24.0.7-oss"),
        RuntimeCatalogEntry(
            id: RuntimeCatalog.dxvkID,
            title: "DXVK 1.10.3 (macOS build)",
            shortTitle: "DXVK 1.10.3",
            summary: "Gcenx's DXVK-macOS repack: Direct3D 10 and 11 over Vulkan and MoltenVK. Used by the DXVK graphics option.",
            url: URL(string: "https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz")!,
            // The release publishes no digest for this asset. This is the SHA-256 of the archive,
            // whose DLLs were checked byte-identical to the hand-installed Graphics/dxvk-1.10.3.
            sha256: "acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477",
            size: 2_793_443,
            layout: .graphicsPack,
            requires: nil),
    ]

    /// The DXVK pack the DXVK backend uses when no folder is chosen in Settings.
    public static let dxvkID = "dxvk-1.10.3"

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

    /// Where graphics packs live: `Vinum/Graphics/`, next to `Runtimes/`.
    public var graphicsRoot: URL {
        runtimes.root.deletingLastPathComponent().appendingPathComponent("Graphics", isDirectory: true)
    }

    public func isInstalled(_ entry: RuntimeCatalogEntry) -> Bool {
        switch entry.layout {
        case .graphicsPack:
            let folder = graphicsRoot.appendingPathComponent(entry.id, isDirectory: true)
            return !((try? GraphicsBackendInstaller.dxvkDLLs(in: folder)) ?? []).isEmpty
        default:
            return runtimes.installedRuntimes().contains(entry.id)
        }
    }

    /// The installed catalog DXVK folder (x64/, x32/), or nil if it is not installed.
    public func installedDXVK() -> URL? {
        guard let entry = RuntimeCatalog.entry(id: RuntimeCatalog.dxvkID), isInstalled(entry) else { return nil }
        return graphicsRoot.appendingPathComponent(entry.id, isDirectory: true)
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
        let id = entry.id
        try await Download.fetchVerified(entry.url, sha256: entry.sha256, to: archive, name: entry.title) { stage in
            switch stage {
            case .downloading(_, let fraction): progress(.downloading(id, fraction: fraction))
            case .verifying: progress(.verifying(id))
            }
        }

        progress(.extracting(entry.id))
        // Unpack next to the archive, then move into Runtimes/ in one step, so a half-extracted
        // runtime never shows up in the runtime list.
        let staging = folder.appendingPathComponent("extract", isDirectory: true)
        try? fm.removeItem(at: staging)
        switch entry.layout {
        case .selfContained:
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try Self.runTar(archive: archive, into: staging)
        case .wineskinEngine:
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try Self.runTar(archive: archive, into: staging)
            try addSupportLibraries(to: staging, from: entry.requires)
        case .builtinOverlay:
            try overlayBuiltins(from: archive, onto: entry.requires, staging: staging, work: folder)
        case .graphicsPack:
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            try Self.runTar(archive: archive, into: staging)
        }

        let root = entry.isWineRuntime ? runtimes.root : graphicsRoot
        // A graphics pack has one top folder (e.g. dxvk-macOS-async-…/) holding x64/ and x32/.
        let source = entry.isWineRuntime ? staging : try Self.packFolder(in: staging)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let target = root.appendingPathComponent(entry.id, isDirectory: true)
        try? fm.removeItem(at: target)
        try fm.moveItem(at: source, to: target)
        try? fm.removeItem(at: staging)
        guard isInstalled(entry) else {
            let missing = entry.isWineRuntime ? "no Wine binary" : "no x64/ and x32/ DLLs"
            throw VinumError.installFailed("\(entry.title) unpacked, but \(missing) was found in \(target.path)")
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

    /// Clones the base runtime into `staging`, then copies the archive's builtin DLL folders
    /// (`x86_64-unix`, `x86_64-windows`, `i386-windows`) over the clone's `lib/wine/`.
    private func overlayBuiltins(from archive: URL, onto base: String?, staging: URL, work: URL) throws {
        let fm = FileManager.default
        guard let base, fm.fileExists(atPath: runtimes.root.appendingPathComponent(base).path) else {
            throw VinumError.installFailed("the overlay needs runtime '\(base ?? "?")' installed first")
        }
        // `cp -c` makes an APFS clone: the copy shares disk blocks with the base until changed.
        let clone = Process()
        clone.executableURL = URL(fileURLWithPath: "/bin/cp")
        clone.arguments = ["-cR", runtimes.root.appendingPathComponent(base).path, staging.path]
        try clone.run()
        clone.waitUntilExit()
        guard clone.terminationStatus == 0 else {
            throw VinumError.installFailed("could not copy runtime '\(base)'")
        }

        let unpacked = work.appendingPathComponent("overlay", isDirectory: true)
        try? fm.removeItem(at: unpacked)
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
        try Self.runTar(archive: archive, into: unpacked)
        // The archive has one top folder (e.g. v0.80/) holding the DLL folders.
        guard let enumerator = fm.enumerator(at: unpacked, includingPropertiesForKeys: nil),
              let source = (enumerator.allObjects as? [URL])?
                .first(where: { $0.lastPathComponent == "x86_64-windows" })?
                .deletingLastPathComponent() else {
            throw VinumError.installFailed("archive has no x86_64-windows folder")
        }

        // Find the clone's lib/wine through its Wine binary, whatever the runtime layout.
        let scratch = RuntimeManager(root: staging.deletingLastPathComponent())
        guard let wine = scratch.wineBinary(inRuntime: staging.lastPathComponent) else {
            throw VinumError.installFailed("copied runtime has no Wine binary")
        }
        let wineLib = wine.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib/wine", isDirectory: true)
        for sub in ["x86_64-unix", "x86_64-windows", "i386-windows"] {
            let from = source.appendingPathComponent(sub, isDirectory: true)
            guard fm.fileExists(atPath: from.path) else { continue }
            let to = wineLib.appendingPathComponent(sub, isDirectory: true)
            for name in try fm.contentsOfDirectory(atPath: from.path) {
                let target = to.appendingPathComponent(name)
                try? fm.removeItem(at: target)
                try fm.copyItem(at: from.appendingPathComponent(name), to: target)
            }
        }
        try? fm.removeItem(at: unpacked)
    }

    /// The folder inside an unpacked graphics pack that holds `x64/` and `x32/`.
    static func packFolder(in unpacked: URL) throws -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: unpacked.appendingPathComponent("x64").path) { return unpacked }
        guard let enumerator = fm.enumerator(at: unpacked, includingPropertiesForKeys: nil),
              let x64 = (enumerator.allObjects as? [URL])?.first(where: { $0.lastPathComponent == "x64" }) else {
            throw VinumError.installFailed("archive has no x64 folder")
        }
        return x64.deletingLastPathComponent()
    }

    private static func runTar(archive: URL, into folder: URL) throws {
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xf", archive.path, "-C", folder.path]
        let errors = Pipe()
        tar.standardError = errors
        try tar.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        tar.waitUntilExit()
        guard tar.terminationStatus == 0 else {
            throw VinumError.installFailed("could not unpack \(archive.lastPathComponent): \(message)")
        }
    }

    /// SHA-256 of a file. Kept for callers of the old API; see `Download.sha256(ofFile:)`.
    public static func sha256(ofFile url: URL) throws -> String {
        try Download.sha256(ofFile: url)
    }
}
