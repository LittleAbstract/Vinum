import Foundation

/// Checks whether Rosetta 2 is available. Windows apps are x86/x64, so on Apple Silicon
/// the Wine build has to run as x86_64 under Rosetta.
public enum RosettaCheck {
    public static var isAppleSilicon: Bool {
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafeBytes(of: &sysinfo.machine) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
        return machine == "arm64"
    }

    /// True when an x86_64 process can run. Uses `arch -x86_64 /usr/bin/true`,
    /// which fails with "Bad CPU type" when Rosetta is missing.
    public static func isInstalled() -> Bool {
        guard isAppleSilicon == true else { return true }
        return run("/usr/bin/arch", ["-x86_64", "/usr/bin/true"]).status == 0
    }

    /// Apple says macOS 27 is the last release with full Rosetta for Intel apps. Later
    /// releases keep only a limited Rosetta for older games, which may not cover Wine.
    public static let lastFullRosettaRelease = 27

    /// The running macOS major version. `VINUM_FAKE_MACOS_MAJOR` overrides it for testing.
    public static var macOSMajorVersion: Int {
        if let fake = ProcessInfo.processInfo.environment["VINUM_FAKE_MACOS_MAJOR"], let value = Int(fake) {
            return value
        }
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }

    /// A warning about Rosetta's phase-out, or nil when it does not apply (Intel Macs, or macOS before 27).
    public static var phaseOutNotice: String? {
        guard isAppleSilicon else { return nil }
        let major = macOSMajorVersion
        if major > lastFullRosettaRelease {
            return "This macOS has only limited Rosetta support. Windows apps run by Vinum may not start."
        }
        if major == lastFullRosettaRelease {
            return "Apple is ending Rosetta after macOS \(lastFullRosettaRelease). Vinum needs Rosetta to run Windows apps, so they may stop working in the next macOS."
        }
        return nil
    }

    /// Installs Rosetta 2. This needs an administrator and accepts Apple's licence.
    public static func install() throws {
        let result = run("/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"])
        guard result.status == 0 else {
            throw VinumError.processFailed("softwareupdate --install-rosetta exited \(result.status): \(result.output)")
        }
    }

    private static func run(_ exe: String, _ args: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: exe)
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

public enum VinumError: Error, CustomStringConvertible {
    case processFailed(String)
    case runtimeMissing(String)
    case bottleNotFound(String)
    case installFailed(String)
    case helperFailed(String)

    public var description: String {
        switch self {
        case .installFailed(let m): return "Runtime install failed: \(m)"
        case .helperFailed(let m): return "Helper install failed: \(m)"
        case .processFailed(let m): return "Process failed: \(m)"
        case .runtimeMissing(let m): return "Wine runtime missing: \(m)"
        case .bottleNotFound(let m): return "Bottle not found: \(m)"
        }
    }
}
