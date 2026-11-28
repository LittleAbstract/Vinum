import CryptoKit
import Foundation

public func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

/// Finds Wine runtimes under `~/Library/Application Support/Vinum/Runtimes`.
/// Runtimes are not bundled. The user downloads one, or places one there by hand.
///
/// Each subfolder is one runtime, named by the folder:
/// - Folders named like a Wine version (starting with a digit, e.g. `11.21-staging`) are candidates
///   for the default runtime; the newest one wins.
/// - Other folders (e.g. `crossover-26.3`) are used only when a bottle selects them by name, so
///   installing one never changes what existing bottles run on.
public struct RuntimeManager {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vinum/Runtimes", isDirectory: true)
    }

    /// Game Porting Toolkit's own Wine (7.7). Only D3DMetal needs it, because D3DMetal.framework
    /// and its Wine-side libraries are built for this exact Wine version. Installed by the
    /// `gcenx/wine/game-porting-toolkit` cask.
    public static let gptkWineRoot = URL(
        fileURLWithPath: "/Applications/Game Porting Toolkit.app/Contents/Resources/wine", isDirectory: true)

    /// Places a Wine binary can sit inside a runtime folder, in the order they are tried.
    private static let binaryCandidates = [
        "Wine Staging.app/Contents/Resources/wine/bin/wine",
        "Wine Staging.app/Contents/Resources/wine/bin/wine64",
        // Sikarugir/Wineskin engine layout (e.g. open-source WineCX): support dylibs sit next to
        // wswine.bundle, because the engine's rpath is @loader_path/../../.
        "wswine.bundle/bin/wine",
        "bin/wine64",
        "bin/wine",
    ]

    /// The Wine binary inside one runtime folder, or nil if it has none.
    public func wineBinary(inRuntime name: String) -> URL? {
        binary(inRuntime: name)
    }

    private func binary(inRuntime name: String) -> URL? {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        return Self.binaryCandidates
            .map { folder.appendingPathComponent($0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Names of installed runtimes (folders that contain a Wine binary), sorted.
    public func installedRuntimes() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter { binary(inRuntime: $0) != nil }.sorted()
    }

    /// The Wine binary for a bottle. A runtime the bottle names wins; otherwise the backend decides
    /// (D3DMetal uses GPTK, everything else uses the default runtime).
    public func wineBinary(for bottle: Bottle) throws -> URL {
        if bottle.backend == .dxmt {
            // DXMT replaces Wine's builtin D3D DLLs, so it needs a runtime that has it built in.
            let name = bottle.runtime ?? Self.dxmtRuntimeID
            guard let url = binary(inRuntime: name) else {
                throw VinumError.runtimeMissing(
                    "DXMT needs the \"CrossOver Wine 24 + DXMT\" runtime. Install it from Wine runtimes, or run: vinum install-runtime \(Self.dxmtRuntimeID)")
            }
            guard hasDXMT(runtime: name) else {
                throw VinumError.runtimeMissing(
                    "runtime '\(name)' does not include DXMT. Set this bottle's runtime back to default, or pick another backend.")
            }
            return url
        }
        guard let name = bottle.runtime else { return try wineBinary(for: bottle.backend) }
        guard bottle.backend != .d3dMetal else {
            throw VinumError.runtimeMissing(
                "D3DMetal only works on the Game Porting Toolkit runtime. Set this bottle's runtime back to default, or pick another backend.")
        }
        guard let url = binary(inRuntime: name) else {
            throw VinumError.runtimeMissing("runtime '\(name)' has no Wine binary under \(root.path)")
        }
        return url
    }

    /// The runtime the DXMT backend uses when a bottle does not name one.
    public static let dxmtRuntimeID = "crossover-24.0.7-dxmt"

    /// True when the runtime has DXMT built in (its `winemetal.so` Unix library is present).
    public func hasDXMT(runtime name: String) -> Bool {
        guard let wine = binary(inRuntime: name) else { return false }
        let unixLib = wine.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib/wine/x86_64-unix/winemetal.so")
        return FileManager.default.fileExists(atPath: unixLib.path)
    }

    /// The Wine binary to run for a backend. D3DMetal uses the GPTK runtime; DXVK and WineD3D use
    /// the default runtime under `root`.
    public func wineBinary(for backend: Bottle.Backend) throws -> URL {
        guard backend == .d3dMetal else { return try activeWineBinary() }
        let gptk = Self.gptkWineRoot.appendingPathComponent("bin/wine64")
        guard FileManager.default.isExecutableFile(atPath: gptk.path) else {
            throw VinumError.runtimeMissing(
                "D3DMetal needs the Game Porting Toolkit runtime. Install it with: brew install --cask gcenx/wine/game-porting-toolkit")
        }
        return gptk
    }

    /// The default runtime's Wine binary: the newest version-named folder (see the type docs).
    public func activeWineBinary() throws -> URL {
        let versioned = installedRuntimes().filter { $0.first?.isNumber == true }
        for name in versioned.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
            if let url = binary(inRuntime: name) { return url }
        }
        throw VinumError.runtimeMissing("no version-named Wine runtime under \(root.path). Install a Wine build there first.")
    }

    /// Checks that a SHA-256 digest matches the expected value (lowercase hex).
    public static func verify(file: URL, sha256 expected: String) throws -> Bool {
        let data = try Data(contentsOf: file)
        return sha256Hex(data) == expected.lowercased()
    }
}
