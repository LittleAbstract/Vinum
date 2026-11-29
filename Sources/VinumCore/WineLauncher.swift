import Foundation

/// Runs Wine for a bottle. Launches go through `arch -x86_64` on Apple Silicon.
public struct WineLauncher {
    /// Path to the Wine binary, for example `<runtime>/bin/wine64`.
    public let wineBinary: URL

    /// Global environment from app settings (log level, esync/msync). See `environment(for:)` for precedence.
    public var extraEnvironment: [String: String] = [:]

    public init(wineBinary: URL) {
        self.wineBinary = wineBinary
    }

    /// The environment for a bottle: WINEPREFIX, the backend's settings, and the bottle's own vars.
    public func environment(for bottle: Bottle) -> [String: String] {
        // Precedence, lowest to highest:
        //   process environment < built-in defaults < extraEnvironment < bottle.env
        // Exception: extraEnvironment WINEESYNC/WINEMSYNC == "0" (sync disabled globally) beats bottle.env.
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = bottle.prefixPath.path
        // Errors and unimplemented-feature warnings go to the run log. Other Wine channels stay quiet.
        env["WINEDEBUG"] = env["WINEDEBUG"] ?? "err+all,fixme-all"
        // Skip the Wine Mono and Gecko install prompts, which block first-run prefix setup,
        // and load the backend's native D3D DLLs (DXVK or D3DMetal) instead of Wine's builtins.
        let backendOverride = GraphicsBackendInstaller.dllOverrides(for: bottle.backend)
        // With the Wine Mono helper installed, .NET (mscoree) stays on; only Gecko is skipped.
        let hasMono = bottle.installedHelpers?.contains(HelperCatalog.wineMonoID) == true
        let overrides = [hasMono ? "mshtml=" : "mscoree,mshtml="] + (backendOverride.isEmpty ? [] : [backendOverride])
        env["WINEDLLOVERRIDES"] = (bottle.env["WINEDLLOVERRIDES"] ?? overrides.joined(separator: ";"))
        for (key, value) in extraEnvironment {
            env[key] = value
        }
        for (key, value) in bottle.env {
            env[key] = value
        }
        for key in ["WINEESYNC", "WINEMSYNC"] where extraEnvironment[key] == "0" {
            env[key] = "0"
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

    /// Folder holding a bottle's run logs: `<bottle>/logs`.
    public static func logsFolder(for bottle: Bottle) -> URL {
        bottle.prefixPath.deletingLastPathComponent().appendingPathComponent("logs", isDirectory: true)
    }

    /// Runs a `.exe` in the bottle. Output goes to `onOutput` and to a new log file in `logsFolder`.
    /// The log file is named `<yyyyMMdd-HHmmss>-<exe name>.log` and starts with a header
    /// (backend, runtime, exe path), so a bad run can be checked afterwards.
    @discardableResult
    public func run(
        exe: URL,
        arguments: [String] = [],
        in bottle: Bottle,
        onOutput: @escaping (String) -> Void = { print($0, terminator: "") },
        onExit: @escaping (Int32) -> Void = { _ in }
    ) throws -> Process {
        // Pass the exe straight to wine, not through `start /unix`: `start` puts console programs in
        // their own console, so their stdout never reaches the pipe we read.
        // An .msi is not a program: Wine's msiexec installs it.
        let command = exe.pathExtension.lowercased() == "msi" ? ["msiexec", "/i", exe.path] : [exe.path]
        let process = makeProcess(for: bottle, arguments: command + arguments)
        // Games load assets by relative path (gfx/..., data/...), so start in the exe's own folder.
        process.currentDirectoryURL = exe.deletingLastPathComponent()

        let logs = Self.logsFolder(for: bottle)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let logURL = logs.appendingPathComponent("\(formatter.string(from: Date()))-\(exe.deletingPathExtension().lastPathComponent).log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let logFile = try FileHandle(forWritingTo: logURL)

        // The header records the pid, which exists only once the process runs. Output and the
        // exit line go through a serial queue that stays suspended until the header is written,
        // so nothing can land in the log before it.
        let writes = DispatchQueue(label: "vinum.runlog")
        writes.suspend()
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            writes.async {
                logFile.write(data)
                onOutput(String(decoding: data, as: UTF8.self))
            }
        }
        process.terminationHandler = { finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            // Not drained to EOF: a Wine child that inherited the pipe could keep it open forever.
            writes.async {
                logFile.write(Data("\nexited with status \(finished.terminationStatus) at \(Date())\n".utf8))
                try? logFile.close()
                onExit(finished.terminationStatus)
            }
        }
        do {
            try process.run()
        } catch {
            writes.resume()
            try? logFile.close()
            try? FileManager.default.removeItem(at: logURL)
            throw error
        }
        let pid = process.processIdentifier
        let header = RunLogHeader(bottle: bottle.name, backend: bottle.backend.rawValue,
                                  runtime: wineBinary.path, exe: exe.path, arguments: arguments,
                                  pid: pid, pidStart: ProcessCheck.startTime(of: pid))
        logFile.write(Data(header.text.utf8))
        writes.resume()
        return process
    }

    /// The newest run log for a bottle, or nil if there is none.
    public static func latestLog(for bottle: Bottle) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: logsFolder(for: bottle).path)) ?? []
        return names.filter { $0.hasSuffix(".log") }.sorted().last.map { logsFolder(for: bottle).appendingPathComponent($0) }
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
        try runServer(["-k"], for: bottle)
    }

    /// Waits until every Wine process of the bottle has exited and the registry is saved (`wineserver -w`).
    public func waitForServer(_ bottle: Bottle) throws {
        try runServer(["-w"], for: bottle)
    }

    private func runServer(_ arguments: [String], for bottle: Bottle) throws {
        let wineserver = wineBinary.deletingLastPathComponent().appendingPathComponent("wineserver")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        process.arguments = ["-x86_64", wineserver.path] + arguments
        process.environment = environment(for: bottle)
        try process.run()
        process.waitUntilExit()
    }
}
