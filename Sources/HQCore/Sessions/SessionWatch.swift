import AppKit
import HQFiles
import HQKit

extension AppModel {
    // MARK: Processes

    /// Ends a session when its Claude exits, even without a SessionEnd.
    func watch(_ pid: Int32) {
        guard runtime.exitWatchers[pid] == nil else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.processExited(pid) }
        }
        source.resume()
        runtime.exitWatchers[pid] = source
        if !ClaudeProcess.isRunningClaude(pid) { processExited(pid) }
    }

    func processExited(_ pid: Int32) {
        runtime.exitWatchers.removeValue(forKey: pid)?.cancel()
        let closing = runtime.closingTerminals.removeValue(forKey: pid)
        if let closing { closeTerminal(closing) }
        // Restart Session: the card keeps its place, its terminal gets `claude --resume` (T-454).
        let restart = runtime.sessionRestarts.removeValue(forKey: pid)
        let now = Date.now
        for var item in sessions where item.pid == pid {
            runtime.ended(item.id)
            item.live.end(now)
            item.pid = nil
            if item.closedAt == nil, restart?.id != item.id {
                item.closedAt = now
                if closing == nil { endedAtLaunch(item.id) }
            }
            put(item)
            if restart?.id != item.id { _ = forgetIfEmpty(item.id) }
        }
        if let restart { resumeAfterRestart(restart.id, tty: restart.tty) }
    }

    /// Ended sessions with nothing in them, as Claude's daemon left them before HQ forgot those: once the tasks are read,
    /// since a task linked to a session keeps it.
    func forgetEmptySessions() {
        for item in sessions where item.closedAt != nil { _ = forgetIfEmpty(item.id) }
    }

    /// A /rename writes only the transcript: while the session runs, HQ reads on in it a moment after the file changes.
    func watchTitle(of item: SessionItem) {
        guard item.isRunning, let path = item.transcriptPath else {
            runtime.titleWatchers.removeValue(forKey: item.id)?.cancel()
            return
        }
        guard runtime.titleWatchers[item.id] == nil else { return }
        let descriptor = Darwin.open(path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend], queue: .main)
        let id = item.id
        source.setEventHandler { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.transcriptChanged(id) }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        runtime.titleWatchers[id] = source
    }

    /// The time between two reads of a transcript while Claude writes: shorter in the self-test.
    static var transcriptReadGap: TimeInterval = 1

    /// At most one read every `transcriptReadGap` while Claude writes.
    private func transcriptChanged(_ id: String) {
        guard runtime.titleReads.insert(id).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.transcriptReadGap) { [weak self] in
            guard let self else { return }
            runtime.titleReads.remove(id)
            guard let item = session(id), item.isRunning, let path = item.transcriptPath else {
                runtime.titleWatchers.removeValue(forKey: id)?.cancel()
                return
            }
            // Esc or Ctrl+C in the terminal: no Stop comes, the transcript says so.
            readSessionFiles(id, transcript: path, interrupt: true)
        }
    }

    /// At launch: sessions whose Claude still runs are watched, the others have ended.
    func reviveSessions() {
        // Sessions from before the grid had an order take one by age.
        if sessions.contains(where: { $0.order == 0 }) {
            for (index, item) in sessions.sorted(by: { $0.started < $1.started }).enumerated() where item.order == 0 {
                var placed = item
                placed.order = Double(index + 1)
                put(placed)
            }
        }
        // Open on the grid when HQ quit, its Claude gone now: Closed Sessions offers to reopen them (T-505).
        var gone: [SessionItem.ID] = []
        runtime.openAtLaunch = (Set(sessions.filter { $0.isRunning && $0.closedAt == nil }.map(\.id)), .now.addingTimeInterval(Self.launchSettle))
        for var item in sessions where item.isRunning {
            if let pid = item.pid, ClaudeProcess.isRunningClaude(pid) {
                watch(pid)
                watchTitle(of: item)
            } else if neverReported(item) {
                // HQ started it and its Claude never reported: nothing to resume. One just started may still report.
                if item.started < .now.addingTimeInterval(-60) { forget(item.id) }
            } else if item.pid != nil || item.status.state != .idle {
                if item.closedAt == nil { gone.append(item.id) }
                item.live.end(item.status.lastActivity)
                item.pid = nil
                item.closedAt = item.closedAt ?? item.status.lastActivity
                put(item)
            }
        }
        offerReopen(gone)
        TurnWatch.update(self)
    }
}
