import Foundation

/// A program that was run in a bottle, read back from the header of its run log.
public struct RecentProgram: Identifiable, Equatable, Sendable {
    public var id: String { exe.path }
    public let exe: URL
    public let arguments: [String]
    public let lastRun: Date

    /// The programs run in a bottle, newest first, one entry per exe, skipping exes that no
    /// longer exist. Arguments come from the log's `args:` line, split on spaces.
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
            let arguments = (header["args"] ?? "").split(separator: " ").map(String.init)
            let date = stamp.date(from: String(name.prefix(15))) ?? Date.distantPast
            programs.append(RecentProgram(exe: URL(fileURLWithPath: exePath), arguments: arguments, lastRun: date))
        }
        return programs
    }

    /// The `key: value` lines at the top of a run log, read from the first 2 KB only.
    static func header(of log: URL) -> [String: String]? {
        guard let handle = try? FileHandle(forReadingFrom: log) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 2048) else { return nil }
        var fields: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[String(line[..<colon])] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return fields
    }
}

/// One run log file of a bottle, for the in-app log viewer.
public struct RunLog: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    /// The program's file name without `.exe`, from the log's file name.
    public let program: String
    public let started: Date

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
