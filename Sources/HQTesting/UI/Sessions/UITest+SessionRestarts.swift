import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    /// Restart Session (T-454): a newer Claude Code installed is said once, in Updates, with Restart Idle Sessions (N); a
    /// session restarts on a click only, at its prompt: /exit, then `claude --resume` in the same terminal, its card kept.
    static func sessionRestarts(_ model: AppModel, _ ui: Driver) async {
        let installed = AppModel.claudeInstalledInTest
        defer { AppModel.claudeInstalledInTest = installed }
        Prefs.defaults.removeObject(forKey: "claude.notified")
        func session(_ name: String, _ state: SessionState, pid: Int32, tty: String) -> String {
            let id = UUID().uuidString.lowercased()
            var item = SessionItem(id: id, customName: name, status: SessionStatus(state: state, since: .now), cwd: "/tmp", repo: "restart", branch: "main",
                                   started: .now, pid: pid, tty: tty, order: model.nextGridOrder)
            item.claudeVersion = "2.1.300"
            item.model = "opus"
            item.effort = "high"
            model.put(item)
            return id
        }
        let idle = session("Restart idle", .idle, pid: 991_101, tty: "/dev/ttys901")
        let busy = session("Restart busy", .working, pid: 991_102, tty: "/dev/ttys902")
        func menu(_ id: String) -> NSMenu? {
            guard let item = model.session(id) else { return nil }
            let menu = NSHostingMenu(rootView: SessionMenu(session: item).environment(model))
            menu.update()
            return menu
        }
        AppModel.claudeInstalledInTest = "2.1.325"
        model.checkClaudeVersions()
        await ui.settle(0.2)
        await check("a newer Claude Code installed adds no row (T-893)", model.notices.isEmpty || !model.notices.contains { $0.text.hasPrefix("Claude Code 2.1.325") })
        await check("the model chip's tooltip says it", model.session(idle)?.claudeVersionLine(installed: model.installedClaude)
                    == "Claude Code 2.1.300; 2.1.325 is installed: Restart Session picks it up")
        let idleItem = menu(idle)?.items.first { $0.title == "Restart Session" }, busyItem = menu(busy)?.items.first { $0.title == "Restart Session" }
        await check("Restart Session is on at its prompt, off while it works, saying why", idleItem?.isEnabled == true && busyItem?.isEnabled == false
                    && model.session(busy).flatMap(model.promptBlocked)?.hasPrefix("At its prompt only") == true,
                    "\(String(describing: idleItem?.isEnabled)) \(String(describing: busyItem?.isEnabled))")
        let idleClear = menu(idle)?.items.first { $0.title == "Clear Conversation" }, busyClear = menu(busy)?.items.first { $0.title == "Clear Conversation" }
        await check("so is Clear Conversation, right under it (T-757)", idleClear?.isEnabled == true && busyClear?.isEnabled == false
                    && menu(idle).map { $0.items.map(\.title) }.map { titles in titles.firstIndex(of: "Clear Conversation") == titles.firstIndex(of: "Restart Session").map { $0 + 1 } } == true,
                    "\(String(describing: idleClear?.isEnabled)) \(String(describing: busyClear?.isEnabled))")
        let cleared = model.ghosttyLog.count
        if let clearMenu = menu(idle), let index = clearMenu.items.firstIndex(where: { $0.title == "Clear Conversation" }) { clearMenu.performActionForItem(at: index) }
        await ui.until(2) { model.ghosttyLog.count > cleared }
        await check("and it types /clear in its terminal, its input emptied first, with no alert",
                    model.ghosttyLog.dropFirst(cleared) == ["clear the input, then type /clear in /dev/ttys901"], "\(model.ghosttyLog.dropFirst(cleared))")
        // Rename… (T-905): on at its prompt, off while it works; its window edits the name in place, Return types /rename.
        let idleRename = menu(idle)?.items.first { $0.title == "Rename…" }, busyRename = menu(busy)?.items.first { $0.title == "Rename…" }
        await check("Rename… is on at its prompt, off while it works (T-905)", idleRename?.isEnabled == true && busyRename?.isEnabled == false,
                    "\(String(describing: idleRename?.isEnabled)) \(String(describing: busyRename?.isEnabled))")
        if let renameMenu = menu(idle), let index = renameMenu.items.firstIndex(where: { $0.title == "Rename…" }) { renameMenu.performActionForItem(at: index) }
        await renameInWindow(model, ui, idle)
        model.closeModal()
        await ui.until(2) { ui.window.attachedSheet == nil }
        await ui.until(2) { MenuState.shared.restartIdleCount == 1 }
        await check("the Session menu's Restart Idle Sessions counts the idle one only", MenuState.shared.restartIdleCount == 1)

        // Session › Restart Idle Sessions: the idle one restarts, the working one keeps running.
        let order = model.session(idle)?.order
        let log = model.ghosttyLog.count
        model.restartIdleSessions()
        await ui.until(2) { model.session(idle)?.restarting == true }
        await check("Restart Idle Sessions asks with its counts, then types /exit in the idle one's terminal only",
                    model.ghosttyLog.dropFirst(log).contains("confirm restart 1 idle, 1 busy")
                    && model.ghosttyLog.dropFirst(log).contains("restart: clear the input, then type /exit in /dev/ttys901")
                    && model.session(idle)?.stateWords == "Restarting" && model.session(busy)?.restarting == false, "\(model.ghosttyLog.dropFirst(log))")
        model.closeModal()
        await ui.settle(0.3)
        model.processExited(991_101)
        await ui.settle(0.2)
        await check("once its Claude quits, claude --resume goes in the same terminal, its model and effort kept, the card in its place",
                    model.ghosttyLog.last == "type claude --resume \(idle) --model 'opus' --effort 'high' in /dev/ttys901"
                    && model.session(idle)?.closedAt == nil && model.session(idle)?.order == order && model.gridSessions.contains { $0.id == idle },
                    model.ghosttyLog.last ?? "-")
        SelfTest.agent("hook", ["event": "{\"hook_event_name\":\"SessionStart\",\"session_id\":\"\(idle)\",\"cwd\":\"/tmp\",\"source\":\"resume\"}"])
        await ui.settle(0.2)
        await check("its Claude back, the card is as it was", model.session(idle)?.restarting == false && model.session(idle)?.awaitingStart == nil
                    && model.session(idle)?.order == order && model.session(idle)?.isRunning == true)
        model.sessions.removeAll { [idle, busy].contains($0.id) }
        Prefs.defaults.removeObject(forKey: "claude.notified")
        await ui.settle(0.2)
    }

    /// Rename… in a session's window (T-905): the name in a field with the keyboard, Return types /rename, Rename… again edits
    /// it in the open window, Escape drops what was typed and keeps the window (T-535). Once the field misses the keyboard,
    /// one FAIL says what has it and the checks after it don't run.
    private static func renameInWindow(_ model: AppModel, _ ui: Driver, _ id: String) async {
        /// The name field's text view, when it has the keyboard: the sheet's first responder, inside the field's anchor.
        func nameField() -> NSTextView? {
            guard let sheet = ui.window.attachedSheet, let text = sheet.firstResponder as? NSTextView,
                  let frame = ui.anchorFrame("session-name-field") else { return nil }
            return frame.insetBy(dx: -Space.sm, dy: -Space.sm).intersects(text.convert(text.bounds, to: nil)) ? text : nil
        }
        func keys() -> String {
            guard let sheet = ui.window.attachedSheet else { return "no sheet" }
            let field = ui.anchorFrame("session-name-field").map { "the field at \($0.integral)" } ?? "no name field"
            return "\(field), the keys in \(sheet.firstResponder.map { "\(type(of: $0))" } ?? "nothing"), editing \(model.renamingSession ?? "nothing")"
        }
        let opens = "it opens the session's window with its name in a field, the keyboard in it"
        await check(opens, model.modal == .session(id) && nameField()?.string == "Restart idle", "\(String(describing: model.modal)): \(keys())", within: 3)
        guard let field = nameField() else { return }
        let renaming = model.ghosttyLog.count
        field.selectAll(nil)
        field.insertText("Restart renamed", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        await check("Return types /rename in its terminal, its input emptied first, and the window shows the name",
                    model.ghosttyLog.dropFirst(renaming) == ["clear the input, then type /rename Restart renamed in /dev/ttys901"]
                    && model.session(id)?.name == "Restart renamed" && model.renamingSession == nil,
                    "\(model.ghosttyLog.dropFirst(renaming)) \(model.session(id)?.name ?? "-")")
        // The first field gone and the new one holding the keyboard before anything is typed.
        await ui.until(2) { ui.anchorFrame("session-name-field") == nil }
        model.renamingSession = id
        await check("Rename… again in its open window edits the name, the keyboard in it",
                    model.renamingSession == id && nameField()?.string == "Restart renamed", keys(), within: 3)
        guard let again = nameField() else { return }
        again.selectAll(nil)
        again.insertText("Dropped", replacementRange: NSRange(location: NSNotFound, length: 0))
        // Escape reaches HQ's handler as a real key, which drops the edit only while the window still renames.
        guard await require("the name being edited before Escape", within: 1, { model.renamingSession == id && nameField()?.string == "Dropped" ? true : nil }) != nil else { return }
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape in the name drops it and keeps the window", model.session(id)?.name == "Restart renamed" && model.renamingSession == nil
                    && model.modal == .session(id), "\(model.session(id)?.name ?? "-") \(String(describing: model.modal))")
    }

    /// Sessions open when HQ quit and gone at launch (T-505): Closed Sessions offers them at its top, Reopen All and Dismiss.
    static func reopenSessions(_ model: AppModel, _ ui: Driver) async {
        let closed = Array(model.closedSessions.prefix(2))
        guard closed.count == 2 else { return fail("two closed sessions in the seed") }
        model.reopenOffer = ReopenOffer(ids: closed.map(\.id), at: .now)
        model.open(.closedSessions)
        await ui.settle(0.4)
        await check("Closed Sessions offers them at its top, with Reopen All and Dismiss",
                    ui.anchorFrame("reopen-all") != nil && ui.anchorFrame("reopen-dismiss") != nil
                    && (ui.anchorFrame("reopen-all")?.minY ?? 0) > (ui.anchorFrame("closed:\(closed[0].id)")?.maxY ?? .infinity),
                    "\(String(describing: ui.anchorFrame("reopen-all"))) \(String(describing: ui.anchorFrame("closed:\(closed[0].id)")))")
        let log = model.ghosttyLog.count
        await ui.click(await ui.steadyAnchor("reopen-all"), inSheet: true)
        await ui.until(3) { model.ghosttyLog.dropFirst(log).filter { $0.contains("claude --resume") }.count == 2 }
        await check("Reopen All resumes each, and the offer goes", model.ghosttyLog.dropFirst(log).filter { $0.contains("claude --resume") }.count == 2
                    && model.reopenable.isEmpty && ui.anchorFrame("reopen-all") == nil, "\(model.ghosttyLog.dropFirst(log))")
        model.closeModal()
        model.reopenOffer = nil
        await ui.settle(0.2)
    }
}
