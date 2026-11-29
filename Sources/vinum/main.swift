import Foundation
import VinumCore

// Usage:
//   vinum doctor
//   vinum bottle create <name>
//   vinum run <bottle> <path/to/file.exe>

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())
let store = BottleStore(root: BottleStore.defaultRoot)

/// Installs a catalog entry (and what it needs) from the synchronous top level, printing progress.
func installWithProgress(_ entry: RuntimeCatalogEntry, using installer: RuntimeInstaller) throws {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var failure: Error?
    Task {
        do {
            try await installer.install(entry) { stage in
                switch stage {
                case .downloading(let id, let fraction):
                    let percent = fraction.map { " \(Int($0 * 100))%" } ?? ""
                    print("\rDownloading \(id)\(percent)", terminator: "")
                    fflush(stdout)
                case .verifying(let id): print("\nVerifying \(id)")
                case .extracting(let id): print("Unpacking \(id)")
                }
            }
        } catch {
            failure = error
        }
        done.signal()
    }
    done.wait()
    if let failure { throw failure }
}

do {
    switch args.first {
    case "doctor":
        print("Apple Silicon: \(RosettaCheck.isAppleSilicon)")
        print("Rosetta 2:     \(RosettaCheck.isInstalled() ? "installed" : "MISSING (run: softwareupdate --install-rosetta)")")
        do {
            print("Wine:          \(try RuntimeManager(root: RuntimeManager.defaultRoot).activeWineBinary().path)")
        } catch {
            print("Wine:          \(error)")
        }

    case "bottle" where args.count >= 3 && args[1] == "create":
        let bottle = try store.create(name: args[2])
        print("Created bottle '\(bottle.name)' at \(bottle.prefixPath.deletingLastPathComponent().path)")

    case "bottle" where args.count >= 3 && args[1] == "init":
        // Creates or updates the prefix with the bottle's own runtime (wineboot -u).
        let bottle = try store.load(named: args[2])
        let wine = try RuntimeManager(root: RuntimeManager.defaultRoot).wineBinary(for: bottle)
        print("Initializing '\(bottle.name)' with \(wine.path) ...")
        try WineLauncher(wineBinary: wine).initializePrefix(bottle)
        print("Prefix ready.")

    case "runtimes":
        let manager = RuntimeManager(root: RuntimeManager.defaultRoot)
        let defaultPath = try? manager.activeWineBinary().path
        for name in manager.installedRuntimes() {
            let isDefault = defaultPath?.contains("/Runtimes/\(name)/") == true
            print(isDefault ? "\(name)  (default)" : name)
        }
        let installer = RuntimeInstaller(runtimes: manager)
        if let dxvk = installer.installedDXVK() {
            print("\nGraphics:\n  \(RuntimeCatalog.dxvkID)  \(dxvk.path)")
        }
        let available = RuntimeCatalog.entries.filter { !installer.isInstalled($0) }
        if !available.isEmpty {
            print("\nAvailable to install (vinum install-runtime <name>):")
            for entry in available {
                print("  \(entry.id)  \(entry.title), \(entry.size / 1_000_000) MB")
            }
        }

    case "install-runtime" where args.count >= 2:
        guard let entry = RuntimeCatalog.entry(id: args[1]) else {
            fail("unknown runtime '\(args[1])'; available: \(RuntimeCatalog.entries.map(\.id).joined(separator: ", "))")
        }
        let installer = RuntimeInstaller(runtimes: RuntimeManager(root: RuntimeManager.defaultRoot))
        if installer.isInstalled(entry) {
            print("\(entry.id) is already installed.")
        } else {
            try installWithProgress(entry, using: installer)
            print("Installed \(entry.id).")
        }

    case "runtime" where args.count >= 3:
        // vinum runtime <bottle> <name|default>: pins the bottle to a runtime, or back to the default rule.
        var bottle = try store.load(named: args[1])
        let manager = RuntimeManager(root: RuntimeManager.defaultRoot)
        if args[2] == "default" {
            bottle.runtime = nil
        } else {
            guard manager.installedRuntimes().contains(args[2]) else {
                fail("no runtime '\(args[2])'; installed: \(manager.installedRuntimes().joined(separator: ", "))")
            }
            bottle.runtime = args[2]
        }
        _ = try manager.wineBinary(for: bottle) // fails early on D3DMetal + named runtime
        try store.save(bottle)
        print("Runtime for '\(bottle.name)' set to \(bottle.runtime ?? "default"). Run: vinum bottle init \"\(bottle.name)\"")

    case "run" where args.count >= 3:
        let bottle = try store.load(named: args[1])
        let wine = try RuntimeManager(root: RuntimeManager.defaultRoot).wineBinary(for: bottle)
        let exe = URL(fileURLWithPath: args[2])
        guard FileManager.default.fileExists(atPath: exe.path) else { fail("no such file: \(exe.path)") }
        // Anything after the exe is passed to the program, e.g. Unity's -force-d3d9.
        let process = try WineLauncher(wineBinary: wine).run(exe: exe, arguments: Array(args.dropFirst(3)), in: bottle)
        process.waitUntilExit()
        exit(process.terminationStatus)

    case "backend" where args.count >= 3:
        // vinum backend <bottle> <dxvk|d3dmetal|wined3d> [--dxvk <dir>] [--d3dmetal <dir>]
        var bottle = try store.load(named: args[1])
        guard let backend = Bottle.Backend.allCases.first(where: { $0.rawValue.lowercased() == args[2].lowercased() }) else {
            fail("unknown backend \(args[2]); use one of: \(Bottle.Backend.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        func option(_ flag: String) -> URL? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return URL(fileURLWithPath: args[i + 1])
        }
        let manager = RuntimeManager(root: RuntimeManager.defaultRoot)
        var candidate = bottle
        candidate.backend = backend
        // A DXMT runtime pinned for DXMT would keep DXMT active under any other backend.
        if backend != .dxmt, let pinned = bottle.runtime, manager.hasDXMT(runtime: pinned) {
            candidate.runtime = nil
        }
        let oldWine = try? manager.wineBinary(for: bottle)
        let wine = try manager.wineBinary(for: candidate)
        let wineLib = wine.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib/wine", isDirectory: true)
        // D3DMetal DLLs default to the GPTK runtime's own copies, which match its Wine version.
        let d3dMetalDefault = RuntimeManager.gptkWineRoot.appendingPathComponent("lib/wine/x86_64-windows", isDirectory: true)
        // Without --dxvk, DXVK comes from the catalog, downloaded now if it is missing.
        var dxvkRoot = option("--dxvk")
        if backend == .dxvk, dxvkRoot == nil {
            let installer = RuntimeInstaller(runtimes: manager)
            if installer.installedDXVK() == nil, let entry = RuntimeCatalog.entry(id: RuntimeCatalog.dxvkID) {
                try installWithProgress(entry, using: installer)
            }
            dxvkRoot = installer.installedDXVK()
        }
        try GraphicsBackendInstaller.apply(
            backend, to: bottle, dxvkRoot: dxvkRoot,
            d3dMetalRoot: option("--d3dmetal") ?? d3dMetalDefault, wineLibRoot: wineLib)
        try store.save(candidate)
        print("Backend set to \(backend.rawValue) for '\(bottle.name)'")
        if oldWine != wine {
            print("The Wine runtime changed; update the prefix with: vinum bottle init \"\(bottle.name)\"")
        }

    case "status":
        // vinum status [bottle]: which runs are going, per bottle (works for app and CLI runs).
        let bottles = args.count >= 2 ? [try store.load(named: args[1])] : try store.list()
        for bottle in bottles {
            let live = RunLog.live(in: bottle)
            let server = WineServerProbe.isRunning(prefix: bottle.prefixPath)
            let summary = live.isEmpty ? (server ? "Wine active (no Vinum run)" : "idle")
                                       : "running: \(live.map(\.program).joined(separator: ", "))"
            print("\(bottle.name): \(summary)")
        }

    case "logs" where args.count >= 2:
        // vinum logs <bottle> [lines]: shows the newest run log, last N lines (default 60).
        let bottle = try store.load(named: args[1])
        let count = args.count >= 3 ? (Int(args[2]) ?? 60) : 60
        guard let log = WineLauncher.latestLog(for: bottle) else { fail("no run logs yet for '\(bottle.name)'") }
        let lines = (try String(contentsOf: log, encoding: .utf8)).split(separator: "\n", omittingEmptySubsequences: false)
        print("== \(log.path)")
        print(lines.suffix(count).joined(separator: "\n"))

    case "selftest":
        // Replaces XCTest, which the Command Line Tools toolchain does not ship.
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("vinum-selftest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let temp = BottleStore(root: tmp)
        let made = try temp.create(name: "games", backend: .dxvk)
        check("bottle save/load round-trip", try temp.load(named: "games") == made)
        check("bottle list finds it", try temp.list().map(\.name) == ["games"])
        check("prefix folder exists", FileManager.default.fileExists(atPath: made.prefixPath.path))
        // A vinum.json written before the runtime field existed must still load, with runtime nil.
        let legacy = """
        {"backend":"dxvk","env":{},"id":"1C8954F5-A441-45AE-A1E1-196FA6514B83","name":"old",
         "prefixPath":"file:///tmp/old/prefix/","windowsVersion":"win10"}
        """
        let decoded = try? JSONDecoder().decode(Bottle.self, from: Data(legacy.utf8))
        check("legacy vinum.json decodes with runtime nil", decoded != nil && decoded?.runtime == nil)
        check("sha256(\"abc\")", sha256Hex(Data("abc".utf8))
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        var envBottle = made
        var launcher = WineLauncher(wineBinary: URL(fileURLWithPath: "/nonexistent/wine64"))
        launcher.extraEnvironment = ["WINEDEBUG": "-all", "WINEESYNC": "0"]
        check("extra WINEDEBUG applied", launcher.environment(for: envBottle)["WINEDEBUG"] == "-all")
        envBottle.env = ["WINEDEBUG": "warn+all", "WINEESYNC": "1"]
        let layered = launcher.environment(for: envBottle)
        check("bottle WINEDEBUG beats extra", layered["WINEDEBUG"] == "warn+all")
        check("extra WINEESYNC=0 beats bottle WINEESYNC=1", layered["WINEESYNC"] == "0")
        // DXMT runtime resolution, against a fake Runtimes folder.
        let fakeRoot = tmp.appendingPathComponent("Runtimes", isDirectory: true)
        func fakeRuntime(_ name: String, dxmt: Bool) throws {
            let bin = fakeRoot.appendingPathComponent("\(name)/bin", isDirectory: true)
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: bin.appendingPathComponent("wine").path,
                                           contents: Data(), attributes: [.posixPermissions: 0o755])
            if dxmt {
                let unix = fakeRoot.appendingPathComponent("\(name)/lib/wine/x86_64-unix", isDirectory: true)
                try FileManager.default.createDirectory(at: unix, withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: unix.appendingPathComponent("winemetal.so").path, contents: Data())
            }
        }
        try fakeRuntime("11.21-staging", dxmt: false)
        try fakeRuntime(RuntimeManager.dxmtRuntimeID, dxmt: true)
        let fakes = RuntimeManager(root: fakeRoot)
        var dx = made
        dx.backend = .dxmt
        check("dxmt bottle uses the DXMT runtime",
              (try? fakes.wineBinary(for: dx))?.path.contains(RuntimeManager.dxmtRuntimeID) == true)
        dx.runtime = "11.21-staging"
        check("dxmt on a runtime without DXMT is refused", (try? fakes.wineBinary(for: dx)) == nil)
        var plain = made
        plain.backend = .dxvk
        check("DXMT runtime never becomes the default",
              (try? fakes.wineBinary(for: plain))?.path.contains("11.21-staging") == true)

        // Catalog sanity: unique ids, pinned SHA-256 digests, https downloads.
        let ids = RuntimeCatalog.entries.map(\.id)
        check("catalog ids are unique", Set(ids).count == ids.count)
        check("catalog digests are 64 hex chars", RuntimeCatalog.entries.allSatisfy {
            $0.sha256.count == 64 && $0.sha256.allSatisfy(\.isHexDigit)
        })
        check("catalog downloads use https", RuntimeCatalog.entries.allSatisfy { $0.url.scheme == "https" })
        check("DXVK is a graphics pack, not a Wine runtime",
              RuntimeCatalog.entry(id: RuntimeCatalog.dxvkID)?.isWineRuntime == false)
        // DXVK detection against a fake Graphics folder next to the fake Runtimes folder.
        let fakeInstaller = RuntimeInstaller(runtimes: fakes, downloads: tmp.appendingPathComponent("Downloads"))
        check("no DXVK before it is installed", fakeInstaller.installedDXVK() == nil)
        for arch in ["x64", "x32"] {
            let dir = fakeInstaller.graphicsRoot.appendingPathComponent("\(RuntimeCatalog.dxvkID)/\(arch)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: dir.appendingPathComponent("d3d11.dll").path, contents: Data())
        }
        check("installed DXVK is found under Graphics/", fakeInstaller.installedDXVK()?.lastPathComponent == RuntimeCatalog.dxvkID)
        check("DXVK never shows up as a Wine runtime", !fakes.installedRuntimes().contains(RuntimeCatalog.dxvkID))

        // Run-log header: exact arguments survive, old logs still parse.
        let tricky = ["-config", "C:\\Program Files\\Game\\my settings.ini", "say \"hi\"", "two\nlines", ""]
        let header = RunLogHeader(bottle: "games", backend: "dxvk", runtime: "/r/bin/wine", exe: "/g/My Game.exe",
                                  arguments: tricky, pid: 4242, pidStart: 1_764_000_000.25)
        let parsed = RunLogHeader.fields(in: header.text + "wine output: not a header field\n")
        check("header args-json round-trips spaces, quotes, newlines", RunLogHeader.arguments(from: parsed) == tricky)
        check("header keeps exe with spaces", parsed["exe"] == "/g/My Game.exe")
        check("a newline in an argument does not end the header early", parsed["started"] != nil && parsed["pid"] == "4242")
        check("header stops at the blank line", parsed["wine output"] == nil)
        check("header pid and start time parse",
              RunLogHeader.process(from: parsed).map { $0.pid == 4242 && $0.start == 1_764_000_000.25 } == true)
        let oldStyle = "Vinum run log\nbottle:  Apps\nbackend: wined3d\nruntime: /r/wine\nexe:     /x/setup.exe\nargs:    /S /D=C:\\x\nstarted: 2026-11-28 19:20:22 +0000\n\nlog\n"
        let oldFields = RunLogHeader.fields(in: oldStyle)
        check("old header: args split on spaces", RunLogHeader.arguments(from: oldFields) == ["/S", "/D=C:\\x"])
        check("old header: no pid", RunLogHeader.process(from: oldFields) == nil)
        check("old header: empty args gives none", RunLogHeader.arguments(from: ["args": ""]) == [])

        // Run tracking: a log's state comes from its exit line, else from its recorded pid.
        let me = ProcessInfo.processInfo.processIdentifier
        let myStart = ProcessCheck.startTime(of: me)
        check("own start time is readable", myStart != nil)
        check("own pid with its start time is alive", ProcessCheck.isAlive(pid: me, start: myStart))
        check("own pid with a different start time is not (pid reuse)",
              !ProcessCheck.isAlive(pid: me, start: (myStart ?? 0) - 60))
        let finished = Process()
        finished.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try finished.run()
        finished.waitUntilExit()
        check("a finished process is not alive", !ProcessCheck.isAlive(pid: finished.processIdentifier, start: nil))
        let logDir = WineLauncher.logsFolder(for: made)
        try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        var fakeLogCount = 0
        func fakeLog(_ name: String, pid: Int32?, start: Double?, exitLine: Bool) throws -> RunLog {
            var text = RunLogHeader(bottle: "games", backend: "dxvk", runtime: "/r/wine", exe: "/g/\(name).exe",
                                    arguments: [], pid: pid, pidStart: start).text + "output\n"
            if exitLine { text += "\nexited with status 3 at \(Date())\n" }
            fakeLogCount += 1
            let url = logDir.appendingPathComponent("20261129-12000\(fakeLogCount)-\(name).log")
            try text.write(to: url, atomically: true, encoding: .utf8)
            return RunLog(url: url, program: name, started: Date())
        }
        check("log with exit line: exited", try fakeLog("done", pid: me, start: myStart, exitLine: true).state() == .exited(3))
        check("log with live pid: running", try fakeLog("live", pid: me, start: myStart, exitLine: false).state() == .running)
        check("log with dead pid: ended, status unknown",
              try fakeLog("gone", pid: finished.processIdentifier, start: nil, exitLine: false).state() == .endedUnknown)
        check("log without pid: unknown", try fakeLog("older", pid: nil, start: nil, exitLine: false).state() == .unknown)
        check("live runs lists only the running one", RunLog.live(in: made).map(\.program) == ["live"])
        check("probe: no wineserver for a fresh prefix", !WineServerProbe.isRunning(prefix: made.prefixPath))

        print(failures == 0 ? "all checks passed" : "\(failures) check(s) failed")
        exit(failures == 0 ? 0 : 1)

    default:
        fail("""
        usage: vinum doctor | selftest | runtimes | install-runtime <name>
               vinum bottle create <name> | bottle init <bottle>
               vinum runtime <bottle> <name|default>
               vinum backend <bottle> <dxvk|wined3d|d3dMetal> [--dxvk DIR]
               vinum run <bottle> <exe> [args...] | logs <bottle> [lines]
        """)
    }
} catch {
    fail("error: \(error)")
}
