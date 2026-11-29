import Foundation

/// Who Vinum is to macOS: the app's bundle id, which also names its preferences domain and
/// prefixes program-shortcut ids. It is set once, in `scripts/make-app.sh` (`VINUM_BUNDLE_ID`).
public enum AppIdentity {
    /// The id used by development builds and before a real one was chosen.
    public static let placeholderBundleID = "com.example.vinum"

    /// The app's bundle id. For the CLI bundled at `Vinum.app/Contents/Helpers/vinum`, this is
    /// the enclosing app's id; for a plain `swift build` CLI, the placeholder.
    public static var appBundleID: String {
        if Bundle.main.bundleURL.pathExtension == "app", let id = Bundle.main.bundleIdentifier {
            return id
        }
        if let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            let contents = exe.deletingLastPathComponent().deletingLastPathComponent()
            if contents.lastPathComponent == "Contents",
               let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")),
               let id = info["CFBundleIdentifier"] as? String {
                return id
            }
        }
        return placeholderBundleID
    }

    /// The app's preferences, also when read from the CLI (a separate process with its own domain).
    public static var appDefaults: UserDefaults {
        if Bundle.main.bundleURL.pathExtension == "app" { return .standard }
        return UserDefaults(suiteName: appBundleID) ?? .standard
    }

    /// After a bundle id change, copies Vinum's settings (`vinum.*` keys) from the placeholder
    /// domain, once, so the selection, DXVK folder and Settings survive the rename.
    public static func migratePreferencesIfNeeded() {
        let id = appBundleID
        guard id != placeholderBundleID,
              let old = UserDefaults.standard.persistentDomain(forName: placeholderBundleID) else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "vinum.migratedFromPlaceholder") else { return }
        for (key, value) in old where key.hasPrefix("vinum.") && defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: "vinum.migratedFromPlaceholder")
    }
}

/// The Wine environment that follows from the user's Settings (log level, esync/msync). The app
/// and program shortcuts (`vinum launch`) both use it, so a shortcut runs like the app would.
public enum LaunchSettings {
    public static let logLevelKey = "vinum.logLevel"
    public static let syncKey = "vinum.syncEnabled"

    /// WINEDEBUG for a log level name (`quiet`, `errors`, `verbose`); unknown names mean `errors`.
    public static func wineDebug(forLogLevel level: String?) -> String {
        switch level {
        case "quiet": return "-all"
        case "verbose": return "err+all,warn+all,fixme+all"
        default: return "err+all,fixme-all"
        }
    }

    public static func environment(logLevel: String?, syncEnabled: Bool) -> [String: String] {
        var env = ["WINEDEBUG": wineDebug(forLogLevel: logLevel)]
        if !syncEnabled {
            env["WINEESYNC"] = "0"
            env["WINEMSYNC"] = "0"
        }
        return env
    }

    /// The environment from saved Settings, with the app's defaults when nothing is saved.
    public static func environment(from defaults: UserDefaults) -> [String: String] {
        environment(logLevel: defaults.string(forKey: logLevelKey),
                    syncEnabled: defaults.object(forKey: syncKey) as? Bool ?? true)
    }
}
