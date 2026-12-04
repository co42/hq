import AppKit
import HQKit

extension AppModel {
    // MARK: Ghostty

    /// The terminal a closed session ran in, once its shell is back at the prompt.
    func closeTerminal(_ tty: String) {
        perform(.close(tty: tty))
    }

    /// Double-click, Return, Open in Ghostty: its terminal forward, or a resume.
    func open(_ id: SessionItem.ID) {
        guard let item = session(id) else { return }
        markSessionSeen(id)
        guard item.isRunning else {
            resume(id)
            return
        }
        // Not in a terminal HQ knows, or not found in Ghostty: its modal says where it runs. Nothing starts.
        guard let tty = item.tty else { return open(.session(id)) }
        // A background session has no terminal of its own: the Ghostty tab that shows it comes forward, the only one titled
        // with its name that runs Claude (Claude's agent view titles it so), whichever session owns that tab. HQ never
        // opens one: without such a tab, its modal says where it runs.
        perform(.focus(session: id, name: item.name, pid: item.pid, tty: tty, background: backgroundHandles[id]), of: item) { [weak self] outcome in
            guard let self, case .reached(let reached) = outcome else { return }
            switch reached {
            case .terminal: setInGhostty(id, true)
            case .shown(let handle, _):
                backgroundHandles[id] = handle
                setInGhostty(id, false)
            case .background(let handle):
                backgroundHandles[id] = handle
                fallthrough
            case .nowhere:
                setInGhostty(id, false)
                if modal != .session(id) { open(.session(id)) }
            }
        }
    }

    /// A click on a face: a running session comes forward in Ghostty, even with a prompt HQ holds (its state capsule
    /// answers); an ended one asks before it resumes.
    func openFace(_ id: SessionItem.ID) {
        guard let item = session(id) else { return }
        guard !item.isRunning else { return open(id) }
        if Store.isOverridden {
            world.record("ask resume \(id)")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Resume “\(item.name)”?"
        alert.informativeText = "It ended \(Elapsed.short(from: item.status.since, to: .now)) ago. Resume opens a Ghostty tab running claude --resume in \(item.cwd)."
        alert.addButton(withTitle: "Resume")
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

    /// Done and new until the user looks: opening it or its modal, or watching its terminal.
    // MARK: The terminal the user looks at

    /// While Ghostty is in front, the terminal the user looks at, every few seconds: a done session on it is read (DESIGN.md §11).
    /// Only with the Automation grant, and only while a done session waits unread on a terminal.
    func watchGhosttyFocus() {
        guard !Store.isOverridden, activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let ghostty = app?.bundleIdentifier == Ghostty.bundleID
            MainActor.assumeIsolated { self?.ghosttyInFront(ghostty) }
        }
    }

    private func ghosttyInFront(_ front: Bool) {
        focusTimer?.invalidate()
        focusTimer = nil
        guard front, setup.ghosttyAllowed else { return }
        checkFocusedTerminal()
        let timer = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFocusedTerminal() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        focusTimer = timer
    }

    func checkFocusedTerminal() {
        guard !focusChecking, terminalLookMatters else { return }
        focusChecking = true
        Task { [weak self] in
            let tty = await Task.detached { try? Ghostty.focusedTTY() }.value
            self?.focusChecking = false
            if let tty { self?.lookedAt(tty: tty) }
        }
    }

    /// A look at a terminal would change something: a card blinks, a done session waits unread, or a session has unread pings.
    var terminalLookMatters: Bool {
        sessions.contains { $0.tty != nil && (blinks($0) || $0.status.isNew || !unreadPings(of: $0.id).isEmpty) }
    }

    /// The user looks at the terminal on `tty`: its card stops blinking, a done session there is read and so are its pings (T-697).
    /// One waiting for an answer stays orange.
    func lookedAt(tty: String) {
        for session in sessions where session.tty == tty {
            acknowledge(session.id)
            if session.status.isNew { markSessionSeen(session.id) }
            for ping in unreadPings(of: session.id) { markRead(ping.id, by: "a look at its terminal") }
        }
    }

    /// A card blinks while its session needs the user or pinged them, until the user clicks it, opens it or looks at its terminal.
    func blinks(_ session: SessionItem) -> Bool {
        guard session.isRunning else { return false }
        guard let since = session.status.needsYou ? session.status.since : session.ping?.at else { return false }
        return (seen["blink:\(session.id)"] ?? .distantPast) < since
    }

    /// The user saw the card: it stops blinking until the session's next state.
    func acknowledge(_ id: SessionItem.ID) {
        guard let item = session(id), blinks(item) else { return }
        seen["blink:\(id)"] = .now
    }

    func markSessionSeen(_ id: SessionItem.ID) {
        acknowledge(id)
        guard var item = session(id), item.status.unread else { return }
        item.status.unread = false
        put(item)
    }
}
