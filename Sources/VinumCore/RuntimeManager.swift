import CryptoKit
import Foundation

public func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

/// Finds and installs Wine runtimes under `~/Library/Application Support/Vinum/Runtimes`.
/// Runtimes are not bundled. The user downloads one, or places one there by hand.
public struct RuntimeManager {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vinum/Runtimes", isDirectory: true)
    }

    /// Returns the `wine64` binary of the newest installed runtime, or throws if none exists.
    public func activeWineBinary() throws -> URL {
        let fm = FileManager.default
        let versions = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        for version in versions.sorted(by: >) {
            // Gcenx builds ship as "Wine Staging.app" with a `wine` binary; older layouts use wine64.
            let candidates = [
                "Wine Staging.app/Contents/Resources/wine/bin/wine",
                "Wine Staging.app/Contents/Resources/wine/bin/wine64",
                "bin/wine",
                "bin/wine64",
            ]
            for relative in candidates {
                let url = root.appendingPathComponent(version).appendingPathComponent(relative)
                if fm.isExecutableFile(atPath: url.path) { return url }
            }
        }
        throw VinumError.runtimeMissing("no wine64 under \(root.path). Install a Wine build there first.")
    }

    /// Checks that a SHA-256 digest matches the expected value (lowercase hex).
    public static func verify(file: URL, sha256 expected: String) throws -> Bool {
        let data = try Data(contentsOf: file)
        return sha256Hex(data) == expected.lowercased()
    }
}
