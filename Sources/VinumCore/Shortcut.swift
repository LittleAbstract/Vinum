import Foundation

/// What a program shortcut launches. Stored as `Contents/Resources/shortcut.json` in the stub app.
public struct ShortcutSpec: Codable, Equatable, Sendable {
    /// The bottle, looked up by name at launch, so a runtime change in the bottle is picked up.
    public var bottle: String
    public var exe: String
    /// Exact arguments (never split on spaces).
    public var arguments: [String]

    public init(bottle: String, exe: String, arguments: [String]) {
        self.bottle = bottle
        self.exe = exe
        self.arguments = arguments
    }

    public static func load(from url: URL) throws -> ShortcutSpec {
        try JSONDecoder().decode(ShortcutSpec.self, from: Data(contentsOf: url))
    }
}

/// Makes small `.app` stubs that start one program in one bottle, for Finder, Launchpad and the Dock.
///
/// A stub is a shell script that runs `vinum launch <shortcut.json>` with the `vinum` CLI bundled
/// in Vinum.app (`Contents/Helpers/vinum`), so the Vinum window never opens. The stub is a
/// background app (`LSUIElement`), so it never bounces in the Dock or shows as not responding;
/// the program's own windows appear as usual.
public enum ShortcutMaker {
    /// `~/Applications/Vinum/`, which Spotlight and Launchpad index.
    public static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Vinum", isDirectory: true)
    }

    /// A file-system-safe app name for a program, e.g. `notepad++` for `notepad++.exe`.
    public static func name(for exe: URL) -> String {
        let base = exe.deletingPathExtension().lastPathComponent
        let cleaned = base.map { "/:".contains($0) ? "-" : $0 }
        let name = String(cleaned).trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name.hasPrefix(".") ? "Program" : name
    }

    /// Creates (or replaces an earlier Vinum shortcut of the same name) `<folder>/<name>.app`.
    /// - Parameters:
    ///   - cli: The `vinum` CLI the stub runs.
    ///   - fallbackIcon: An `.icns` to use when the exe has no icon of its own (e.g. Vinum's).
    /// - Returns: The stub app's URL.
    @discardableResult
    public static func create(name: String, spec: ShortcutSpec, cli: URL, fallbackIcon: URL?,
                              in folder: URL = defaultFolder) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = try freeLocation(for: name, in: folder)
        // Build next to the target and move it in at the end, so a failure leaves nothing half-made.
        let staging = folder.appendingPathComponent(".\(UUID().uuidString).app", isDirectory: true)
        let stagingContents = staging.appendingPathComponent("Contents", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        try fm.createDirectory(at: stagingContents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try fm.createDirectory(at: stagingContents.appendingPathComponent("Resources"), withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(spec).write(to: stagingContents.appendingPathComponent("Resources/shortcut.json"))

        let icon = stagingContents.appendingPathComponent("Resources/AppIcon.icns")
        if !PEIcon.writeICNS(fromExecutable: URL(fileURLWithPath: spec.exe), to: icon), let fallbackIcon {
            try? fm.copyItem(at: fallbackIcon, to: icon)
        }

        let script = stagingContents.appendingPathComponent("MacOS/launch")
        try launcherScript(cli: cli, appBundleID: AppIdentity.appBundleID).write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let id = sha256Hex(Data("\(spec.bottle)|\(spec.exe)".utf8)).prefix(12)
        try infoPlist(name: name, bundleID: "\(AppIdentity.appBundleID).shortcut.\(id)")
            .write(to: stagingContents.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)

        try? fm.removeItem(at: app)
        try fm.moveItem(at: staging, to: app)
        sign(app)
        return app
    }

    /// `<name>.app`, or `<name> 2.app`, … when the name is taken by something that is not a
    /// Vinum shortcut (Vinum's own shortcuts of that name are replaced).
    static func freeLocation(for name: String, in folder: URL) throws -> URL {
        let fm = FileManager.default
        for n in 1...99 {
            let candidate = folder.appendingPathComponent(n == 1 ? "\(name).app" : "\(name) \(n).app", isDirectory: true)
            let marker = candidate.appendingPathComponent("Contents/Resources/shortcut.json")
            if !fm.fileExists(atPath: candidate.path) || fm.fileExists(atPath: marker.path) { return candidate }
        }
        throw VinumError.processFailed("no free name for a shortcut called \(name)")
    }

    /// The stub's executable. It prefers the CLI recorded at creation and falls back to the one
    /// inside Vinum.app wherever LaunchServices finds it, so moving Vinum.app keeps shortcuts working.
    static func launcherScript(cli: URL, appBundleID: String) -> String {
        """
        #!/bin/sh
        # Vinum program shortcut. Starts the program described in ../Resources/shortcut.json.
        HERE="$(cd "$(dirname "$0")/.." && pwd)"
        CLI=\(shellQuoted(cli.path))
        if [ ! -x "$CLI" ]; then
            APP="$(/usr/bin/osascript -e 'POSIX path of (path to application id "\(appBundleID)")' 2>/dev/null)"
            CLI="${APP%/}/Contents/Helpers/vinum"
        fi
        if [ ! -x "$CLI" ]; then
            /usr/bin/osascript -e 'display alert "Vinum is missing" message "This shortcut needs Vinum.app. Reinstall Vinum, then try again."' >/dev/null 2>&1
            exit 1
        fi
        exec "$CLI" launch "$HERE/Resources/shortcut.json"

        """
    }

    static func infoPlist(name: String, bundleID: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleName</key>
            <string>\(xmlEscaped(name))</string>
            <key>CFBundleDisplayName</key>
            <string>\(xmlEscaped(name))</string>
            <key>CFBundleIdentifier</key>
            <string>\(bundleID)</string>
            <key>CFBundleExecutable</key>
            <string>launch</string>
            <key>CFBundleIconFile</key>
            <string>AppIcon</string>
            <key>CFBundlePackageType</key>
            <string>APPL</string>
            <key>CFBundleShortVersionString</key>
            <string>1.0</string>
            <key>LSUIElement</key>
            <true/>
        </dict>
        </plist>

        """
    }

    /// Ad-hoc signs the stub. Scripts run unsigned too, so a failure here is not fatal.
    private static func sign(_ app: URL) {
        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--force", "--sign", "-", app.path]
        codesign.standardOutput = FileHandle.nullDevice
        codesign.standardError = FileHandle.nullDevice
        try? codesign.run()
        codesign.waitUntilExit()
    }

    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func xmlEscaped(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
