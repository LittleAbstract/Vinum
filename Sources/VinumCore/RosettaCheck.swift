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
