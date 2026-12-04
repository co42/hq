import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// What the UI test judged through a window with no event, focus or pixel in it (T-1048): menus built offscreen, the
/// model's state, an AppKit view in a window never shown.
extension SelfTest {
    static func pageModelChecks(_ model: AppModel) async {
        model.closeModal()
        await sessionStartChecks(model)
        await sessionRestartChecks(model)
        await waitingChecks(model)
        await menuBarModelChecks(model)
        await modalStackChecks(model)
        glowChecks()
        await teamMenuChecks(model)
        await clearedDropChecks(model)
        await firstFieldChecks()
        chipSelectionChecks(model)
        answerLineChecks()
        await archiveAllDoneChecks(model)
    }

    /// A session HQ opened a tab for whose Claude doesn't report (T-507): Didn't start, drawn like Failed, with Start Again
    /// and Close; Not reporting when Claude runs on its terminal without HQ's hooks. A hook clears either.
    private static func sessionStartChecks(_ model: AppModel) async {
        let deadline = AppModel.startDeadline, runs = RecordedWorld.claudeRunsOnTTY, selected = model.selectedSession
        AppModel.startDeadline = 0.3
        defer {
            AppModel.startDeadline = deadline
            RecordedWorld.claudeRunsOnTTY = runs
            model.selectedSession = selected
        }
        func menu(_ id: String) -> [String] {
            model.session(id).map { UITest.menu(SessionMenu(session: $0), model).items.map(\.title) } ?? []
        }
        func banner(_ id: String) -> String? { model.ghosttyLog.last { $0.hasPrefix("banner ") && $0.hasSuffix("→ session:\(id)") } }

        // Started from HQ by the user: a banner (T-893: no row).
        RecordedWorld.claudeRunsOnTTY = false
        let tabs = { model.ghosttyLog.filter { $0.hasPrefix("new tab in /tmp: claude --session-id") }.count }
        let log = tabs()
        let id = model.startSession(named: "Never starts", in: "/tmp")
        await expect("a session whose Claude never reports turns to Didn't start, drawn like Failed",
                     model.session(id)?.startTrouble == .didntStart && model.session(id)?.stateWords == "Didn't start", "\(String(describing: model.session(id)?.startTrouble))")
        await expect("its menu has Start Again and Close Session", ["Start Again", "Close Session"].allSatisfy(menu(id).contains), menu(id).joined(separator: ", "))
        await expect("the user started it: a banner says it didn't start", banner(id)?.contains("Didn't start") == true, banner(id) ?? "none")
        await expect("hq says so", (model.session(id)?.agentJSON(model)["state"] as? String) == "Didn't start")
        model.selectedSession = id
        func barMenu() -> [String] {
            guard let menu = NSApp.mainMenu?.item(withTitle: "Session")?.submenu else { return [] }
            menu.update()
            return menu.items.map(\.title)
        }
        // Menu bar items are off in a test copy: the state they read is judged.
        await expect("the menu bar's Session menu has Start Again, on for it, and Close Session", barMenu().contains("Start Again")
                     && MenuState.shared.sessionCanStartAgain && MenuState.shared.sessionClosable, barMenu().joined(separator: ", "))
        model.selectedSession = nil
        let before = Set(model.sessions.map(\.id))
        if let session = model.session(id) {
            UITest.perform(UITest.menu(SessionMenu(session: session), model), "Start Again")
        }
        func again() -> String? { Set(model.sessions.map(\.id)).subtracting(before).first }
        await expect("Start Again opens a fresh tab with the same name and drops the card that didn't start",
                     model.session(id) == nil && again().flatMap { model.session($0)?.name } == "Never starts" && tabs() == log + 2,
                     "\(model.ghosttyLog.suffix(3))")
        if let again = again() {
            for _ in 0..<150 where model.session(again)?.startTrouble == nil { try? await Task.sleep(for: .milliseconds(20)) }
            model.closeSession(again)
            await expect("Close Session removes a card that didn't start", model.session(again) == nil)
        }

        // Started by a session, Claude running without HQ's hooks: Not reporting, in Updates; a hook clears it.
        RecordedWorld.claudeRunsOnTTY = true
        let quiet = model.startSession(named: "Runs quietly", in: "/tmp", behind: true)
        await expect("a session whose Claude runs without reporting shows Not reporting", model.session(quiet)?.startTrouble == .notReporting
                     && model.session(quiet)?.stateWords == "Not reporting", "\(String(describing: model.session(quiet)?.startTrouble))")
        await expect("its menu has Close Session and no Start Again", menu(quiet).contains("Close Session") && !menu(quiet).contains("Start Again"),
                     menu(quiet).joined(separator: ", "))
        await expect("a session started it: no banner, its card says it", banner(quiet) == nil && model.session(quiet)?.stateWords == "Not reporting",
                     banner(quiet) ?? "\(String(describing: model.session(quiet)?.stateWords))")
        agent("hook", ["event": "{\"hook_event_name\":\"SessionStart\",\"session_id\":\"\(quiet)\",\"cwd\":\"/tmp\",\"source\":\"startup\"}"])
        await expect("a hook from it clears what HQ judged", model.session(quiet)?.startTrouble == nil && model.session(quiet)?.awaitingStart == nil)
        RecordedWorld.claudeRunsOnTTY = false
        model.closeSession(quiet)
        model.sessions.removeAll { $0.id == quiet }
    }

    /// Restart Session (T-454): a newer Claude Code installed is said once, in Updates, with Restart Idle Sessions (N); a
    /// session restarts on a click only, at its prompt: /exit, then `claude --resume` in the same terminal, its card kept.
    private static func sessionRestartChecks(_ model: AppModel) async {
        let installed = RecordedWorld.claudeInstalled
        defer { RecordedWorld.claudeInstalled = installed }
        Prefs.defaults.removeObject(forKey: "claude.notified")
        func session(_ name: String, _ state: SessionState, pid: Int32, tty: String) -> String {
            let id = UUID().uuidString.lowercased()
            var item = SessionItem(id: id, customName: name, live: SessionLive(status: SessionStatus(state: state, since: .now)), cwd: "/tmp", repo: "restart", branch: "main",
                                   started: .now, pid: pid, tty: tty, order: model.nextGridOrder)
            item.claudeVersion = "2.1.300"
            item.model = "opus"
            item.effort = "high"
            model.put(item)
            return id
        }
        let idle = session("Restart idle", .idle, pid: 991_101, tty: "/dev/ttys901")
        let busy = session("Restart busy", .working, pid: 991_102, tty: "/dev/ttys902")
        defer {
            model.sessions.removeAll { [idle, busy].contains($0.id) }
            Prefs.defaults.removeObject(forKey: "claude.notified")
        }
        func menu(_ id: String) -> NSMenu? { model.session(id).map { UITest.menu(SessionMenu(session: $0), model) } }
        RecordedWorld.claudeInstalled = "2.1.325"
        model.checkClaudeVersions()
        // What did not happen holds at once: a moment for it first.
        try? await Task.sleep(for: .milliseconds(200))
        check("a newer Claude Code installed adds no row (T-893)", model.notices.isEmpty || !model.notices.contains { $0.text.hasPrefix("Claude Code 2.1.325") })
        await expect("the model chip's tooltip says it", model.session(idle)?.claudeVersionLine(installed: model.installedClaude)
                     == "Claude Code 2.1.300; 2.1.325 is installed: Restart Session picks it up")
        let idleItem = menu(idle)?.items.first { $0.title == "Restart Session" }, busyItem = menu(busy)?.items.first { $0.title == "Restart Session" }
        check("Restart Session is on at its prompt, off while it works, saying why", idleItem?.isEnabled == true && busyItem?.isEnabled == false
              && model.session(busy).flatMap(model.promptBlocked)?.hasPrefix("At its prompt only") == true,
              "\(String(describing: idleItem?.isEnabled)) \(String(describing: busyItem?.isEnabled))")
        let idleClear = menu(idle)?.items.first { $0.title == "Clear Conversation" }, busyClear = menu(busy)?.items.first { $0.title == "Clear Conversation" }
        check("so is Clear Conversation, right under it (T-757)", idleClear?.isEnabled == true && busyClear?.isEnabled == false
              && menu(idle).map { $0.items.map(\.title) }.map { titles in titles.firstIndex(of: "Clear Conversation") == titles.firstIndex(of: "Restart Session").map { $0 + 1 } } == true,
              "\(String(describing: idleClear?.isEnabled)) \(String(describing: busyClear?.isEnabled))")
        let cleared = model.ghosttyLog.count
        if let clearMenu = menu(idle) { UITest.perform(clearMenu, "Clear Conversation") }
        await expect("and it types /clear in its terminal, its input emptied first, with no alert",
                     model.ghosttyLog.dropFirst(cleared) == ["clear the input, then type /clear in /dev/ttys901"], "\(model.ghosttyLog.dropFirst(cleared))")
        let idleRename = menu(idle)?.items.first { $0.title == "Rename…" }, busyRename = menu(busy)?.items.first { $0.title == "Rename…" }
        check("Rename… is on at its prompt, off while it works (T-905)", idleRename?.isEnabled == true && busyRename?.isEnabled == false,
              "\(String(describing: idleRename?.isEnabled)) \(String(describing: busyRename?.isEnabled))")
        model.syncMenuSoon()
        await expect("the Session menu's Restart Idle Sessions counts the idle one only", MenuState.shared.restartIdleCount == 1,
                     "\(MenuState.shared.restartIdleCount)")

        // Session › Restart Idle Sessions: the idle one restarts, the working one keeps running.
        let order = model.session(idle)?.order
        let log = model.ghosttyLog.count
        model.restartIdleSessions()
        await expect("Restart Idle Sessions asks with its counts, then types /exit in the idle one's terminal only",
                     model.ghosttyLog.dropFirst(log).contains("confirm restart 1 idle, 1 busy")
                     && model.ghosttyLog.dropFirst(log).contains("restart: clear the input, then type /exit in /dev/ttys901")
                     && model.session(idle)?.stateWords == "Restarting" && model.session(busy)?.restarting == false, "\(model.ghosttyLog.dropFirst(log))")
        model.closeModal()
        model.processExited(991_101)
        await expect("once its Claude quits, claude --resume goes in the same terminal, its model and effort kept, the card in its place",
                     model.ghosttyLog.last == "type claude --resume \(idle) --model 'opus' --effort 'high' in /dev/ttys901"
                     && model.session(idle)?.closedAt == nil && model.session(idle)?.order == order && model.gridSessions.contains { $0.id == idle },
                     model.ghosttyLog.last ?? "-")
        agent("hook", ["event": "{\"hook_event_name\":\"SessionStart\",\"session_id\":\"\(idle)\",\"cwd\":\"/tmp\",\"source\":\"resume\"}"])
        await expect("its Claude back, the card is as it was", model.session(idle)?.restarting == false && model.session(idle)?.awaitingStart == nil
                     && model.session(idle)?.order == order && model.session(idle)?.isRunning == true)
    }

    /// Who waits (T-655): every waiting session and unread ping, newest first, no review; a waiting session's ping adds no face.
    private static func waitingChecks(_ model: AppModel) async {
        let sessions = model.sessions, notices = model.notices
        defer {
            model.sessions = sessions
            model.notices = notices
        }
        // More than the toolbar shows, as the seed has.
        for session in model.gridSessions where model.waitingItems.count <= Metric.waitingShown && session.isRunning && !session.status.needsYou {
            model.ping("Who waits holds more than three", source: session.id)
        }
        let items = model.waitingItems
        check("who waits holds every waiting session and unread ping, newest first, and no review",
              items.count > Metric.waitingShown && !model.waitingReviews.isEmpty
                  && model.blockedSessions.allSatisfy { session in items.contains { $0.session?.id == session.id } }
                  && items.map(\.at) == items.map(\.at).sorted(by: >)
                  && model.notices.filter { $0.kind == .session && $0.readAt == nil }
                      .allSatisfy { notice in items.contains { $0.pings.contains { $0.id == notice.id } } },
              "\(items.count) items, \(model.waitingReviews.count) reviews")
        if let waiting = require("a session that waits", model.blockedSessions.first) {
            let before = model.waitingItems.count
            let merged = model.ping("Still need your answer", source: waiting.id)
            await expect("a waiting session's ping adds no face: its wait shows", model.waitingItems.count == before
                         && model.waitingItems.first { $0.session?.id == waiting.id }?.glyph == SessionGlyphKind(waiting.status))
            model.markRead(merged.id, by: "the self-test")
        }
    }

    /// The menus' state, nothing on screen: several backlog rows' Move Out of the Backlog; a review's Dismiss and Bring Back
    /// with one Undo (T-710); a PR selected gives the menu bar Open on GitHub.
    private static func menuBarModelChecks(_ model: AppModel) async {
        if let a = require("a new backlog task", model.addTask(status: .backlog, title: "Back one")),
           let b = require("a second backlog task", model.addTask(status: .backlog, title: "Back two")) {
            await undoStep(model)
            model.selectedTasks = [a.id, b.id]
            model.syncMenu()
            await expect("with several backlog rows selected the Task menu takes them out of the backlog", !MenuState.shared.tasksToBacklog)
            model.toggleBacklog([a.id, b.id])
            await expect("and they go to todo", model.task(a.id)?.status == .todo && model.task(b.id)?.status == .todo)
            model.selectedTasks = []
            model.deleteTasks([a.id, b.id])
            await undoStep(model)
        }
        if let review = require("a review waiting in the seed", model.waitingReviews.first) {
            let back = { model.waitingReviews.contains { $0.url == review.url } && model.waitsForReview(review) }
            let dismissed = UITest.perform(UITest.menu(PullRequestMenu(item: review), model), "Dismiss")
            await undoStep(model)
            await expect("Dismiss from a review's menu takes it out of Needs You", dismissed && !back())
            let brought = UITest.perform(UITest.menu(PullRequestMenu(item: review), model), "Bring Back")
            await undoStep(model)
            await expect("a dismissed review's menu has Bring Back where Dismiss was: orange, in Needs You again", brought && back()
                         && UITest.menu(PullRequestMenu(item: review), model).items.contains { $0.title == "Dismiss" })
            model.undoManager?.undo()
            await expect("one Undo dismisses it again", !back())
            model.bringBackReview(review.url)
            await undoStep(model)
        }
        if let pr = require("a pull request in the seed", model.reviewRequests.first ?? model.ownPullRequests.first) {
            let selected = model.selectedItem
            model.selectedItem = ModalRoute.github(pr.url).selectionKey
            await expect("a PR selected on the page gives the menu bar Open on GitHub", MenuState.shared.outside == "Open on GitHub" && MenuState.shared.link == pr.url,
                         MenuState.shared.outside ?? "none")
            model.selectedItem = selected
        }
    }

    /// The modal's way back: opened from inside it, each level kept; Back goes back one at a time.
    private static func modalStackChecks(_ model: AppModel) async {
        guard let task = require("a task for the modal", model.addTask(status: .todo, title: "Open me")),
              let session = require("a session on the grid", model.gridSessions.first) else { return }
        model.open(.task(task.id))
        model.open(.session(session.id), push: true)
        model.open(.task(task.id), push: true)
        await expect("opening from inside the modal keeps the way back", model.modalStack.count == 2, "\(model.modalStack)")
        model.back()
        model.back()
        await expect("Back goes back two levels", model.modal == .task(task.id) && model.modalStack.isEmpty, "\(String(describing: model.modal)) \(model.modalStack)")
        model.closeModal()
        model.deleteTasks([task.id])
        await undoStep(model)
    }

    /// A root shown again with the same key at another zoom is drawn again, and only then (T-971).
    private static func glowChecks() {
        let glow = BreathingView()
        let factor = Zoom.factor
        defer { Zoom.factor = factor }
        let roots = PerfCount.counts["hosted root"] ?? 0
        Zoom.factor = 1
        glow.show("same") { AnyView(Color.clear) }
        glow.show("same") { AnyView(Color.clear) }
        Zoom.factor = 1.15
        glow.show("same") { AnyView(Color.clear) }
        let drawn = (PerfCount.counts["hosted root"] ?? 0) - roots
        check("a glow shown again with the same key is drawn again only at another zoom", drawn == 2, "\(drawn) drawn")
    }

    /// A team's menus (T-409, T-410): Start ▸ and Team ▸ on its top card, Make Root on its sessions, Move Under the others;
    /// Show Its Sessions, Start Child Session…, and Close Team, which leaves the session that waits on the user.
    private static func teamMenuChecks(_ model: AppModel) async {
        guard let lead = require("the seed's team on the grid", model.gridRoots.first(where: { model.team(of: $0.id).count == 4 })?.id) else { return }
        let team = model.team(of: lead).map(\.session)
        guard let top = require("the team's top session", model.session(lead)), let worker = require("a session in the team", team.first),
              let other = require("another running session", model.gridRoots.first(where: { $0.id != lead && $0.isRunning })) else { return }
        let sessions = model.sessions
        defer {
            model.sessions = sessions
            model.openTeam = nil
        }
        // No session selected, then the grid's pending reveal of one has run: no team open.
        model.selectedSession = nil
        model.selectSection(nil)
        try? await Task.sleep(for: .milliseconds(50))
        model.openTeam = nil
        func menu(_ session: SessionItem) -> NSMenu { UITest.menu(SessionMenu(session: session), model) }
        // A hosted menu fills its submenus a moment after update(): each check looks them up again until they hold.
        func titles(_ menu: NSMenu, _ path: String...) -> [String] {
            path.reduce(Optional(menu)) { menu, title in menu?.items.first { $0.title == title }?.submenu }?.items.map(\.title) ?? []
        }
        func item(_ menu: NSMenu, _ submenu: String, _ title: String) -> NSMenuItem? {
            menu.items.first { $0.title == submenu }?.submenu?.items.first { $0.title == title }
        }
        let topMenu = menu(top)
        await expect("a team's top card's menu: Start ▸ a child, its history; Team ▸ its sessions, Move Under, Make Root; Close Team with its count",
                     ["Child Session…", "From Its History…"].allSatisfy(titles(topMenu, "Start").contains)
                         && ["Show Its Sessions", "Move Under", "Make Root"].allSatisfy(titles(topMenu, "Team").contains)
                         && titles(topMenu).contains("Close Team (5 sessions)…"),
                     "Start: \(titles(topMenu, "Start")); Team: \(titles(topMenu, "Team")); \(titles(topMenu).joined(separator: ", "))")
        await expect("Make Root is off on a top-level session", item(topMenu, "Team", "Make Root")?.isEnabled == false)
        let rowMenu = menu(worker)
        await expect("a team's session can be made top-level, and shows no team of its own",
                     item(rowMenu, "Team", "Make Root")?.isEnabled == true && !titles(rowMenu, "Team").contains { $0.hasSuffix("Its Sessions") },
                     titles(rowMenu, "Team").joined(separator: ", "))
        let otherMenu = menu(other)
        await expect("Move Under lists the open sessions on the page, not itself",
                     titles(otherMenu, "Team", "Move Under").contains(MenuAction.short(top.name)) && titles(otherMenu, "Team", "Move Under").contains(MenuAction.short(worker.name))
                         && !titles(otherMenu, "Team", "Move Under").contains(MenuAction.short(other.name)), titles(otherMenu, "Team", "Move Under").joined(separator: ", "))

        // Show Its Sessions, then Start Child Session… from the menu.
        UITest.perform(menu(top), "Team", "Show Its Sessions")
        await expect("Show Its Sessions opens the team", model.openTeam == lead)
        UITest.perform(menu(top), "Start", "Child Session…")
        await expect("Start Child Session… opens Start a Session under it", model.modal == .start && model.startDraft?.parent == lead,
                     "\(String(describing: model.modal))")
        model.closeModal()

        // Close Team (5 sessions)…: asked, then /exit in each terminal; the one waiting on the user is left for them.
        for id in [lead] + team.map(\.id) {
            guard var item = model.session(id) else { continue }
            item.transcriptPath = "/tmp/HQ-team-\(id).jsonl"
            model.put(item)
        }
        let logged = model.ghosttyLog.count
        model.closeTeam(lead)
        func closing() -> [String] { Array(model.ghosttyLog.dropFirst(logged)) }
        let ttys = ([top] + team).filter { !$0.status.needsYou }.compactMap(\.tty)
        let asking = team.first { $0.status.needsYou }?.tty ?? "-"
        await expect("Close Team asks with the count, then closes each of its sessions but the one that waits on the user",
                     closing().first == "confirm close team \(lead), 5 sessions" && ttys.allSatisfy { tty in closing().contains { $0.hasSuffix("/exit in \(tty)") } }
                     && !closing().contains { $0.hasSuffix(asking) }, closing().joined(separator: " | "))
    }

    /// A drop menu's choice acts on the sessions the cards show when it runs: one /cleared while it showed (T-716).
    private static func clearedDropChecks(_ model: AppModel) async {
        let loose = model.gridRoots.filter { $0.isRunning && model.team(of: $0.id).isEmpty }.map(\.id)
        guard require("two loose running sessions", loose.count >= 2 ? loose : nil) != nil else { return }
        let sessions = model.sessions, picked = SessionGrid.pickDropChoice, pid: Int32 = 999_716
        var cleared = ""
        SessionGrid.pickDropChoice = { menu in
            cleared = UITest.clear(loose[1], pid: pid, model)
            return menu.items.first { $0.title.hasPrefix("Move Under") }
        }
        defer {
            SessionGrid.pickDropChoice = picked
            model.exitWatchers.removeValue(forKey: pid)?.cancel()
            model.sessions = sessions
            model.selectedSession = nil
            model.selectSection(nil)
        }
        await undoStep(model)
        SessionGrid.Coordinator(model: model).showDropMenu(loose[0], onto: loose[1], at: .zero, in: NSView())
        await expect("its card's session /cleared while the menu showed: Move Under puts it under the one continuing it",
                     !cleared.isEmpty && model.session(loose[0])?.parent == cleared && model.gridRoots.contains { $0.id == cleared },
                     "parent \(model.session(loose[0])?.parent?.prefix(8) ?? "none"), continued by \(cleared.prefix(8)), on the grid \(model.gridRoots.contains { $0.id == cleared })")
    }

    /// New Task…'s title takes the keyboard as it shows, unless a click put it in another field first (T-772).
    private static func firstFieldChecks() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let other = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 40))
        window.contentView?.addSubview(other)
        window.makeFirstResponder(other)
        window.contentView?.addSubview(FirstField(frame: NSRect(x: 0, y: 60, width: 300, height: 24)))
        let late = FirstField(frame: NSRect(x: 0, y: 90, width: 300, height: 24))
        let empty = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        empty.isReleasedWhenClosed = false
        empty.contentView?.addSubview(late)
        defer { [window, empty].forEach { $0.close() } }
        // The field takes the keyboard a turn after it shows: that turn first.
        try? await Task.sleep(for: .milliseconds(200))
        await expect("New Task…'s title takes the keyboard as it shows, never from a field typed in first", window.firstResponder === other
                     && (empty.firstResponder as? NSText)?.delegate as? FirstField === late,
                     "\(String(describing: window.firstResponder)) \(String(describing: empty.firstResponder))")
    }

    /// A link chip under a task has a selection of its own, in Tasks.
    private static func chipSelectionChecks(_ model: AppModel) {
        guard let pr = require("a PR in the seed", model.reviewRequests.first ?? model.ownPullRequests.first),
              let task = require("a task in the seed", model.tasks.first) else { return }
        let selected = model.selectedItem
        defer { model.selectedItem = selected }
        let prKey = ModalRoute.github(pr.url).selectionKey
        model.selectedItem = ModalRoute.github(pr.url).chipKey(task: task.id)
        check("a link chip under a task is selected apart from its row in Pull Requests", model.selectedItem != prKey
              && AppModel.section(ofItem: model.selectedItem ?? "") == .tasks)
    }

    /// The line a session's window shows once HQ sent an answer, per answer (`answerNotes`).
    private static func answerLineChecks() {
        check("the window says Approved", PromptAnswer.approve(.auto).line == "Approved, auto mode", PromptAnswer.approve(.auto).line)
        check("the window says Always allowed", PromptAnswer.alwaysAllow.line == "Always allowed", PromptAnswer.alwaysAllow.line)
        check("the window says Allowed, auto mode", PromptAnswer.allowAuto.line == "Allowed, auto mode", PromptAnswer.allowAuto.line)
    }

    /// Archive All Done (T-537): asks naming how many, takes every story done throughout, one Undo brings them all back.
    private static func archiveAllDoneChecks(_ model: AppModel) async {
        guard let first = require("a done story", model.addTask(status: .done, title: "Done one")),
              let second = require("a second done story", model.addTask(status: .done, title: "Done two")),
              let held = require("a done story with a step", model.addTask(status: .done, title: "Done, a step open")),
              let open = require("its open step", model.addSubtask(to: held.id, title: "Open step")) else { return }
        model.setStatus(open.id, .todo)
        await undoStep(model)
        let done = model.doneStories, log = model.ghosttyLog.count
        model.archiveAllDone()
        await undoStep(model)
        await expect("Archive All Done asks naming how many, then takes every story done throughout, not one with a step open",
                     model.ghosttyLog.dropFirst(log).contains("confirm archive all done, \(done.count)") && done.contains(first.id)
                     && model.task(first.id) == nil && model.task(second.id) == nil && model.task(held.id) != nil,
                     "\(model.ghosttyLog.suffix(1)) \(done)")
        await notesWritten(model)
        model.undoManager?.undo()
        await expect("one Undo brings them all back", model.task(first.id) != nil && model.task(second.id) != nil)
        model.deleteTasks([first.id, second.id, held.id])
        await undoStep(model)
    }
}
