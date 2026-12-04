import AppKit
import HQKit

extension AppModel {
    // MARK: Processes

    /// Ends a session when its Claude exits, even without a SessionEnd.
    func watch(_ pid: Int32) {
        guard exitWatchers[pid] == nil else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.processExited(pid) }
        }
        source.resume()
        exitWatchers[pid] = source
        if !ClaudeProcess.isRunningClaude(pid) { processExited(pid) }
    }

    func processExited(_ pid: Int32) {
        exitWatchers.removeValue(forKey: pid)?.cancel()
        let closing = closingTerminals.removeValue(forKey: pid)
        if let closing { closeTerminal(closing) }
        // Restart Session: the card keeps its place, its terminal gets `claude --resume` (T-454).
        let restart = sessionRestarts.removeValue(forKey: pid)
        let now = Date.now
        for var item in sessions where item.pid == pid {
            titleWatchers.removeValue(forKey: item.id)?.cancel()
            backgroundHandles.removeValue(forKey: item.id)
            backgroundTasks.removeValue(forKey: item.id)
            keptRunning.remove(item.id)
            if let path = item.transcriptPath { SessionFiles.endBackgroundTasks(path) }
            var live = item.live
            live.end(now)
            item.live = live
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

    /// A /rename writes only the transcript: while the session runs, HQ reads its title a moment after the file changes.
    func watchTitle(of item: SessionItem) {
        guard item.isRunning, let path = item.transcriptPath else {
            titleWatchers.removeValue(forKey: item.id)?.cancel()
            return
        }
        guard titleWatchers[item.id] == nil else { return }
        let descriptor = Darwin.open(path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend], queue: .main)
        let id = item.id
        source.setEventHandler { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.transcriptChanged(id) }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        titleWatchers[id] = source
    }

    /// Claude's title, and a /rename: a new /rename names the session, over a name HQ gave it or the user's earlier one.
    @discardableResult
    static func applyTitles(_ titles: TranscriptTitle.Titles, to item: inout SessionItem) -> Bool {
        var changed = false
        if let claude = titles.claude, claude != item.title {
            item.title = claude
            changed = true
        }
        if let renamed = titles.renamed, renamed != item.renamed {
            item.renamed = renamed
            item.customName = renamed
            changed = true
        }
        return changed
    }

    /// At launch: a /rename too far back for the end of a running session's transcript still names it; its last reply says
    /// its model, effort and context; the whole of it, its background tasks.
    func adoptRenames() {
        let paths = sessions.filter(\.isRunning).compactMap { item in item.transcriptPath.map { (item.id, $0) } }
        guard !paths.isEmpty else { return }
        Task.detached(priority: .utility) {
            let found = paths.map { id, path in (id, TranscriptTitle.lastRename(path), ClaudeModel.usage(path), SessionFiles.backgroundTasks(path)) }
            await MainActor.run { [weak self] in
                guard let self else { return }
                for (id, renamed, usage, running) in found {
                    backgroundTasks[id] = running
                    guard var item = self.session(id) else { continue }
                    let named = renamed.map { Self.applyTitles(.init(renamed: $0), to: &item) } ?? false
                    if Self.applyUsage(usage, to: &item) || named { self.put(item) }
                }
            }
        }
    }

    /// The model, effort and context its last reply shows (T-446, T-475).
    @discardableResult
    static func applyUsage(_ usage: ClaudeModel.Usage?, to item: inout SessionItem) -> Bool {
        guard let usage else { return false }
        let before = (item.model, item.effort, item.contextTokens)
        item.contextTokens = usage.contextTokens ?? item.contextTokens
        // HQ's own Model ▸ or Effort ▸ holds until a reply written after it.
        if let changed = item.runChangedAt {
            guard let at = usage.at, at > changed else { return before != (item.model, item.effort, item.contextTokens) }
            item.runChangedAt = nil
        }
        item.model = usage.model ?? item.model
        item.effort = usage.effort ?? item.effort
        return before != (item.model, item.effort, item.contextTokens)
    }

    /// The time between two reads of a transcript while Claude writes: shorter in the self-test.
    static var transcriptReadGap: TimeInterval = 1

    /// At most one read every `transcriptReadGap` while Claude writes.
    private func transcriptChanged(_ id: String) {
        guard titleReads.insert(id).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.transcriptReadGap) { [weak self] in
            guard let self else { return }
            titleReads.remove(id)
            guard let item = session(id), item.isRunning, let path = item.transcriptPath else {
                titleWatchers.removeValue(forKey: id)?.cancel()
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
        openAtLaunch = (Set(sessions.filter { $0.isRunning && $0.closedAt == nil }.map(\.id)), .now.addingTimeInterval(Self.launchSettle))
        for var item in sessions where item.isRunning {
            if let pid = item.pid, ClaudeProcess.isRunningClaude(pid) {
                watch(pid)
                watchTitle(of: item)
            } else if neverReported(item) {
                // HQ started it and its Claude never reported: nothing to resume. One just started may still report.
                if item.started < .now.addingTimeInterval(-60) { forget(item.id) }
            } else if item.pid != nil || item.status.state != .idle {
                if item.closedAt == nil { gone.append(item.id) }
                var live = item.live
                live.end(item.status.lastActivity)
                item.live = live
                item.pid = nil
                item.closedAt = item.closedAt ?? item.status.lastActivity
                put(item)
            }
        }
        offerReopen(gone)
        TurnWatch.update(self)
    }

    /// Saves a second after the last change: hook events come in bursts.
    func saveSessionsSoon() {
        guard sessionSave == nil else { return }
        sessionSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.saveSessionsNow()
        }
    }

    /// Off the main thread (T-683); `waitForSessionSave` waits for it.
    func saveSessionsNow() {
        sessionSave?.cancel()
        sessionSave = nil
        storage?.saveInBackground(sessions)
    }

    /// HQ quits, or a check reads the store: the session saves under way land first.
    func waitForSessionSave() {
        storage?.waitForSaves()
    }
}
