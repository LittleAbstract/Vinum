import Darwin
import Foundation

/// Process checks that let any Vinum (app or CLI, before or after a relaunch) tell which runs
/// are still going, from the pid and start time each run log records.
public enum ProcessCheck {
    /// The process's start time in seconds since 1970, or nil if there is no such process.
    public static func startTime(of pid: Int32) -> Double? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        if info.kp_proc.p_stat == SZOMB { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        return Double(started.tv_sec) + Double(started.tv_usec) / 1_000_000
    }

    /// True if `pid` is running and, when `start` is given, is the same process that started then
    /// (a pid can be reused by an unrelated process after the original one exits).
    public static func isAlive(pid: Int32, start: Double?) -> Bool {
        guard pid > 0, let actual = startTime(of: pid) else { return false }
        guard let start else { return true }
        return abs(actual - start) < 0.001
    }
}

/// What a run log says about its run.
public enum RunState: Equatable, Sendable {
    case running
    case exited(Int32)
    /// The launcher is gone without writing an exit line (Vinum quit, or it was killed).
    case endedUnknown
    /// An older log without a pid and without an exit line: there is no way to tell.
    case unknown
}

extension RunLog {
    /// Whether this run is still going, read from the log's footer and header.
    public func state() -> RunState {
        if let status = exitStatus() { return .exited(status) }
        guard let fields = RecentProgram.header(of: url), let process = RunLogHeader.process(from: fields) else {
            return .unknown
        }
        return ProcessCheck.isAlive(pid: process.pid, start: process.start) ? .running : .endedUnknown
    }

    /// The bottle's runs that are still going. Only the newest `recent` logs are checked:
    /// an older run that is still alive is very unlikely, and this keeps polling cheap.
    public static func live(in bottle: Bottle, recent: Int = 20) -> [RunLog] {
        list(for: bottle).prefix(recent).filter { $0.state() == .running }
    }
}

/// Detects a bottle's wineserver without starting any Wine process.
///
/// Wine keeps each prefix's server in `/tmp/.wine-<uid>/server-<dev>-<inode>/`, named after the
/// prefix folder's device and inode (in hex), and the running server holds a write lock on the
/// `lock` file there. The folder can outlive the server; the lock cannot.
public enum WineServerProbe {
    public static func serverFolder(for prefix: URL) -> URL? {
        var info = stat()
        guard stat(prefix.path, &info) == 0 else { return nil }
        let name = "server-\(String(UInt64(info.st_dev), radix: 16))-\(String(info.st_ino, radix: 16))"
        return URL(fileURLWithPath: "/tmp/.wine-\(getuid())", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    /// True while a wineserver is running for the prefix. It also covers programs started
    /// outside Vinum, and stays true for a few seconds after the last program exits.
    public static func isRunning(prefix: URL) -> Bool {
        guard let folder = serverFolder(for: prefix) else { return false }
        let fd = open(folder.appendingPathComponent("lock").path, O_RDONLY)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        lock.l_start = 0
        lock.l_len = 0
        guard fcntl(fd, F_GETLK, &lock) == 0 else { return false }
        return lock.l_type != Int16(F_UNLCK)
    }
}
