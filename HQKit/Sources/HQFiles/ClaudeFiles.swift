import Darwin
import Foundation
import HQKit

// What HQ reads from Claude Code's own files and processes, on the disk and in the kernel; HQKit parses what they hold.
// Best effort, as the parsers: none of it is a contract (PLAN.md).

/// What the readers share.
enum ClaudeFile {
    /// The last `bytes` of a file as text; nil when it can't be opened.
    static func tail(_ path: String, bytes: Int) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(bytes) ? size - UInt64(bytes) : 0)
        return String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
    }

    /// A JSON file's top object; nil when it is missing or isn't one.
    static func object(_ path: String) -> [String: Any]? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}

/// Where a Claude Code process runs, read from the kernel (no `ps`).
public enum ClaudeProcess {
    public struct Info: Sendable, Equatable {
        public var pid: Int32
        public var tty: String?
        public var inGhostty: Bool
    }

    /// The Claude that runs this hook: `CLAUDE_PID`, else the nearest ancestor that is Claude.
    public static func current(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Info? {
        let pid = environment["CLAUDE_PID"].flatMap(Int32.init) ?? ancestors(of: getpid()).first(where: isClaude)
        guard let pid else { return nil }
        return Info(pid: pid, tty: tty(of: pid),
                    inGhostty: ancestors(of: pid).contains { path(of: $0)?.contains("/Ghostty.app/") == true })
    }

    /// True while `pid` is a running Claude: a pid that was reused by something else doesn't count.
    public static func isRunningClaude(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 && isClaude(pid)
    }

    /// Claude Code installs as `…/claude/versions/<version>`, or runs as `claude`.
    static func isClaude(_ pid: Int32) -> Bool {
        guard let path = path(of: pid) else { return false }
        return path.contains("/claude/versions/") || (path as NSString).lastPathComponent == "claude"
    }

    /// Parents up to launchd. Through sysctl, as `ps` does: it also reads root's processes,
    /// like the `login` between Ghostty and the shell.
    static func ancestors(of pid: Int32) -> [Int32] {
        var chain: [Int32] = []
        var current = pid
        while let parent = kernel(current)?.kp_eproc.e_ppid, parent > 1, chain.count < 32 {
            chain.append(parent)
            current = parent
        }
        return chain
    }

    /// True when a Claude runs on `tty`.
    public static func runsClaude(tty: String) -> Bool {
        pids(onTTY: tty).contains(where: isClaude)
    }

    /// The processes whose controlling terminal is `tty` ("/dev/ttys006").
    static func pids(onTTY tty: String) -> [Int32] {
        var device = stat()
        guard stat(tty, &device) == 0 else { return [] }
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, Int32(device.st_rdev)]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 8)
        size = processes.count * stride
        guard sysctl(&mib, 4, &processes, &size, nil, 0) == 0 else { return [] }
        return processes.prefix(size / stride).map(\.kp_proc.p_pid)
    }

    public static func path(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }

    static func tty(of pid: Int32) -> String? {
        guard let device = kernel(pid)?.kp_eproc.e_tdev, device != -1,
              let name = devname(device, mode_t(S_IFCHR)) else { return nil }
        return "/dev/" + String(cString: name)
    }

    private static func kernel(_ pid: Int32) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }
}


extension ClaudeVersion {
    /// The version a running Claude runs.
    public static func running(_ pid: Int32) -> String? {
        ClaudeProcess.path(of: pid).flatMap(inPath)
    }

    /// The version `claude` starts now: where its link points.
    public static func installed(link: String = NSHomeDirectory() + "/.local/bin/claude") -> String? {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else { return nil }
        return inPath(target)
    }
}

extension ClaudeModel {
    /// Claude Code's user settings, where its own model and effort are.
    public static var settingsPath: String {
        (ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude") + "/settings.json"
    }

    /// Claude Code's own model and effort, from its settings file.
    public static func defaults(settings path: String) -> (model: String?, effort: String?) {
        defaults(in: ClaudeFile.object(path))
    }

    /// What the last reply in the end of a transcript ran on, and the tokens its context holds.
    public static func usage(_ path: String, tail: Int = 262_144) -> Usage? {
        ClaudeFile.tail(path, bytes: tail).flatMap(usage(in:))
    }
}

extension ClaudeSessionFile {
    /// The session the Claude of this record runs now, or nil when the record is missing or says nothing.
    public static func sessionID(_ path: String) -> String? {
        sessionID(in: ClaudeFile.object(path))
    }

    /// What the Claude of `sessionID` says it does, and since when, from its record.
    public static func status(_ path: String, sessionID: String) -> (status: String, since: Date)? {
        status(in: ClaudeFile.object(path), sessionID: sessionID)
    }
}

extension BackgroundTasks {
    /// Reads what the transcript gained since the last read; a file that shrank is read again from its start.
    public mutating func read(path: String) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        guard let from = next(size: size) else { return }
        try? handle.seek(toOffset: from)
        guard let data = try? handle.read(upToCount: Int(size - from)) else { return }
        take(data)
    }
}

extension TranscriptInterrupt {
    /// When the user stopped the last turn, from the end of the transcript.
    public static func read(_ path: String, tail: Int = 32_768) -> Date? {
        ClaudeFile.tail(path, bytes: tail).flatMap(read(in:))
    }
}

extension TranscriptTitle {
    /// The titles in the end of the transcript.
    public static func read(_ path: String, tail: Int = 65_536) -> Titles {
        ClaudeFile.tail(path, bytes: tail).map(read(in:)) ?? Titles()
    }

    /// The last /rename anywhere in the transcript, however long ago.
    public static func lastRename(_ path: String) -> String? {
        (try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped)).flatMap(lastRename(in:))
    }
}

extension PublishedArtifact {
    /// The page's own title, read from its file's first 64 KB.
    public static func title(ofPage path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: (path as NSString).expandingTildeInPath) else { return nil }
        defer { try? handle.close() }
        return title(inPage: String(decoding: (try? handle.read(upToCount: 65_536)) ?? Data(), as: UTF8.self))
    }
}
