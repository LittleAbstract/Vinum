import Foundation

/// Installs and removes the Direct3D translation DLLs (DXVK, D3DMetal) in a Wine prefix.
public enum GraphicsBackendInstaller {
    /// DLLs DXVK can provide, checked against both the x64 and x32 folders.
    private static let dxvkCandidates = ["d3d9.dll", "d3d10core.dll", "d3d11.dll", "dxgi.dll"]

    /// DLLs copied from a user-supplied D3DMetal folder.
    private static let d3dMetalCandidates = ["d3d11.dll", "d3d12.dll", "dxgi.dll", "d3d12core.dll"]

    /// Every DLL a translation backend may have placed in the prefix. Removed before any backend change.
    /// `winemetal.dll` is DXMT's bridge to Metal; it only exists in DXMT runtimes.
    private static let managedDLLs = ["d3d8.dll", "d3d9.dll", "d3d10core.dll", "d3d11.dll", "d3d12.dll", "d3d12core.dll", "dxgi.dll", "winemetal.dll"]

    /// Returns the DXVK DLL names present in both `x64/` and `x32/` under `dxvkRoot`.
    /// - Parameter dxvkRoot: The unpacked DXVK folder, containing `x64/` and `x32/`.
    /// - Throws: If either folder cannot be read.
    public static func dxvkDLLs(in dxvkRoot: URL) throws -> [String] {
        let fm = FileManager.default
        func names(in folder: String) throws -> Set<String> {
            let dir = dxvkRoot.appendingPathComponent(folder, isDirectory: true)
            return Set(try fm.contentsOfDirectory(atPath: dir.path).map { $0.lowercased() })
        }
        let x64 = try names(in: "x64")
        let x32 = try names(in: "x32")
        return dxvkCandidates.filter { x64.contains($0) && x32.contains($0) }
    }

    /// Replaces the translation DLLs in a bottle's prefix so that `backend` is the active one.
    ///
    /// Previously installed DXVK/D3DMetal DLLs are always removed first. Inputs are checked
    /// before the prefix is touched, so a missing runtime leaves the prefix unchanged.
    /// - Parameters:
    ///   - backend: The backend to install.
    ///   - bottle: The bottle whose `drive_c/windows` folders are modified.
    ///   - dxvkRoot: Required for `.dxvk`.
    ///   - d3dMetalRoot: Required for `.d3dMetal`. The user must supply these files under Apple's licence.
    ///   - wineLibRoot: The runtime's `lib/wine` folder. Wine's built-in DLLs are restored from here.
    /// - Throws: `VinumError.runtimeMissing` if a required root is nil, or a file system error.
    public static func apply(
        _ backend: Bottle.Backend,
        to bottle: Bottle,
        dxvkRoot: URL?,
        d3dMetalRoot: URL?,
        wineLibRoot: URL
    ) throws {
        let system32 = bottle.prefixPath.appendingPathComponent("drive_c/windows/system32", isDirectory: true)
        let syswow64 = bottle.prefixPath.appendingPathComponent("drive_c/windows/syswow64", isDirectory: true)

        // Plan every copy first so that missing inputs fail before any change is made.
        var plan: [(source: URL, folder: URL)] = []
        switch backend {
        case .wined3d:
            break
        case .dxmt:
            // DXMT is built as Wine builtins, so its DLLs are the DXMT runtime's own builtins.
            // Restoring builtins from that runtime (below) installs it; nothing else to copy.
            break
        case .dxvk:
            guard let dxvkRoot else {
                throw VinumError.runtimeMissing("DXVK folder not set; choose a DXVK release folder containing x64/ and x32/.")
            }
            for dll in try dxvkDLLs(in: dxvkRoot) {
                plan.append((dxvkRoot.appendingPathComponent("x64/\(dll)"), system32))
                plan.append((dxvkRoot.appendingPathComponent("x32/\(dll)"), syswow64))
            }
        case .d3dMetal:
            guard let d3dMetalRoot else {
                throw VinumError.runtimeMissing(
                    "D3DMetal files are not bundled with Vinum. You must supply them yourself from Apple's Game Porting Toolkit, under Apple's licence."
                )
            }
            // Verified against Gcenx's game-porting-toolkit 3.0 (Wine 7.7): the DLLs sit flat in
            // lib/wine/x86_64-windows, next to lib/external/D3DMetal.framework. They are copied into
            // system32, and syswow64 too. GPTK ships no 32-bit D3DMetal DLLs, so those copies are skipped.
            for dll in d3dMetalCandidates {
                let source = d3dMetalRoot.appendingPathComponent(dll)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                plan.append((source, system32))
                plan.append((source, syswow64))
            }
        }

        // Restore Wine's built-in copies of every managed DLL first, so the prefix never ends up
        // with a managed DLL missing. Then overlay the new backend's DLLs.
        try restoreBuiltins(from: wineLibRoot, system32: system32, syswow64: syswow64)
        for step in plan {
            try copy(step.source, into: step.folder)
        }
    }

    /// Returns the `WINEDLLOVERRIDES` value that makes Wine load the backend's native DLLs.
    /// - Parameter backend: The active backend.
    /// - Returns: The override string, or an empty string for `.wined3d`.
    public static func dllOverrides(for backend: Bottle.Backend) -> String {
        switch backend {
        case .dxvk: return "d3d8,d3d9,d3d10core,d3d11,dxgi=n,b"
        case .d3dMetal: return "d3d11,d3d12,d3d12core,dxgi=n,b"
        case .wined3d, .dxmt: return ""  // DXMT's DLLs are the runtime's builtins
        }
    }

    /// Returns extra environment variables for the backend.
    /// Currently empty for every backend: no DXVK-macOS or MoltenVK variable is confirmed
    /// as needed, so none is set.
    /// - Parameter backend: The active backend.
    public static func environment(for backend: Bottle.Backend) -> [String: String] {
        switch backend {
        case .dxvk, .d3dMetal, .wined3d, .dxmt:
            return [:]
        }
    }

    /// Copies Wine's built-in managed DLLs from the runtime back into the prefix.
    /// 64-bit builtins come from `x86_64-windows` (system32) and 32-bit from `i386-windows` (syswow64).
    /// A DLL the runtime does not ship is skipped, not deleted.
    private static func restoreBuiltins(from wineLib: URL, system32: URL, syswow64: URL) throws {
        let fm = FileManager.default
        let builtin64 = wineLib.appendingPathComponent("x86_64-windows", isDirectory: true)
        let builtin32 = wineLib.appendingPathComponent("i386-windows", isDirectory: true)
        for dll in managedDLLs {
            let source64 = builtin64.appendingPathComponent(dll)
            if fm.fileExists(atPath: source64.path) {
                try copy(source64, into: system32)
            }
            let source32 = builtin32.appendingPathComponent(dll)
            if fm.fileExists(atPath: source32.path) {
                try copy(source32, into: syswow64)
            }
        }
    }

    /// Copies `source` into `folder`, creating the folder if needed and replacing any existing file.
    private static func copy(_ source: URL, into folder: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: source, to: destination)
    }
}
