import AppKit
import HQKit

/// Sessions (PLAN.md §6): hook events move them, the store keeps them, Ghostty shows them.
extension AppModel {
    // MARK: Hook events

    /// What sessions did while HQ was off: the events `hq hook` kept (`HookSpool`), replayed in order with their times.
    func replayPendingHooks() {
        let url = Store.directory.appending(path: HookSpool.fileName)
        let taken = url.appendingPathExtension("replaying")
        try? FileManager.default.removeItem(at: taken)
        guard (try? FileManager.default.moveItem(at: url, to: taken)) != nil else { return }
        defer { try? FileManager.default.removeItem(at: taken) }
        guard let data = try? Data(contentsOf: taken) else { return } // io: ok HQ's own spool, once at launch
        for entry in HookSpool.replayable(HookSpool.entries(data)) {
            _ = AgentRouter.handle(AgentRequest(command: "hook", args: entry.args))
        }
    }

    /// One hook event from `hq hook`. Every event of every session lands here: keep it quick.
    func receive(_ event: HookEvent) {
        let now = event.at ?? Date.now
        lastHookEvent = now
        // A Claude that starts may run another Claude Code than the others (T-454).
        defer { if event.name == .sessionStart { checkClaudeVersions() } }
        let known = session(event.sessionID)
        if let known, event.isStale(for: known.status) { return receiveStale(event, into: known) }
        // claude --resume keeps the id it's given; a resume naming one HQ has never seen would lose its place (T-1231).
        if known == nil, event.name == .sessionStart, event.source == "resume" {
            AppLog.write("\(event.sessionID.prefix(8)): resumed under an id HQ has never seen", to: "sessions.log")
        }
        let replaced = known == nil ? continued(by: event) : nil
        var item = known ?? newItem(for: event, replacing: replaced, now: now)
        if let held = runtime.heldTools[item.id] { item.heldTool = held }
        let waited = item.status.needsYou
        item.live.apply(event, now: now)
        if let cwd = event.cwd, !cwd.isEmpty, cwd != item.cwd { item.cwd = cwd }
        let git = [.sessionStart, .stop].contains(event.name) || item.repo.isEmpty ? item.cwd : nil
        if let title = event.title { item.title = title }
        if item.firstPrompt == nil, let prompt = event.prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !prompt.isEmpty, !prompt.hasPrefix("/") {
            item.firstPrompt = prompt.components(separatedBy: .newlines).first
        }
        if let path = event.transcriptPath { item.transcriptPath = path }
        // A /rename writes the transcript only: read again on each prompt and Stop, with the repository, off the main thread.
        readSessionFiles(item.id, git: git, transcript: [.userPromptSubmit, .stop].contains(event.name) ? item.transcriptPath : nil)
        startReported(&item)
        if let pid = event.pid, let holder = pidHolder(pid, besides: item.id, continuing: replaced) {
            if runtime.pidClashes.insert(item.id).inserted {
                AppLog.write("\(item.id.prefix(8)) \(item.name): its event names pid \(pid), which \(holder.id.prefix(8)) \(holder.name) runs: it takes neither that pid nor its terminal", to: "sessions.log")
            }
        } else {
            if let pid = event.pid { item.pid = pid }
            if let tty = event.tty { item.tty = tty }
        }
        if let inGhostty = event.inGhostty { item.inGhostty = inGhostty }
        for url in event.pullRequests where !item.links.contains(url) { item.links.append(url) }
        if item.status.state == .ended {
            if item.closedAt == nil {
                item.closedAt = now
                endedAtLaunch(item.id)
            }
        } else if item.closedAt != nil {
            // Resumed, from HQ or from a terminal: back at the end of the grid, its team's card open (T-1231).
            item.closedAt = nil
            item.order = nextGridOrder
            showTeam(of: item.id)
        }
        // Done while its modal shows: nothing left unread.
        if event.name == .stop, item.status.unread, modal == .session(item.id), NSApp.isActive {
            item.status.unread = false
        }
        // A tool call in a session already working moves only its last activity, and its tool, shown nowhere until it asks
        // for a permission: kept aside, nothing to store or redraw (T-986).
        if let stored = session(item.id) {
            var same = item
            same.status.lastActivity = stored.status.lastActivity
            if stored.status.state == .working, item.status.state == .working { same.heldTool = stored.heldTool }
            if same == stored {
                runtime.activity[item.id] = now
                runtime.heldTools[item.id] = item.heldTool == stored.heldTool ? nil : item.heldTool
            } else {
                runtime.activity[item.id] = nil
                runtime.heldTools[item.id] = nil
                put(item)
            }
        } else {
            put(item)
        }
        if let replaced { carryTasks(from: replaced.id, to: item.id) }
        if !prompts.isEmpty { endPrompts(after: event, of: item) }
        if !answerNotes.isEmpty { clearAnswerNote(after: event) }
        if unheld[item.id] != nil, !item.status.needsYou { unheld[item.id] = nil }
        if runtime.queuedRenames[item.id] != nil, let stored = session(item.id) { typeQueuedRename(stored) }
        if item.status.state == .ended, forgetIfEmpty(item.id) { return }
        watchTitle(of: item)
        TurnWatch.update(self)
        if item.status.needsYou, !waited { sessionBlocked(item.id) }
        // The user answered it: its ping waits no more (T-893). Another session's message or a task's notice isn't them.
        if event.name == .userPromptSubmit, event.prompt.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") }) ?? true {
            readPings(of: item.id, by: "its next prompt")
        }
        // Done on the terminal the user looks at: read, once Ghostty says which it is, off the main thread.
        if event.name == .stop, item.status.unread, item.tty != nil, setup.ghosttyAllowed, world.ghosttyInFront() { checkFocusedTerminal() }
        if let published = event.artifact { capture(published, from: item, at: event.at ?? .now) }
        if !event.pullRequests.isEmpty { pollGitHubSoon() }
        // After put: a process that already exited ends the stored session.
        if let pid = event.pid, event.name != .sessionEnd { watch(pid) }
    }

    /// A replayed event older than what a live one already said: only what it adds, a PR or a published page.
    private func receiveStale(_ event: HookEvent, into stored: SessionItem) {
        var item = stored
        for url in event.pullRequests where !item.links.contains(url) { item.links.append(url) }
        put(item)
        if let published = event.artifact { capture(published, from: item, at: event.at ?? .now) }
        if !event.pullRequests.isEmpty { pollGitHubSoon() }
    }

    /// The session a new id continues after /clear: the latest one of the same process.
    private func continued(by event: HookEvent) -> SessionItem? {
        guard event.source == "clear", let pid = event.pid else { return nil }
        return sessions.filter { $0.pid == pid && $0.id != event.sessionID }.max { $0.status.since < $1.status.since }
    }

    /// A session HQ hasn't seen: at the end of the grid, with a face no open session shares. After /clear it takes the
    /// card of the session it continues: its place, face, name and PRs.
    private func newItem(for event: HookEvent, replacing replaced: SessionItem?, now: Date) -> SessionItem {
        // Its repository comes from `receive`, read off the main thread.
        var item = SessionItem(id: event.sessionID, live: SessionLive(status: SessionStatus(state: .idle, since: now)), cwd: event.cwd ?? "",
                               repo: "", branch: "", origin: nil, started: now, order: nextGridOrder)
        item.faceSalt = faceSalt(for: item.id)
        if let replaced {
            item.order = replaced.order
            item.faceID = replaced.faceID ?? replaced.id
            item.faceSalt = replaced.faceSalt
            item.customName = replaced.customName
            item.renamed = replaced.renamed
            item.title = replaced.title
            item.firstPrompt = replaced.firstPrompt
            item.links = replaced.links
            item.parent = replaced.parent
            item.role = replaced.role
        }
        return item
    }

    /// After /clear: the new id takes the old one's place on its tasks not done, and leads the sessions it started.
    private func carryTasks(from old: SessionItem.ID, to new: SessionItem.ID) {
        for var child in sessions where child.parent == old {
            child.parent = new
            put(child)
        }
        let ids = tasks(of: old).filter { $0.status != .done }.map(\.id)
        guard !ids.isEmpty else { return }
        editTasks("Link Session") { tasks in
            for id in ids {
                guard let linked = tasks[id]?.sessions else { continue }
                tasks[id]?.sessions = linked.contains(new) ? linked.filter { $0 != old } : linked.map { $0 == old ? new : $0 }
            }
        }
    }

    /// Tasks that list a session and the one continuing it after /clear keep the later one only (T-758). After each vault read.
    func repairContinuedSessions() {
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var repaired: [Int: [String]] = [:]
        for task in tasks where task.sessions.count > 1 {
            let kept = Set(Self.oneCardEach(task.sessions.compactMap { byID[$0] }).map(\.id))
            let sessions = task.sessions.filter { byID[$0] == nil || kept.contains($0) }
            if sessions != task.sessions { repaired[task.id] = sessions }
        }
        guard !repaired.isEmpty else { return }
        editTasks("Link Session", undoable: false) { tasks in
            for (id, sessions) in repaired { tasks[id]?.sessions = sessions }
        }
        AppLog.write("\(repaired.count) tasks listed a session and the one continuing it after /clear: kept the later one "
                     + "(\(repaired.keys.sorted().map { "T-\($0)" }.joined(separator: ", ")))", to: "sessions.log")
    }
}
