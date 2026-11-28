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
        let installed = Set(manager.installedRuntimes())
        let available = RuntimeCatalog.entries.filter { !installed.contains($0.id) }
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
            let done = DispatchSemaphore(value: 0)
            var failure: Error?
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
        try GraphicsBackendInstaller.apply(
            backend, to: bottle, dxvkRoot: option("--dxvk"),
            d3dMetalRoot: option("--d3dmetal") ?? d3dMetalDefault, wineLibRoot: wineLib)
        try store.save(candidate)
        print("Backend set to \(backend.rawValue) for '\(bottle.name)'")
        if oldWine != wine {
            print("The Wine runtime changed; update the prefix with: vinum bottle init \"\(bottle.name)\"")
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
