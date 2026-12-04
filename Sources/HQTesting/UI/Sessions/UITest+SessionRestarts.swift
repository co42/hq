import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    /// Rename… (T-905) in a session's window: the name in place, Return types /rename. Restart and Clear are the self-test's.
    static func sessionRestarts(_ model: AppModel, _ ui: Driver) async {
        let idle = UUID().uuidString.lowercased()
        model.put(SessionItem(id: idle, customName: "Restart idle", live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: "/tmp", repo: "restart",
                              branch: "main", started: .now, pid: 991_101, tty: "/dev/ttys901", order: model.nextGridOrder))
        if let menu = require("the idle session's menu", model.session(idle).map { UITest.menu(SessionMenu(session: $0), model) }) {
            perform(menu, "Rename…")
        }
        await renameInWindow(model, ui, idle)
        await ui.closeModal()
        model.sessions.removeAll { $0.id == idle }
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
        await ui.open(.closedSessions)
        await check("Closed Sessions offers them at its top, with Reopen All and Dismiss",
                    ui.anchorFrame("reopen-all") != nil && ui.anchorFrame("reopen-dismiss") != nil
                    && (ui.anchorFrame("reopen-all")?.minY ?? 0) > (ui.anchorFrame("closed:\(closed[0].id)")?.maxY ?? .infinity),
                    "\(String(describing: ui.anchorFrame("reopen-all"))) \(String(describing: ui.anchorFrame("closed:\(closed[0].id)")))")
        let log = model.ghosttyLog.count
        await ui.click(ui.anchor("reopen-all"), inSheet: true)
        await check("Reopen All resumes each, and the offer goes", model.ghosttyLog.dropFirst(log).filter { $0.contains("claude --resume") }.count == 2
                    && model.reopenable.isEmpty && ui.anchorFrame("reopen-all") == nil, "\(model.ghosttyLog.dropFirst(log))", within: 3)
        await ui.closeModal()
        model.reopenOffer = nil
        await ui.settle(0.2)
    }
}
