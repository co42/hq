import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// Teams and roles in the forms (T-408, T-415, T-411): Start a Session's Role, Parent and History pop-ups and what each
/// entry point fills in; the Roles modal (pick, ↑ ↓, name, line and text in place, ⌘E, Restore Default, Delete with Undo,
/// New Role, Used by, Copy); the session's modal with its team; a team in Closed Sessions.
extension UITest {
    /// A Leader with two Workers, on top of the seed: two running sessions of the seed under a third.
    static func makeTeam(_ model: AppModel, _ ui: Driver) async -> (lead: SessionItem, worker: SessionItem, helper: SessionItem)? {
        if model.roles.isEmpty { model.roles = RoleItem.defaults }
        let running = model.gridRoots.filter { $0.isRunning && model.team(of: $0.id).isEmpty }
        guard running.count >= 3 else { return nil }
        let (lead, worker, helper) = (running[0].id, running[1].id, running[2].id)
        for (id, role) in [(lead, "Leader"), (worker, "Worker"), (helper, "Worker")] {
            guard var item = model.session(id) else { continue }
            item.role = role
            model.put(item)
        }
        model.setParent(worker, to: lead)
        model.setParent(helper, to: lead)
        await endUndoGroup(model)
        await ui.settle(0.4)
        guard let a = model.session(lead), let b = model.session(worker), let c = model.session(helper) else { return nil }
        return (a, b, c)
    }

    /// A key pressed in the sheet, as AppKit gives it to the key window: its key equivalents first, then its first responder.
    static func sheetKey(_ ui: Driver, _ key: Driver.Key, _ flags: NSEvent.ModifierFlags = []) async {
        guard let sheet = ui.window.attachedSheet, let event = ui.keyEvent(key, flags, in: sheet) else { return }
        if !sheet.performKeyEquivalent(with: event) { sheet.sendEvent(event) }
        await ui.settle(0.3)
    }

    /// The keyboard goes to another field of the sheet, as a click on one gives it: the editor is left.
    static func leaveEditor(_ ui: Driver) async {
        guard let sheet = ui.window.attachedSheet, let content = sheet.contentView else { return }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        content.addSubview(field)
        sheet.makeFirstResponder(field)
        await ui.settle(0.3)
        field.removeFromSuperview()
    }

    /// Text typed into what has the sheet's keyboard, all of it replaced when `replacing`.
    static func typeInSheet(_ ui: Driver, _ text: String, replacing: Bool = false) async {
        guard let editor = require("the keyboard in the sheet", await ui.keyboardText { ui.window.attachedSheet }) else { return }
        if replacing { editor.selectAll(nil) }
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.2)
    }

    /// The menu bar's item with a ⌘ key, the menu brought up to date first.
    static func menuItem(_ menu: String, key: String) -> NSMenuItem? {
        guard let submenu = NSApp.mainMenu?.items.first(where: { $0.title == menu })?.submenu else { return nil }
        submenu.update()
        return submenu.items.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command }
    }

    /// The menu bar item a ⌘ key runs, as choosing it does: a background run's menus take no keys.
    static func menuKey(_ ui: Driver, _ menu: String, _ key: String) async {
        if let item = menuItem(menu, key: key), let parent = item.menu, let index = Optional(parent.index(of: item)), index >= 0 {
            if verbose { print("  menu item \(item.title), enabled \(item.isEnabled), action \(String(describing: item.action)), target \(String(describing: item.target))") }
            parent.performActionForItem(at: index)
        }
        await ui.settle(0.4)
    }

    /// What the form's pop-up called `label` shows: SwiftUI draws it, so the form marks its value with an anchor.
    static func shown(_ ui: Driver, _ label: String) -> String? {
        let prefix = "start-\(label.lowercased())="
        return anchors.first { $0.key.hasPrefix(prefix) && $0.value.contains { $0.view?.window != nil && $0.view?.window === ui.window.attachedSheet } }
            .map { String($0.key.dropFirst(prefix.count)) }
    }

    // MARK: Start a Session

    static func startForm(_ model: AppModel, _ ui: Driver) async {
        guard let team = await makeTeam(model, ui) else { return fail("three running sessions to make a team of") }

        // Start Child Session…: the parent, its folder, the role its sessions have.
        model.beginStart(parent: team.lead.id)
        await check("Start Child Session… opens the form with Role, Parent and History pop-ups",
                    shown(ui, "Role") != nil && shown(ui, "Parent") != nil && shown(ui, "History") != nil,
                    "\(shown(ui, "Role") ?? "-"), \(shown(ui, "Parent") ?? "-"), \(shown(ui, "History") ?? "-")")
        await check("it fills in the parent, its folder, and the role its sessions have: Worker",
                    shown(ui, "Parent") == team.lead.name && shown(ui, "Role") == "Worker" && shown(ui, "History") == "None"
                    && model.startDraft?.folder == team.lead.cwd, "\(shown(ui, "Parent") ?? "-"), \(shown(ui, "Role") ?? "-")")
        await check("the form is 720 pt wide", ui.window.attachedSheet.map { abs($0.frame.width - Metric.startSheet.width) < 1 } ?? false,
                    "\(ui.window.attachedSheet?.frame.width ?? 0)")
        // Nothing picked: the pop-ups name Claude Code's own, as its settings say (the test copy's: Opus, High).
        let picked = (model.startDraft?.model, model.startDraft?.effort)
        model.startDraft?.model = nil
        model.startDraft?.effort = nil
        await check("with nothing picked, Model and Effort name Claude Code's own: Opus, High",
                    ui.anchorFrame("start-model=Opus") != nil && ui.anchorFrame("start-effort=High") != nil)
        model.startDraft?.model = picked.0
        model.startDraft?.effort = picked.1
        let fields = ["start-name", "start-folder", "start-role", "start-parent", "start-history"]
        func edges() -> [CGFloat] { fields.compactMap { ui.anchorFrame($0)?.minX } }
        await check("every field starts on the name field's leading edge", edges().count == fields.count && Set(edges().map { $0.rounded() }).count == 1,
                    zip(fields, edges()).map { "\($0) \(String(format: "%.1f", $1))" }.joined(separator: ", "))
        let popUps = ["start-folder", "start-role", "start-effort", "start-parent", "start-history"]
        func ends() -> [CGFloat] { popUps.compactMap { ui.anchorFrame($0)?.maxX } }
        await check("every pop-up ends on one right edge, Model and Effort sharing its width (T-1240)",
                    ends().count == popUps.count && Set(ends().map { $0.rounded() }).count == 1,
                    zip(popUps, ends()).map { "\($0) \(String(format: "%.1f", $1))" }.joined(separator: ", "))

        // Role, Parent and History: what each pop-up's choice calls.
        model.setStartRole("Leader")
        await check("Role shows Leader once picked", shown(ui, "Role") == "Leader" && model.startDraft?.roleChosen == true)
        model.setStartParent(nil)
        model.startDraft?.history = team.worker.id
        await check("History shows the session picked", shown(ui, "History") == team.worker.name, shown(ui, "History") ?? "-")

        // Edit Roles… opens Roles over the form, its role picked; Back returns to the form as it was.
        model.openRoles(model.startDraft?.role, push: true)
        await check("Edit Roles… opens Roles over the form, Leader picked", model.modal == .roles && model.modalStack.last == .start
                    && model.pickedRole?.name == "Leader", "\(String(describing: model.modal)), \(model.pickedRole?.name ?? "-")")
        await ui.click(ui.anchor("modal-back"), inSheet: true)
        await check("Back returns to the form, its picks kept", model.modal == .start && model.startDraft?.role == "Leader"
                    && model.startDraft?.history == team.worker.id && shown(ui, "Role") == "Leader")

        // Start: a session with that role and that history, at the top level.
        model.startDraft?.name = "Forms start"
        let log = model.ghosttyLog.count
        await ui.click(ui.anchor("start-button"), inSheet: true)
        await ui.until { model.modal == nil }
        func started() -> SessionItem? { model.sessions.last { $0.name == "Forms start" } }
        await check("Start starts it with its role, at the top level, from that session's history",
                    started()?.role == "Leader" && started()?.parent == nil && model.ghosttyLog.count > log
                    && model.ghosttyLog.last?.contains("--resume \(team.worker.id) --fork-session") == true, model.ghosttyLog.last ?? "-")
        await ui.until { ui.window.attachedSheet == nil }

        // From a task: its name and first message, at the top level.
        guard let task = model.addTask(status: .todo, title: "Form task") else { return fail("a task") }
        model.beginStart(task: task.id)
        await ui.until { shown(ui, "Role") != nil }
        await check("from a task: its name and first message, Parent None", model.startDraft?.name == "\(task.key) Form task"
                    && model.startDraft?.message.contains("hq task show \(task.key)") == true && shown(ui, "Parent") == "None: at the top level",
                    shown(ui, "Parent") ?? "-")
        await ui.closeModal()
    }

    // MARK: Roles

    static func rolesModal(_ model: AppModel, _ ui: Driver) async {
        guard let team = await makeTeam(model, ui) else { return fail("three running sessions to make a team of") }
        await ui.click(ui.anchor("roles-button"))
        await ui.until { model.modal == .roles && ui.anchorFrame("role-page") != nil }
        await check("Roles on the Sessions header opens Roles, the first role picked", model.modal == .roles && model.pickedRole?.name == model.roles.first?.name,
                    model.pickedRole?.name ?? "-")
        await check("its list has each role and New Role", model.roles.allSatisfy { ui.anchorFrame("role:\($0.name)") != nil } && ui.anchorFrame("roles-new") != nil)

        // A click picks; ↓ and ↑ walk the list.
        await ui.click(ui.anchor("role:Worker"), inSheet: true)
        await check("a click on a role's row picks it", model.pickedRole?.name == "Worker", model.pickedRole?.name ?? "-")
        await sheetKey(ui, .up)
        await check("↑ picks the role above", model.pickedRole?.name == "Leader", model.pickedRole?.name ?? "-")
        await sheetKey(ui, .down)
        await check("↓ picks the role below", model.pickedRole?.name == "Worker", model.pickedRole?.name ?? "-")
        await check("Used by lists the sessions that have it", ui.anchorFrame("role-user:\(team.worker.id)") != nil
                    && ui.anchorFrame("role-user:\(team.helper.id)") != nil)

        // The name: a double-click edits it in place, Return keeps it; the sessions with it follow.
        await ui.click(ui.anchor("role-name"), count: 2, inSheet: true)
        await check("a double-click on the name edits it in place", model.roleEdit?.field == .name && ui.sheetIsTyping, ui.sheetResponder + " edit \(String(describing: model.roleEdit))")
        await typeInSheet(ui, "Builder", replacing: true)
        await sheetKey(ui, .return)
        await ui.until { model.role(named: "Builder") != nil && model.roleEdit == nil }

        // The line: the same, Escape drops it.
        await ui.click(ui.anchor("role-line"), count: 2, inSheet: true)
        await ui.until { ui.sheetIsTyping }
        await typeInSheet(ui, "Builds one thing", replacing: true)
        // Through the app, as a real key: HQ's own key handling first.
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape in the line drops the edit", model.role(named: "Builder")?.line != "Builds one thing" && model.roleEdit == nil
                    && model.modal == .roles, "line \(model.role(named: "Builder")?.line ?? "-"), edit \(String(describing: model.roleEdit)), responder \(ui.sheetResponder), modal \(String(describing: model.modal))")
        await ui.click(ui.anchor("role-line"), count: 2, inSheet: true)
        await ui.until { ui.sheetIsTyping }
        await typeInSheet(ui, "Builds one thing", replacing: true)
        await sheetKey(ui, .return)
        await check("Return keeps the line", model.role(named: "Builder")?.line == "Builds one thing")

        // The text: ⌘E (Edit Role) edits it in place; Escape saves.
        await check("Edit › Edit Role (⌘E) is on while Roles shows a role", MenuState.shared.canEditRole && menuItem("Edit", key: "e") != nil,
                    menuItem("Edit", key: "e")?.title ?? "no ⌘E")
        // A background run's menus are off: the header's Edit, which ⌘E runs, stands in.
        if ui.window.isKeyWindow && NSApp.isActive { await menuKey(ui, "Edit", "e") } else { await ui.click(ui.anchor("role-edit"), inSheet: true) }
        await ui.until { ui.sheetIsTyping }
        await check("⌘E (Edit) edits its text in place", model.roleEdit?.field == .text && ui.anchorFrame("role-editor") != nil, ui.sheetResponder)
        await check("while editing, the header shows Cancel and Save", ui.anchorFrame("role-save") != nil && ui.anchorFrame("role-cancel") != nil
                    && ui.anchorFrame("role-more") == nil)
        await typeInSheet(ui, "\n\nOne more line.")
        await sheetKey(ui, .escape)
        await check("Escape saves the text", model.role(named: "Builder")?.text.hasSuffix("One more line.") == true && model.roleEdit == nil
                    && model.modal == .roles)
        // Leaving the editor saves too, as a task description's (T-1150); Cancel, a real click, drops.
        model.beginRoleEdit(.text)
        await ui.until { ui.sheetIsTyping }
        await typeInSheet(ui, " Left.")
        await leaveEditor(ui)
        await check("leaving a role's editor saves the text and ends the edit",
                    model.role(named: "Builder")?.text.hasSuffix("Left.") == true && model.roleEdit == nil, ui.sheetResponder)
        model.beginRoleEdit(.text)
        await ui.until { ui.sheetIsTyping }
        await typeInSheet(ui, " Dropped.")
        await ui.click(ui.anchor("role-cancel"), inSheet: true)
        await check("Cancel drops a role's changes", model.role(named: "Builder")?.text.hasSuffix("Left.") == true && model.roleEdit == nil)

        // Near the hook's limit, a word says so.
        model.changeRole("Builder") { $0.text = String(repeating: "Do the work well. ", count: AppModel.roleTextLimit / 18 + 2) }
        await check("a text near the hook's limit shows a warning", ui.anchorFrame("role-limit") != nil)

        // Delete in its menu (the header's ⋯ too), then Undo: sessions lose the chip and get it back.
        if let builder = model.role(named: "Builder") { perform(menu(RoleMenu(role: builder), model), "Delete") }
        await check("Delete removes the role and picks another; its sessions lose the chip",
                    model.role(named: "Builder") == nil && model.pickedRole != nil && model.role(named: model.session(team.worker.id)?.role) == nil)
        await endUndoGroup(model)
        await ui.undo()
        await ui.until { model.role(named: "Builder") != nil }

        // Restore Default shows once a shipped role changed, and gives its text back.
        await ui.click(ui.anchor("role:Leader"), inSheet: true)
        func leaderMenu() -> NSMenu { model.role(named: "Leader").map { menu(RoleMenu(role: $0), model) } ?? NSMenu() }
        await ui.until { model.pickedRole?.name == "Leader" }
        model.changeRole("Leader") { $0.text = "Lead, briefly." }
        await check("Restore Default shows once Leader changed", perform(leaderMenu(), "Restore Default"))
        await check("Restore Default gives Leader its text back", model.role(named: "Leader")?.text == RoleItem.defaults[0].text
                    && !leaderMenu().items.contains { $0.title == "Restore Default" })

        // Copy: the role's line.
        await ui.click(ui.anchor("copy-item"), inSheet: true)
        await check("Copy gives the role's line", Pasteboard.copied == "Role Leader: \(RoleItem.defaults[0].line)", Pasteboard.copied ?? "-")

        // New Role: named at once, then its text.
        await ui.click(ui.anchor("roles-new"), inSheet: true)
        await check("New Role adds a role, picked, its name in its field", model.pickedRole?.name.hasPrefix("New Role") == true
                    && model.roleEdit?.field == .name && ui.sheetIsTyping, "\(model.pickedRole?.name ?? "-"), \(String(describing: model.roleEdit?.field)), \(ui.sheetResponder)")
        await typeInSheet(ui, "Reviewer of forms", replacing: true)
        await sheetKey(ui, .return)
        await check("named, its text is edited next, in place", model.pickedRole?.name == "Reviewer of forms" && model.roleEdit?.field == .text && ui.sheetResponder == "EditorTextView",
                    "\(model.pickedRole?.name ?? "-"), \(String(describing: model.roleEdit?.field)), \(ui.sheetResponder)")
        await typeInSheet(ui, "Review one form.")
        await sheetKey(ui, .return, .command)
        await check("⌘Return saves its text", model.role(named: "Reviewer of forms")?.text == "Review one form." && model.roleEdit == nil)
        await scrollBars(model, ui)

        // Used by: a click selects that session on the page.
        await ui.click(ui.anchor("role:Leader"), inSheet: true)
        await ui.click(ui.anchor("role-user:\(team.lead.id)"), inSheet: true)
        await ui.until { ui.window.attachedSheet == nil }
        await check("a face under Used by closes Roles and selects that session on the page", model.modal == nil && model.selectedSession == team.lead.id,
                    model.selectedSession ?? "-")
        await seedRoleNotes(model, ui)
    }

    /// Roles' scroll bars, a mouse plugged in: the role's at the window's right edge, taking no width, its text where a
    /// short role has it.
    static func scrollBars(_ model: AppModel, _ ui: Driver) async {
        guard let sheet = ui.window.attachedSheet?.contentView else { return fail("Roles in its sheet") }
        let off = await ui.scrollBarsTakingWidth(in: sheet)
        await check("Roles' scroll bars take no width, with scroll bars shown always", off.isEmpty, off.joined(separator: ", "))
        let page = ui.anchorView("role-page")?.enclosingScrollView.map { $0.convert($0.bounds, to: nil) }
        await check("the role's scroll bar is at the window's right edge, as a task's", page.map { abs($0.maxX - sheet.frame.maxX) < 1 } == true,
                    "\(String(describing: page)) in \(sheet.frame)")
        let short = ui.anchorFrame("role-page")?.minX
        model.pickRole("Leader")
        await ui.settle(0.3)
        let long = ui.anchorFrame("role-page")
        await check("a long role's text starts where a short one's does", long.map { abs($0.minX - (short ?? 0)) < 0.5 } == true,
                    "\(String(describing: long?.minX)) and \(String(describing: short))")
    }

    /// The test vault's role notes as the seed has them: the edits above stay out of the next groups, whose vault reads
    /// would bring them back.
    static func seedRoleNotes(_ model: AppModel, _ ui: Driver) async {
        guard let vault = model.vault else { return }
        try? FileManager.default.removeItem(at: vault.rolesDirectory)
        model.roles = SeedData.roles(now: .now)
        model.sortRoles()
        model.roles = model.roles.compactMap { try? vault.create($0) }
        await endUndoGroup(model)
        model.undoManager?.removeAllActions()
        await ui.settle(0.5)
    }

    // MARK: The session's modal

    static func sessionTeam(_ model: AppModel, _ ui: Driver) async {
        guard let team = await makeTeam(model, ui) else { return fail("three running sessions to make a team of") }
        await ui.open(.session(team.lead.id))
        await check("a session's modal lists its team, each row under the other", ui.anchorFrame("team-row:\(team.worker.id)") != nil
                    && ui.anchorFrame("team-row:\(team.helper.id)") != nil && ui.anchorFrame("session-role") != nil)
        await ui.click(ui.anchor("team-row:\(team.worker.id)"), count: 2, inSheet: true)
        await check("a double-click on a team row opens that session over it", model.modal == .session(team.worker.id)
                    && model.modalStack.last == .session(team.lead.id), "\(String(describing: model.modal))")
        await check("its Details say who started it and its role", ui.anchorFrame("session-parent") != nil && ui.anchorFrame("session-role") != nil,
                    "parent \(ui.anchorFrame("session-parent") != nil), role \(ui.anchorFrame("session-role") != nil), \(String(describing: model.modal))")
        await ui.click(ui.anchor("session-parent"), inSheet: true)
        await check("Started by opens the parent over it", model.modal == .session(team.lead.id) && model.modalStack.last == .session(team.worker.id))
        await ui.click(ui.anchor("session-role"), inSheet: true)
        await check("its role opens Roles over it, that role picked", model.modal == .roles && model.pickedRole?.name == "Leader")
    }

    // MARK: Closed Sessions

    static func closedTeam(_ model: AppModel, _ ui: Driver) async {
        guard let team = await makeTeam(model, ui) else { return fail("three running sessions to make a team of") }
        for (offset, id) in [team.helper.id, team.worker.id, team.lead.id].enumerated() {
            guard var item = model.session(id) else { continue }
            var live = item.live
            live.end(.now)
            item.live = live
            item.pid = nil
            item.closedAt = Date.now.addingTimeInterval(Double(offset))
            model.put(item)
        }
        await ui.open(.closedSessions)
        await ui.until { ui.anchorFrame("closed:\(team.lead.id)") != nil }
        await check("Closed Sessions folds a team's closed sessions under the one that started it (T-770)",
                    ui.anchorFrame("closed-fold:\(team.lead.id)") != nil && ui.anchorFrame("closed:\(team.worker.id)") == nil)
        await ui.click(ui.anchor("closed-fold:\(team.lead.id)"), inSheet: true)
        // The one that started it, its fold, then its sessions right under, the latest to close first.
        func rows() -> [NSRect] {
            ["closed:\(team.lead.id)", "closed-fold:\(team.lead.id)", "closed:\(team.worker.id)", "closed:\(team.helper.id)"].compactMap { ui.anchorFrame($0) }
        }
        func together() -> Bool {
            let frames = rows()
            return frames.count == 4 && (1..<4).allSatisfy { abs(frames[$0 - 1].minY - frames[$0].maxY) < 2 }
        }
        await check("a click on it shows them right under it, the latest to close first",
                    together(), rows().map { "\(Int($0.minY))–\(Int($0.maxY))" }.joined(separator: ", "))
        await ui.click(ui.anchor("closed-search"), inSheet: true)
        await typeInSheet(ui, "\(team.helper.name)")
        await check("its search shows the team with the sessions found only", ui.anchorFrame("closed:\(team.helper.id)") != nil
                    && ui.anchorFrame("closed:\(team.lead.id)") != nil && ui.anchorFrame("closed:\(team.worker.id)") == nil)
        await sheetKey(ui, .escape)
        await ui.until { ui.anchorFrame("closed:\(team.helper.id)") == nil }
        await check("Escape clears it, the team folded again, the window still open", model.modal == .closedSessions
                    && ui.anchorFrame("closed-fold:\(team.lead.id)") != nil && ui.anchorFrame("closed:\(team.worker.id)") == nil)
        await ui.click(ui.anchor("closed-fold:\(team.lead.id)"), inSheet: true)
        await check("each has Resume", [team.lead.id, team.worker.id, team.helper.id].allSatisfy { ui.anchorFrame("resume:\($0)") != nil })
        let log = model.ghosttyLog.count
        await ui.click(ui.anchor("resume:\(team.worker.id)"), inSheet: true)
        await check("Resume on a team's session resumes that one", model.ghosttyLog.count > log
                    && model.ghosttyLog.last?.contains("--resume \(team.worker.id)") == true, model.ghosttyLog.last ?? "-")
        // Its team opens, its parent closed too: a resumed session never comes back hidden, folded under its card (T-1231).
        await check("resuming it opens its team on the grid, its closed lead's card", model.openTeam == team.lead.id, String(describing: model.openTeam))
        if let open = await openCard(ui) {
            await check("the resumed session's row shows in it", open.rowFrame(team.worker.id) != nil)
        } else {
            fail("the open team's card, its parent closed")
        }
        // Its rows act as the session window's team rows (T-1148).
        await ui.click(ui.anchor("closed:\(team.helper.id)"), count: 2, inSheet: true)
        await check("a double-click on a closed session's row opens its window over Closed Sessions",
                    model.modal == .session(team.helper.id) && model.modalStack.last == .closedSessions, "\(String(describing: model.modal))")
        await ui.closeModal()
        model.foldTeam()
    }

    /// T-932: the conversation before /clear stays out of Closed Sessions at rest, its team under the one continuing it; a
    /// search finds it, with Resume.
    static func closedAfterClear(_ model: AppModel, _ ui: Driver) async {
        guard let team = await makeTeam(model, ui) else { return fail("three running sessions to make a team of") }
        if var item = model.session(team.worker.id) {
            var live = item.live
            live.end(.now)
            item.live = live
            item.pid = nil
            item.closedAt = .now
            model.put(item)
        }
        let pid: Int32 = 999_932
        let new = clear(team.lead.id, pid: pid, model)
        await ui.until { model.session(team.lead.id)?.closedAt != nil && model.session(team.worker.id)?.parent == new }
        await ui.open(.closedSessions)
        await check("the conversation before /clear isn't in Closed Sessions, its team's closed session is under the one continuing it",
                    ui.anchorFrame("closed:\(team.lead.id)") == nil && ui.anchorFrame("closed:\(new)") != nil
                    && ui.anchorFrame("closed-fold:\(new)") != nil,
                    "old row \(ui.anchorFrame("closed:\(team.lead.id)") != nil), new row \(ui.anchorFrame("closed:\(new)") != nil), "
                    + "fold \(ui.anchorFrame("closed-fold:\(new)") != nil)")
        await ui.click(ui.anchor("closed-search"), inSheet: true)
        await typeInSheet(ui, team.lead.name)
        await check("a search finds it, with Resume",
                    ui.anchorFrame("closed:\(team.lead.id)") != nil && ui.anchorFrame("resume:\(team.lead.id)") != nil)
        model.closedQuery = "nothing like this"
        await check("a search that finds nothing says so, as the Archive's", ui.anchor("closed-none") != nil)
        model.runtime.exitWatchers.removeValue(forKey: pid)?.cancel()
        await ui.closeModal()
        await ui.settle(1)
    }
}
