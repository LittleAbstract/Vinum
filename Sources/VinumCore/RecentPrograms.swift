import Foundation

/// The header at the top of a run log: `Vinum run log`, `key: value` lines, then a blank line.
/// `WineLauncher` writes it and `RecentProgram`/`RunLog` read it, both through this type.
public struct RunLogHeader: Equatable, Sendable {
    public var bottle: String
    public var backend: String
    public var runtime: String
    public var exe: String
    public var arguments: [String]
    public var started: Date
    /// The launcher process (`arch`, which execs into wine), so a later Vinum can tell whether
    /// this run is still going. Missing in logs written before run tracking existed.
    public var pid: Int32?
    /// That process's start time (seconds since 1970), which guards against a reused pid.
    public var pidStart: Double?

    public init(bottle: String, backend: String, runtime: String, exe: String, arguments: [String],
                started: Date = Date(), pid: Int32? = nil, pidStart: Double? = nil) {
        self.bottle = bottle
        self.backend = backend
        self.runtime = runtime
        self.exe = exe
        self.arguments = arguments
        self.started = started
        self.pid = pid
        self.pidStart = pidStart
    }

    /// The header text, ending with the blank line that separates it from Wine's output.
    /// `args:` keeps the old space-joined form so older Vinum builds can still read new logs;
    /// `args-json:` holds the exact arguments, including ones with spaces.
    public var text: String {
        var lines = [
            "Vinum run log",
            "bottle:    \(Self.oneLine(bottle))",
            "backend:   \(backend)",
            "runtime:   \(Self.oneLine(runtime))",
            "exe:       \(Self.oneLine(exe))",
            "args:      \(Self.oneLine(arguments.joined(separator: " ")))",
            "args-json: \(Self.json(arguments))",
            "started:   \(started)",
        ]
        if let pid { lines.append("pid:       \(pid)") }
        if let pidStart { lines.append("pidstart:  \(String(format: "%.6f", pidStart))") }
        return lines.joined(separator: "\n") + "\n\n"
    }

    /// The `key: value` fields of a header, stopping at the first blank line.
    public static func fields(in text: String) -> [String: String] {
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[String(line[..<colon])] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return fields
    }

    /// The run's arguments: exact from `args-json`, else (older logs) `args` split on spaces.
    public static func arguments(from fields: [String: String]) -> [String] {
        if let json = fields["args-json"],
           let decoded = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) {
            return decoded
        }
        return (fields["args"] ?? "").split(separator: " ").map(String.init)
    }

    /// The launch pid and its start time, when the log records them.
    public static func process(from fields: [String: String]) -> (pid: Int32, start: Double?)? {
        guard let pid = fields["pid"].flatMap({ Int32($0) }) else { return nil }
        return (pid, fields["pidstart"].flatMap { Double($0) })
    }

    private static func json(_ arguments: [String]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        // JSON escapes newlines, so the value always stays on one line.
        return (try? encoder.encode(arguments)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    /// A newline inside a value would end the header early, so it becomes a space.
    private static func oneLine(_ value: String) -> String {
        value.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
}

/// A program that was run in a bottle, read back from the header of its run log.
public struct RecentProgram: Identifiable, Equatable, Sendable {
    public var id: String { exe.path }
    public let exe: URL
    public let arguments: [String]
    public let lastRun: Date

    /// The programs run in a bottle, newest first, one entry per exe, skipping exes that no
    /// longer exist. Arguments come from the log's `args-json:` line (or `args:` in older logs).
    public static func list(for bottle: Bottle, limit: Int = 8) -> [RecentProgram] {
        let folder = WineLauncher.logsFolder(for: bottle)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".log") }
            .sorted(by: >)  // names start with yyyyMMdd-HHmmss, so this is newest first
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"

        var seen = Set<String>()
        var programs: [RecentProgram] = []
        for name in names {
            guard programs.count < limit,
                  let header = Self.header(of: folder.appendingPathComponent(name)),
                  let exePath = header["exe"], !seen.contains(exePath),
                  FileManager.default.fileExists(atPath: exePath) else { continue }
            seen.insert(exePath)
            let arguments = RunLogHeader.arguments(from: header)
            let date = stamp.date(from: String(name.prefix(15))) ?? Date.distantPast
            programs.append(RecentProgram(exe: URL(fileURLWithPath: exePath), arguments: arguments, lastRun: date))
        }
        return programs
    }

    /// The `key: value` lines at the top of a run log, read from the first 16 KB only
    /// (enough for long paths and JSON arguments; Wine's output after the header is skipped).
    public static func header(of log: URL) -> [String: String]? {
        guard let handle = try? FileHandle(forReadingFrom: log) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 16 << 10) else { return nil }
        return RunLogHeader.fields(in: String(decoding: data, as: UTF8.self))
    }
}

/// One run log file of a bottle, for the in-app log viewer.
public struct RunLog: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    /// The program's file name without `.exe`, from the log's file name.
    public let program: String
    public let started: Date

    public init(url: URL, program: String, started: Date) {
        self.url = url
        self.program = program
        self.started = started
    }

    /// The bottle's run logs, newest first.
    public static func list(for bottle: Bottle) -> [RunLog] {
        let folder = WineLauncher.logsFolder(for: bottle)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".log") }
            .sorted(by: >)
            .map { name in
                // Name format: yyyyMMdd-HHmmss-<program>.log
                let program = name.count > 20 ? String(name.dropFirst(16).dropLast(4)) : name
                return RunLog(url: folder.appendingPathComponent(name), program: program,
                              started: stamp.date(from: String(name.prefix(15))) ?? .distantPast)
            }
    }

    /// The newest run log for a given exe, or nil.
    public static func latest(for exe: URL, in bottle: Bottle) -> RunLog? {
        list(for: bottle).first { RecentProgram.header(of: $0.url)?["exe"] == exe.path }
    }

    /// The whole log text. Wine logs are small (tens of KB), so reading it all is fine; very
    /// large logs are cut to their last 2 MB.
    public func text() -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        let limit = 2 << 20
        let slice = data.count > limit ? data.suffix(limit) : data
        return String(decoding: slice, as: UTF8.self)
    }

    /// The exit status from the log's last line, or nil while the program is still running
    /// (or if Vinum quit before it ended).
    public func exitStatus() -> Int32? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 200 ? size - 200 : 0)
        let tail = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
        guard let range = tail.range(of: "exited with status ", options: .backwards) else { return nil }
        return Int32(tail[range.upperBound...].prefix { $0 == "-" || $0.isNumber })
    }
}
