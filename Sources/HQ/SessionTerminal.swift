import AppKit
import HQKit
import Synchronization

/// Keys HQ types into a session's terminal reach that session's Claude only (T-979): Claude's own record of the card's
/// pid names the card's session or, with no record, no other open card claims that terminal or pid. Otherwise HQ types
/// nothing, says so and offers the terminal.
extension AppModel {
    /// A test copy's Claude records: the session each pid runs.
    static var claudeSessionsInTest: [Int32: String] = [:]

    /// The terminal a card would type into, and the other open card that claims it, if any.
    struct SessionTerminal: Sendable {
        let session: SessionItem.ID
        let pid: Int32?
        let tty: String
        let claimedBy: SessionItem.ID?

        /// `runs`: the session Claude's record of the pid names, nil without one.
        nonisolated func isTheirs(_ runs: String?) -> Bool {
            runs.map { $0 == session } ?? (claimedBy == nil)
        }
    }

    func terminal(of item: SessionItem) -> SessionTerminal? {
        guard let tty = item.tty else { return nil }
        let other = sessions.first { other in
            other.id != item.id && other.isRunning && other.closedAt == nil && (other.tty == tty || (item.pid != nil && other.pid == item.pid))
        }
        return SessionTerminal(session: item.id, pid: item.pid, tty: tty, claimedBy: other?.id)
    }

    /// Runs `type` once the Claude on the card's terminal is known to run its session; a card with no terminal runs it at once.
    func whenTheirs(_ item: SessionItem, quietly: Bool = false, _ type: @escaping @MainActor () -> Void) {
        guard let terminal = terminal(of: item) else { return type() }
        if Store.isOverridden {
            let runs = terminal.pid.flatMap { Self.claudeSessionsInTest[$0] }
            return terminal.isTheirs(runs) ? type() : notTheirs(terminal, runs: runs, quietly: quietly)
        }
        let directory = TurnWatch.directory
        Task {
            let runs = await Task.detached(priority: .userInitiated) {
                terminal.pid.flatMap { ClaudeSessionFile.sessionID(directory.appending(path: "\($0).json").path) }
            }.value
            if terminal.isTheirs(runs) { type() } else { notTheirs(terminal, runs: runs, quietly: quietly) }
        }
    }

    private func notTheirs(_ terminal: SessionTerminal, runs: String?, quietly: Bool) {
        let other = runs ?? terminal.claimedBy
        let name = session(terminal.session)?.name ?? String(terminal.session.prefix(8))
        AppLog.write("\(terminal.session.prefix(8)) \(name): typed nothing in \(terminal.tty), "
                     + (runs.map { "its Claude runs \($0.prefix(8))" } ?? "\(terminal.claimedBy?.prefix(8) ?? "?") claims it too"), to: "clicks.log")
        if Store.isOverridden { return ghosttyLog.append("not its terminal \(terminal.session) on \(terminal.tty)") }
        guard !quietly else { return }
        let runner = other.flatMap { session($0)?.name }.map { "“\($0)”" } ?? "another session"
        offerFocus(terminal.session, title: "“\(name)” doesn't run in its terminal",
                   detail: "The Claude on that terminal runs \(runner), so HQ typed nothing there. Focus shows that terminal.")
    }

    /// An alert that types nothing: Focus opens the session's terminal, if the user wants it.
    func offerFocus(_ id: SessionItem.ID, title: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "Focus")
        alert.addButton(withTitle: "Cancel")
        let finish = { [weak self] (response: NSApplication.ModalResponse) in
            if response == .alertFirstButtonReturn { self?.open(id) }
        }
        if let window = window.map({ $0.attachedSheet ?? $0 }) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// Why `hq` types nothing into the session's terminal, or nil when its Claude runs it: the same rule, from the records
    /// `ClaudeRecords.prepare` read on the socket's thread. `action`: what the caller can do there itself, "close it".
    func terminalRefusal(_ item: SessionItem, action: String) -> String? {
        guard let terminal = terminal(of: item) else { return nil }
        let runs = terminal.pid.flatMap { Store.isOverridden ? Self.claudeSessionsInTest[$0] : ClaudeRecords.session(of: $0) }
        guard !terminal.isTheirs(runs) else { return nil }
        let runner = (runs ?? terminal.claimedBy).flatMap { session($0)?.name }.map { "“\($0)”" } ?? "another session"
        let tty = terminal.tty.hasPrefix("/dev/") ? String(terminal.tty.dropFirst(5)) : terminal.tty
        return "“\(item.name)” doesn't run in its terminal: \(tty) runs \(runner); HQ typed nothing. Focus it to \(action) yourself."
    }

    /// A hook event whose pid another open session runs: it takes neither the pid nor the terminal (T-979).
    func pidHolder(_ pid: Int32, besides id: SessionItem.ID, continuing replaced: SessionItem?) -> SessionItem? {
        sessions.first { $0.id != id && $0.id != replaced?.id && $0.pid == pid && $0.isRunning && $0.closedAt == nil }
    }
}

/// `hq` and the terminal check (T-979): Claude's records, read on the socket's thread before a command that types into a
/// session runs on the main actor, which then reads them from memory only.
nonisolated enum ClaudeRecords {
    /// The records, kept while a command that read them runs.
    private static let read = Mutex<(holds: Int, records: [Int32: String])>((0, [:]))

    /// The session each running Claude says it runs, for the commands that type into one. Returns what lets them go.
    static func prepare(_ request: Data) -> (@Sendable () -> Void)? {
        guard (ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty,
              let object = try? JSONSerialization.jsonObject(with: request) as? [String: Any],
              let name = object["command"] as? String else { return nil }
        let args = object["args"] as? [String: String] ?? [:]
        guard ["session close", "session clear"].contains(name) || (name == "session edit" && args["name"] != nil) else { return nil }
        let directory = URL.homeDirectory.appending(path: ".claude/sessions", directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let records = files.compactMap { file -> (Int32, String)? in
            guard file.hasSuffix(".json"), let pid = Int32(file.dropLast(5)),
                  let id = ClaudeSessionFile.sessionID(directory.appending(path: file).path) else { return nil }
            return (pid, id)
        }
        read.withLock {
            $0.holds += 1
            $0.records.merge(records, uniquingKeysWith: { _, new in new })
        }
        return {
            read.withLock {
                $0.holds -= 1
                if $0.holds == 0 { $0.records = [:] }
            }
        }
    }

    static func session(of pid: Int32) -> String? { read.withLock { $0.records[pid] } }
}
