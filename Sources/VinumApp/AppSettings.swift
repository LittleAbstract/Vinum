import SwiftUI
import AppKit
import VinumCore

/// User preferences, kept in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .system: return "Match system"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    enum LogLevel: String, CaseIterable, Identifiable {
        case quiet, errors, verbose
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .quiet: return "Quiet"
            case .errors: return "Errors only"
            case .verbose: return "Verbose"
            }
        }
        var explanation: String {
            switch self {
            case .quiet: return "Wine prints nothing. Run logs only contain the program's own output."
            case .errors: return "Wine logs errors and skips the rest. Good for everyday use."
            case .verbose: return "Wine also logs warnings and unimplemented features. Logs get large, so use this when chasing a problem."
            }
        }
        var wineDebug: String {
            switch self {
            case .quiet: return "-all"
            case .errors: return "err+all,fixme-all"
            case .verbose: return "err+all,warn+all,fixme+all"
            }
        }
    }

    static let windowsVersions: [(id: String, name: String)] = [
        ("win11", "Windows 11"), ("win10", "Windows 10"), ("win81", "Windows 8.1"),
        ("win7", "Windows 7"), ("winxp", "Windows XP"),
    ]

    private enum Key {
        static let appearance = "vinum.appearance"
        static let backend = "vinum.defaultBackend"
        static let runtime = "vinum.defaultRuntime"
        static let windows = "vinum.defaultWindowsVersion"
        static let logLevel = "vinum.logLevel"
        static let sync = "vinum.syncEnabled"
    }

    @Published var appearance: Appearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Key.appearance)
            applyAppearance()
        }
    }
    @Published var defaultBackend: Bottle.Backend {
        didSet { UserDefaults.standard.set(defaultBackend.rawValue, forKey: Key.backend) }
    }
    /// nil means "Default" (whatever runtime Vinum picks).
    @Published var defaultRuntime: String? {
        didSet { UserDefaults.standard.set(defaultRuntime, forKey: Key.runtime) }
    }
    @Published var defaultWindowsVersion: String {
        didSet { UserDefaults.standard.set(defaultWindowsVersion, forKey: Key.windows) }
    }
    @Published var logLevel: LogLevel {
        didSet { UserDefaults.standard.set(logLevel.rawValue, forKey: Key.logLevel) }
    }
    @Published var syncEnabled: Bool {
        didSet { UserDefaults.standard.set(syncEnabled, forKey: Key.sync) }
    }

    init() {
        let d = UserDefaults.standard
        appearance = d.string(forKey: Key.appearance).flatMap(Appearance.init(rawValue:)) ?? .system
        defaultBackend = d.string(forKey: Key.backend).flatMap(Bottle.Backend.init(rawValue:)) ?? .dxvk
        defaultRuntime = d.string(forKey: Key.runtime)
        defaultWindowsVersion = d.string(forKey: Key.windows) ?? "win10"
        logLevel = d.string(forKey: Key.logLevel).flatMap(LogLevel.init(rawValue:)) ?? .errors
        syncEnabled = d.object(forKey: Key.sync) as? Bool ?? true
        applyAppearance()
    }

    /// Environment passed to every Wine launch (`WineLauncher.extraEnvironment`).
    var launchEnvironment: [String: String] {
        var env = ["WINEDEBUG": logLevel.wineDebug]
        if !syncEnabled {
            env["WINEESYNC"] = "0"
            env["WINEMSYNC"] = "0"
        }
        return env
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Sets the app-wide AppKit appearance. NSApp can be nil early in launch, so call again on appear.
    func applyAppearance() {
        guard let app = NSApp else { return }
        switch appearance {
        case .system: app.appearance = nil
        case .light: app.appearance = NSAppearance(named: .aqua)
        case .dark: app.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
