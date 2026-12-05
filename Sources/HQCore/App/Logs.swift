import Foundation
import HQKit

/// The launch's steps, once all are done, as one line in launch.log: `steps: main 32 ms 116M, store 84 ms 406M, …`,
/// each with the ms since the process started and the millions of main-thread instructions so far.
/// HQ_LAUNCH_LOG=1 also prints each as it happens, `launch <step> <seconds since 1970> <millions of instructions>`
/// (tools/launch.sh, tools/perf.sh).
enum LaunchLog {
    private static let enabled = ProcessInfo.processInfo.environment["HQ_LAUNCH_LOG"] == "1"
    /// When each step first happened, since the process started (a UI test reads them).
    private(set) static var times: [String: TimeInterval] = [:]
    /// Each step in order, for the line in launch.log.
    private static var steps: [String] = []
    /// The line written to launch.log, once.
    private(set) static var line: String?
    /// The steps the line waits for: the window, its tasks drawn, the vault read. Missing after 30 s, it goes without them.
    private static let last = ["window", "tasks", "loaded"]

    static func mark(_ step: String) {
        guard times[step] == nil else { return }
        let time = Date.now.timeIntervalSince(started)
        times[step] = time
        let work = ThreadWork.instructions() / 1_000_000
        steps.append("\(step) \(Int(time * 1000)) ms \(work)M")
        if steps.count == 1 {
            Task {
                try? await Task.sleep(for: .seconds(30))
                write()
            }
        }
        if last.allSatisfy({ times[$0] != nil }) { write() }
        guard enabled else { return }
        print("launch \(step) \(Date.now.timeIntervalSince1970) \(work)")
        fflush(stdout)
        // The window with its tasks shown, whichever came last: what tools/perf.sh budgets.
        if ["window", "tasks"].contains(step), let window = times["window"], let tasks = times["tasks"] {
            TestResults.metric("launch", max(window, tasks), "s")
            TestResults.metric("launch-work", Double(work), "M instructions")
        }
    }

    private static func write() {
        guard line == nil else { return }
        let text = "steps: " + steps.joined(separator: ", ")
        line = text
        AppLog.write(text, to: "launch.log")
    }

    /// When the process started, as the kernel has it.
    static let started: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return .now }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }()
}

/// Lines in ~/Library/Logs/HQ/<name>, to see afterwards what happened in the user's HQ. Never in a test run.
enum AppLog {
    /// Lines a check makes on purpose, by a part of their text: printed apart from the defects a run finds.
    static var expected: [String] = []
    /// The lines written to each log by a test run, those expected aside.
    static var written: [String: Int] = [:]

    static func write(_ line: String, to name: String) {
        // Test runs leave the user's logs alone: the line goes in their output.
        if Store.isOverridden, let index = expected.firstIndex(where: line.contains) {
            expected.remove(at: index)
            return print("  expected log \(name): \(line)")
        }
        guard !Store.isOverridden else {
            written[name, default: 0] += 1
            TestResults.log(name, line)
            return print("  log \(name): \(line)")
        }
        let file = folder.appending(path: name)
        let now = Date.now
        queue.async { record(line, at: now, in: file) }
    }

    /// ~/Library/Logs/HQ, where every log is.
    nonisolated static let folder = URL.libraryDirectory.appending(path: "Logs/HQ", directoryHint: .isDirectory)

    /// A log past this many bytes keeps its newest half (T-512: one line repeated filled 26 MB in a day).
    nonisolated static let cap = 1_000_000
    /// Each log's last line, and how many times it came again since it was written.
    nonisolated(unsafe) private static var last: [URL: (line: String, again: Int)] = [:]
    nonisolated private static let queue = DispatchQueue(label: "hq.logs", qos: .utility)

    /// Waits for the lines written so far: HQ quits.
    nonisolated static func flush() { queue.sync {} }

    /// One line in `file`, on the logs' queue: a line that repeats the one before is counted, and written once as
    /// "(the line above N more times)" when another comes.
    nonisolated static func record(_ line: String, at date: Date, in file: URL) {
        if last[file]?.line == line {
            last[file]?.again += 1
            return
        }
        var text = ""
        if let again = last[file]?.again, again > 0 { text += "\(date.formatted(.iso8601)) (the line above \(again) more time\(again == 1 ? "" : "s"))\n" }
        last[file] = (line, 0)
        text += "\(date.formatted(.iso8601)) \(line)\n"
        append(Data(text.utf8), to: file)
    }

    /// Appends to `file`; past `cap` it keeps its newest half, from a line's start.
    nonisolated static func append(_ entry: Data, to file: URL, cap: Int = AppLog.cap) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let handle = try? FileHandle(forUpdating: file) else {
            try? entry.write(to: file)
            return
        }
        defer { try? handle.close() }
        let size = Int((try? handle.seekToEnd()) ?? 0)
        try? handle.write(contentsOf: entry)
        guard size + entry.count > cap else { return }
        try? handle.seek(toOffset: UInt64(size + entry.count - cap / 2))
        guard var tail = try? handle.readToEnd() else { return }
        if let newline = tail.firstIndex(of: UInt8(ascii: "\n")) { tail = tail[(newline + 1)...] }
        try? Data("(older lines dropped: past \(cap / 1_000_000) MB)\n".utf8 + tail).write(to: file, options: .atomic)
    }
}
