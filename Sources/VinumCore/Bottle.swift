import Foundation

/// A Wine prefix plus its Vinum settings. Persisted as `vinum.json` inside the prefix folder.
public struct Bottle: Codable, Equatable, Identifiable {
    public enum Backend: String, Codable, CaseIterable {
        case wined3d      // Wine's built-in OpenGL-based D3D (desktop apps, fallback)
        case dxvk         // DXVK over MoltenVK (D3D9/10/11)
        case d3dMetal     // Apple Game Porting Toolkit D3DMetal (D3D11/12)
        case dxmt         // DXMT: D3D10/11 straight to Metal, 32- and 64-bit (needs a DXMT runtime)
    }

    public var id: UUID
    public var name: String
    public var windowsVersion: String      // e.g. "win10"
    public var backend: Backend
    public var env: [String: String]       // extra environment, e.g. WINEESYNC=1
    public var prefixPath: URL             // the WINEPREFIX folder
    /// Runtime folder name under Runtimes/ (e.g. "crossover-26.3"). nil means the default rule:
    /// D3DMetal uses GPTK, everything else the default runtime. Optional, so older vinum.json
    /// files without this key still decode.
    public var runtime: String?
    /// Helper ids installed into the prefix (fonts, Visual C++, Wine Mono…). Optional, so older
    /// vinum.json files without this key still decode.
    public var installedHelpers: [String]?

    public init(
        id: UUID = UUID(),
        name: String,
        windowsVersion: String = "win10",
        backend: Backend = .dxvk,
        env: [String: String] = ["WINEESYNC": "1", "WINEMSYNC": "1"],
        prefixPath: URL
    ) {
        self.id = id
        self.name = name
        self.windowsVersion = windowsVersion
        self.backend = backend
        self.env = env
        self.prefixPath = prefixPath
    }
}

/// Creates, loads and saves bottles under a root folder, for example
/// `~/Library/Application Support/Vinum/Bottles`.
public struct BottleStore {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vinum/Bottles", isDirectory: true)
    }

    public func bottleFolder(named name: String) -> URL {
        root.appendingPathComponent(name, isDirectory: true)
    }

    public func create(name: String, windowsVersion: String = "win10", backend: Bottle.Backend = .dxvk) throws -> Bottle {
        let folder = bottleFolder(named: name)
        let prefix = folder.appendingPathComponent("prefix", isDirectory: true)
        try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true)
        let bottle = Bottle(name: name, windowsVersion: windowsVersion, backend: backend, prefixPath: prefix)
        try save(bottle)
        return bottle
    }

    public func save(_ bottle: Bottle) throws {
        let folder = bottle.prefixPath.deletingLastPathComponent()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(bottle).write(to: folder.appendingPathComponent("vinum.json"), options: .atomic)
    }

    public func load(named name: String) throws -> Bottle {
        let url = bottleFolder(named: name).appendingPathComponent("vinum.json")
        return try JSONDecoder().decode(Bottle.self, from: Data(contentsOf: url))
    }

    /// Deletes a bottle's folder, including its prefix. Irreversible.
    public func delete(named name: String) throws {
        let folder = bottleFolder(named: name)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw VinumError.bottleNotFound(name)
        }
        try FileManager.default.removeItem(at: folder)
    }

    public func list() throws -> [Bottle] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        return names.compactMap { try? load(named: $0) }.sorted { $0.name < $1.name }
    }
}
