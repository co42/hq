import AppKit
import HQKit

extension AppModel {
    /// Close Session: /exit in its terminal, Escape first while it works, then the terminal closes once Claude has quit.
    /// One that waits on the user gets no keys: Return could answer its prompt, so HQ asks them to answer it first. One
    /// with background tasks running asks first, since quitting stops them; `force` closes it anyway (T-830). A
    /// background session is stopped (`claude stop`), its conversation kept; one HQ can reach neither way opens its modal,
    /// which says so. A card whose Claude isn't running closes at once.
    func closeSession(_ id: String, quietly: Bool = false, force: Bool = false) {
        guard let item = session(id) else { return }
        guard item.isRunning, !neverReported(item) else { return closeCard(id) }
        let known = backgroundHandles[id]
        let tty = item.tty
        if known == nil, tty != nil, case .waiting = item.status.state { return askToAnswerFirst(item) }
        if known == nil, tty != nil, !force, !quietly, let running = runningBackgroundTasks(id) {
            return askToStopBackground(item, running: running, restart: false)
        }
        if known == nil {
            whenTheirs(item, quietly: quietly) { [weak self] in if let now = self?.session(item.id) { self?.typeExit(now, quietly: quietly, force: force) } }
        } else {
            typeExit(item, quietly: quietly, force: force)
        }
    }

    /// Close Session's keys, or `claude stop` for a background session.
    private func typeExit(_ item: SessionItem, quietly: Bool, force: Bool) {
        let id = item.id, known = backgroundHandles[id], tty = item.tty
        let interrupting = item.status.state == .working || item.status.state == .compacting
        keptRunning.remove(id)
        if known == nil, let pid = item.pid, let tty { expectExit(pid, closing: tty) }
        if Store.isOverridden {
            ghosttyLog.append(known.map { "claude stop \($0)" } ?? "\(interrupting ? "escape, then " : "")clear the input, then type /exit in \(tty ?? "no terminal")")
            if known == nil, let pid = item.pid, let tty { afterExit(id, pid: pid, tty: tty, force: force, quietly: quietly) }
            return
        }
        Task {
            let result = await Task.detached { () -> Result<Closed, Ghostty.Failure> in
                do throws(Ghostty.Failure) {
                    if known == nil, let tty, try Ghostty.type("/exit", tty: tty, interrupting: interrupting, clearing: true) { return .success(.exited) }
                    guard let handle = known ?? Self.backgroundHandle(of: id, pid: item.pid) else { return .success(.unreachable) }
                    return .success(Self.claude(item.pid, ["stop", handle]) == nil ? .unreachable : .stopped(handle))
                } catch {
                    return .failure(error)
                }
            }.value
            AppLog.write("close \(item.name) on \(tty ?? "no terminal"): \(result)", to: "clicks.log")
            if (try? result.get()) != .exited, let pid = item.pid { closingTerminals.removeValue(forKey: pid) }
            ghostty {
                switch try result.get() {
                case .exited: if let pid = item.pid, let tty { self.afterExit(id, pid: pid, tty: tty, force: force, quietly: quietly) }
                case .stopped(let handle): self.backgroundHandles[id] = handle
                // From hq (quietly), nothing opens in front of the user: the log says it.
                case .unreachable: if !quietly, self.modal != .session(id) { self.open(.session(id)) }
                }
            }
        }
    }

    private enum Closed: Equatable, Sendable { case exited, stopped(String), unreachable }

    /// How long a closed session's terminal waits for its Claude to quit before it stays open for good.
    static var exitWait: Duration = .seconds(15)

    /// Its terminal closes once Claude quits, if it quits soon: a /exit that didn't take never closes the terminal later.
    private func expectExit(_ pid: Int32, closing tty: String) {
        closingTerminals[pid] = tty
        Task { [weak self] in
            try? await Task.sleep(for: Self.exitWait)
            if self?.closingTerminals[pid] == tty { self?.closingTerminals[pid] = nil }
        }
    }

    /// A session waiting on the user: Return could answer its prompt, so nothing is typed; its terminal, if they want it.
    private func askToAnswerFirst(_ item: SessionItem) {
        if Store.isOverridden { return ghosttyLog.append("ask answer first \(item.id)") }
        offerFocus(item.id, title: "“\(item.name)” waits on you",
                   detail: "\(item.reason ?? item.status.title). Closing it now would type into that prompt: answer it or press Esc in its terminal, then close it.")
    }

    // MARK: Background tasks (T-830)

    /// How long after /exit Claude has to quit before HQ takes it that Claude asks about its background work.
    static var quitWait: Duration = .seconds(3)
    /// How long after /exit a forced close waits for Claude's question before answering it.
    static var answerWait: Duration = .milliseconds(1500)
    /// Whether a pid still runs Claude; a test copy fakes it.
    static var claudeRuns: (Int32) -> Bool = { ClaudeProcess.isRunningClaude($0) }

    /// The background tasks a session's Claude runs, as its transcript says; nil for none.
    func runningBackgroundTasks(_ id: String) -> Int? {
        backgroundTasks[id].flatMap { $0 > 0 ? $0 : nil }
    }

    /// For an alert over several sessions: the ones with background tasks running, which `doing` ("closing") stops.
    func backgroundSentence(_ items: [SessionItem], _ doing: String) -> String {
        let busy = items.compactMap { item in runningBackgroundTasks(item.id).map { (item, $0) } }
        guard let (first, count) = busy.first else { return "" }
        if busy.count == 1 { return " “\(first.name)” has \(BackgroundTasks.phrase(count)) running: \(doing) stops \(count == 1 ? "it" : "them")." }
        return " \(busy.count) have background tasks running (\(busy.map { "“\($0.0.name)”" }.formatted(.list(type: .and)))): \(doing) stops them."
    }

    /// After /exit, while Claude would ask before stopping its background work ("1. Exit and stop tasks · 2. Stay"):
    /// forced, "1" answers it; else a Claude still running a moment later asked what the count missed, and the user
    /// decides; from hq, Esc keeps it running and the command says to add --force.
    func afterExit(_ id: String, pid: Int32, tty: String, force: Bool, quietly: Bool, restart: Bool = false) {
        Task { [weak self] in
            try? await Task.sleep(for: force ? Self.answerWait : Self.quitWait)
            guard let self, let item = session(id), item.pid == pid, Self.claudeRuns(pid) else { return }
            AppLog.write("\(id.prefix(8)) \(item.name): still running after /exit\(force ? ", answering 1" : quietly ? ", Esc" : ", asking")", to: "sessions.log")
            if force { return press(.text("1"), tty: tty) }
            if quietly {
                keptRunning.insert(id)
                closingTerminals[pid] = nil
                return press(.escape, tty: tty)
            }
            askToStopBackground(item, running: nil, restart: restart)
        }
    }

    /// Asks before stopping a session's background work: with its count before any key, or once its Claude asked
    /// (`running` nil), when the answer goes to Claude's question.
    func askToStopBackground(_ item: SessionItem, running: Int?, restart: Bool) {
        let id = item.id
        let verb = restart ? "Restart" : "Close"
        let yes = { [weak self] in
            guard let self else { return }
            if running == nil { return answerBackgroundQuestion(id, stop: true, restart: restart) }
            if restart { restartSession(id, force: true) } else { closeSession(id, force: true) }
        }
        let no = { [weak self] in if running == nil { self?.answerBackgroundQuestion(id, stop: false, restart: restart) } }
        if Store.isOverridden {
            return ghosttyLog.append("ask \(verb.lowercased()) anyway \(id): \(running.map(BackgroundTasks.phrase) ?? "still running")")
        }
        let alert = NSAlert()
        alert.messageText = running.map { "“\(item.name)” has \(BackgroundTasks.phrase($0)) running. \(verb) anyway?" }
            ?? "“\(item.name)” is still running background work. \(verb) anyway?"
        let quits = restart ? "Its Claude stops them as it quits, then resumes its conversation." : "Its Claude stops them as it quits; its conversation stays, to resume."
        alert.informativeText = running == nil
            ? "Its Claude didn't quit: it asks before stopping its background work. \(verb) Anyway stops it; Cancel leaves it running."
            : quits
        alert.addButton(withTitle: "\(verb) Anyway")
        alert.addButton(withTitle: "Cancel")
        let finish = { (response: NSApplication.ModalResponse) in response == .alertFirstButtonReturn ? yes() : no() }
        if let window = window.map({ $0.attachedSheet ?? $0 }) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// The answer to Claude's question about its background work: "1" stops it and quits, Esc stays.
    func answerBackgroundQuestion(_ id: String, stop: Bool, restart: Bool) {
        guard let item = session(id), item.pid != nil, item.tty != nil else { return }
        whenTheirs(item) { [weak self] in self?.typeAnswer(id, stop: stop, restart: restart) }
    }

    private func typeAnswer(_ id: String, stop: Bool, restart: Bool) {
        guard var item = session(id), let pid = item.pid, let tty = item.tty else { return }
        if stop, restart {
            sessionRestarts[pid] = (id, tty)
            item.restarting = true
            put(item)
        } else if stop {
            expectExit(pid, closing: tty)
        } else if restart {
            sessionRestarts[pid] = nil
            item.restarting = false
            put(item)
        } else {
            closingTerminals[pid] = nil
        }
        press(stop ? .text("1") : .escape, tty: tty)
    }

    /// A key in a session's terminal, without Return.
    private func press(_ key: Ghostty.Key, tty: String) {
        let name = switch key { case .text(let text): text; case .escape: "escape" }
        if Store.isOverridden { return ghosttyLog.append("press \(name) in \(tty)") }
        Task {
            let result = await Task.detached { () -> Result<Bool, Ghostty.Failure> in
                do throws(Ghostty.Failure) { return .success(try Ghostty.press(key, tty: tty)) } catch { return .failure(error) }
            }.value
            AppLog.write("press \(name) in \(tty): \(result)", to: "clicks.log")
            ghostty { _ = try result.get() }
        }
    }

    /// A card whose Claude isn't running: one that never reported has nothing to resume and goes; an ended one leaves the grid.
    private func closeCard(_ id: SessionItem.ID) {
        guard var item = session(id), item.closedAt == nil else { return }
        if neverReported(item) { return forget(id) }
        var live = item.live
        live.end(.now)
        item.live = live
        item.pid = nil
        item.closedAt = .now
        put(item)
        _ = forgetIfEmpty(id)
    }

    /// A card HQ started whose Claude never sent an event: no process, no transcript.
    func neverReported(_ item: SessionItem) -> Bool {
        item.pid == nil && item.transcriptPath == nil
    }

    /// Where a click on a running session took it: its terminal, the tab that shows a background session, its modal for a
    /// background session no tab shows, or its modal for one HQ can't reach.
    enum Reached: Equatable, Sendable { case terminal, shown(handle: String, tty: String), background(handle: String), nowhere }

    /// A session's handle when it runs in the background, from `claude agents`: off the main thread.
    nonisolated static func backgroundHandle(of id: String, pid: Int32?) -> String? {
        claude(pid, ["agents", "--json"]).flatMap { BackgroundSession.handle(of: id, agents: $0) }
    }

    /// A running session Ghostty doesn't have: whether it runs in the background, for its modal.
    func learnBackground(_ id: SessionItem.ID) {
        guard let item = session(id), item.isRunning, !item.inGhostty, backgroundHandles[id] == nil, !Store.isOverridden else { return }
        Task {
            if let handle = await Task.detached(operation: { Self.backgroundHandle(of: id, pid: item.pid) }).value { backgroundHandles[id] = handle }
        }
    }

    /// What `claude` printed, run as the session's own Claude (else the one on the user's path); nil when it failed.
    nonisolated private static func claude(_ pid: Int32?, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pid.flatMap(ClaudeProcess.path(of:)) ?? URL.homeDirectory.appending(path: ".local/bin/claude").path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}
