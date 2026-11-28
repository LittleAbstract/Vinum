import Foundation

/// Runs Wine for a bottle. Launches go through `arch -x86_64` on Apple Silicon.
public struct WineLauncher {
    /// Path to the Wine binary, for example `<runtime>/bin/wine64`.
    public let wineBinary: URL

    public init(wineBinary: URL) {
        self.wineBinary = wineBinary
    }

    /// The environment for a bottle: WINEPREFIX, the backend's settings, and the bottle's own vars.
    public func environment(for bottle: Bottle) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = bottle.prefixPath.path
        env["WINEDEBUG"] = env["WINEDEBUG"] ?? "-all"
        // Skip the Wine Mono and Gecko install prompts, which block first-run prefix setup,
        // and load the backend's native D3D DLLs (DXVK or D3DMetal) instead of Wine's builtins.
        let backendOverride = GraphicsBackendInstaller.dllOverrides(for: bottle.backend)
        let overrides = ["mscoree,mshtml="] + (backendOverride.isEmpty ? [] : [backendOverride])
        env["WINEDLLOVERRIDES"] = (bottle.env["WINEDLLOVERRIDES"] ?? overrides.joined(separator: ";"))
        for (key, value) in bottle.env {
            env[key] = value
        }
        return env
    }

    /// Builds the `Process` that runs `wine <args>` for a bottle, without starting it.
    public func makeProcess(for bottle: Bottle, arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        process.arguments = ["-x86_64", wineBinary.path] + arguments
        process.environment = environment(for: bottle)
        return process
    }

    /// Runs a `.exe` in the bottle. `onOutput` receives each chunk of stdout and stderr.
    @discardableResult
    public func run(exe: URL, in bottle: Bottle, onOutput: @escaping (String) -> Void = { print($0, terminator: "") }) throws -> Process {
        // Pass the exe straight to wine, not through `start /unix`: `start` puts console programs in
        // their own console, so their stdout never reaches the pipe we read.
        let process = makeProcess(for: bottle, arguments: [exe.path])
        // Games load assets by relative path (gfx/..., data/...), so start in the exe's own folder.
        process.currentDirectoryURL = exe.deletingLastPathComponent()
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { onOutput(String(decoding: data, as: UTF8.self)) }
        }
        try process.run()
        return process
    }

    /// Creates or updates the prefix (`wineboot -u`).
    public func initializePrefix(_ bottle: Bottle) throws {
        try FileManager.default.createDirectory(at: bottle.prefixPath, withIntermediateDirectories: true)
        let process = makeProcess(for: bottle, arguments: ["wineboot", "-u"])
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw VinumError.processFailed("wineboot exited \(process.terminationStatus)")
        }
    }

    /// Stops all Wine processes for a bottle (`wineserver -k`).
    public func shutdown(_ bottle: Bottle) throws {
        let wineserver = wineBinary.deletingLastPathComponent().appendingPathComponent("wineserver")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        process.arguments = ["-x86_64", wineserver.path, "-k"]
        process.environment = environment(for: bottle)
        try process.run()
        process.waitUntilExit()
    }
}
