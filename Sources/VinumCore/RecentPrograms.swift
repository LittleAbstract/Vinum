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
    private static func header(of log: URL) -> [String: String]? {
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
