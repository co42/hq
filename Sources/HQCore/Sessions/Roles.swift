import Foundation
import HQKit

/// Roles (T-376): notes in <vault>/hq/roles/, read at each vault scan. Each change writes its note. Leader and Worker ship
/// with HQ: each is written once, when its note is missing.
extension AppModel {
    /// What Claude Code adds from a hook whole: past it, Claude gets a file path and a 2,000-character preview (2026-11-11).
    static let hookTextLimit = 10_000
    /// A role's text that reaches its session whole, beside HQ's own lines; the role editor warns near it.
    static let roleTextLimit = 8_000

    /// A new role, its name unique: "New Role", "New Role 2"…
    @discardableResult
    func newRole(named name: String = "New Role", color: LabelColor? = nil, line: String = "", text: String = "", model: String? = nil, effort: String? = nil) -> RoleItem {
        let base = RoleItem.clean(name).isEmpty ? "New Role" : RoleItem.clean(name)
        var unique = base
        var count = 1
        while role(named: unique) != nil || vault?.hasRoleNote(unique) == true {
            count += 1
            unique = "\(base) \(count)"
        }
        var role = RoleItem(name: unique, color: color ?? LabelColor.automatic(unique), line: line, text: text,
                            builtin: RoleItem.isShipped(unique), modified: .now)
        (role.model, role.effort) = (model, effort)
        if let vault {
            do {
                role = try vault.create(role)
            } catch {
                report { throw error }
                return role
            }
            wrote(role.path)
        }
        roles.append(role)
        sortRoles()
        registerUndo("New Role") { $0.deleteRole(unique) }
        return role
    }

    /// An edit to a role: its name, color, line or text. A new name renames its note and follows to the sessions that have it.
    func changeRole(_ name: String, _ actionName: String = "Edit Role", _ change: (inout RoleItem) -> Void) {
        guard let index = roles.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        let old = roles[index]
        var role = old
        change(&role)
        role.name = RoleItem.clean(role.name)
        role.path = old.path
        let renamed = role.name != old.name
        let sameName = role.name.caseInsensitiveCompare(old.name) == .orderedSame
        guard role != old, !role.name.isEmpty, sameName || (self.role(named: role.name) == nil && vault?.hasRoleNote(role.name) != true) else { return }
        role.modified = .now
        role.builtin = RoleItem.isShipped(role.name)
        if let vault, let path = old.path {
            do {
                if renamed {
                    role = try vault.rename(role, from: path)
                } else {
                    try vault.save(role)
                }
            } catch {
                report { throw error }
                return
            }
            wrote(path)
            wrote(role.path)
        }
        roles[index] = role
        if renamed { renameRole(from: old.name, to: role.name) }
        sortRoles()
        let now = role.name
        registerUndo(actionName) { model in model.changeRole(now, actionName) { $0 = old } }
    }

    /// Delete: the note goes to the Trash, with Undo. Sessions that had it keep the text they started with, not the chip.
    /// A note that stays keeps the role (`tell`: an alert).
    @discardableResult
    func deleteRole(_ name: String, tell: Bool = true) -> NoteStayed? {
        guard let role = role(named: name) else { return nil }
        let trashed: URL?
        do {
            trashed = try trash(role.path)
        } catch {
            if tell { tellNoteStayed("Role \(role.name)", error, stays: "Roles") }
            return error
        }
        roles.removeAll { $0.name == role.name }
        registerUndo("Delete Role") { model in
            model.untrash(trashed, to: role.path)
            if model.role(named: role.name) == nil {
                model.roles.append(role)
                model.sortRoles()
            }
            model.registerUndo("Delete Role") { $0.deleteRole(role.name) }
        }
        return nil
    }

    /// Restore Default: a role that ships with HQ gets its text, line and color back.
    func restoreDefault(_ name: String) {
        guard let shipped = RoleItem.defaults.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        changeRole(name, "Restore Default") { role in
            role.line = shipped.line
            role.text = shipped.text
            role.color = shipped.color
            (role.model, role.effort) = (shipped.model, shipped.effort)
        }
    }

    /// Whether a role that ships with HQ was changed since: Restore Default shows.
    func isChangedDefault(_ role: RoleItem) -> Bool {
        RoleItem.defaults.first { $0.name.caseInsensitiveCompare(role.name) == .orderedSame }
            .map { $0.text != role.text || $0.line != role.line || $0.color != role.color || $0.model != role.model || $0.effort != role.effort } ?? false
    }

    /// The open sessions that have a role, in the grid's order.
    func sessions(withRole name: String) -> [SessionItem] {
        gridSessions.filter { $0.role?.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Leader and Worker, each written once to the vault when its note is missing: one the user deleted stays deleted. A
    /// vault without a roles folder, new or made again at the same path, gets them whatever was written before (T-1154).
    func writeShippedRoles() {
        guard let vault else { return }
        let before = Set(Prefs.shippedRoles.value)
        let fresh = !FileManager.default.fileExists(atPath: vault.rolesDirectory.path)
        var written = before
        for shipped in RoleItem.defaults {
            let path = vault.rolesDirectory.appending(path: "\(shipped.name).md").path
            guard written.insert(path).inserted || fresh, role(named: shipped.name) == nil, !vault.hasRoleNote(shipped.name) else { continue }
            do {
                var role = try vault.create(shipped)
                role.modified = role.path.map { Vault.modified(URL(fileURLWithPath: $0)) } ?? .now
                wrote(role.path)
                roles.append(role)
            } catch {
                report { throw error }
            }
        }
        guard written != before else { return }
        Prefs.shippedRoles.value = written.sorted()
        sortRoles()
    }

    private func renameRole(from old: String, to new: String) {
        for var session in sessions where session.role?.caseInsensitiveCompare(old) == .orderedSame {
            session.role = new
            put(session)
        }
    }

    /// Leader and Worker first, then by name.
    func sortRoles() {
        let shipped = RoleItem.defaults.map(\.name)
        let sorted = roles.sorted { a, b in
            let x = shipped.firstIndex(of: a.name) ?? shipped.count, y = shipped.firstIndex(of: b.name) ?? shipped.count
            return (x, a.name.lowercased()) < (y, b.name.lowercased())
        }
        if sorted != roles { roles = sorted }
    }
}

nonisolated extension RoleItem {
    /// The roles that ship with HQ.
    static let defaults: [RoleItem] = [
        RoleItem(name: "Leader", color: .indigo, line: "Leads a story and keeps its task tree small and current. Never writes the code.", text: leaderText,
                 model: "opus", effort: "xhigh", builtin: true),
        RoleItem(name: "Worker", color: .brown, line: "Works on one task and reports to its leader.", text: workerText,
                 model: "opus", effort: "high", builtin: true),
    ]

    static func isShipped(_ name: String) -> Bool {
        defaults.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// A name a note can have: trimmed, no slash, colon or leading dot.
    static func clean(_ name: String) -> String {
        var clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .components(separatedBy: .newlines).joined(separator: " ")
        while clean.hasPrefix(".") { clean.removeFirst() }
        return clean.trimmingCharacters(in: .whitespaces)
    }

    static let leaderText = """
        You lead a story: the task you were given and everything under it. Workers do the work; you keep it moving and keep its tree clean. You don't write code.

        The tree is the user's map of the work: few tasks, each worth seeing on its own.
        - Titles: a few words saying what it delivers ("Dedup layers on push"). No status, dates, keys or explanations.
        - Details go in descriptions, not in more tasks: a step, a finding or a follow-up is a line there. Keep every description current: goal, Done when, Status.
        - A bug found while working becomes a task right away, under the story being worked on, and is not fixed unasked.
        - Links stay current: every PR, Slack thread, file, artifact or page the work uses or makes is linked to its task when it appears (`hq task link`), and unlinked when it no longer applies.
        - Blocked tells the user what to do. A task is blocked the moment it can't move without someone: a PR to merge, a decision from the user or another person, an answer, another task. The reason says who and what ("Merge #418", "Decide: keep the old scope?", "Storage team reviews #92"): `hq task block T-n "…"`, or `hq task link T-n --blocked-by T-m`. Unblock it the moment it moves.
        - Adding, splitting, merging or removing a task: ask the user first, with your reason, unless they asked for it.

        Running it:
        - Read it whole first: `hq task show T-n --deep`, its files, PRs and Slack threads.
        - Start a Worker on each task that can move now: `hq session new "T-n Title" --task T-n --role Worker`.
        - A trivial task (a typo, a one-line fix, a doc line): start its Worker with `--model opus --effort medium`.
        - Check what a Worker reports against the task's Done when, its PR and its checks, then update the task.
        - Answer Workers from what you know.

        Keeping it cheap:
        - A Worker whose task is done: check its work, then close it at once (`hq session close <id>`): an idle one still holds its context. `hq ctx` lists your sessions, closed ones too.
        - A new task gets a fresh Worker. Resume a closed one (`hq session resume <id>`) only when its task needs that history.
        - Before giving a Worker work unrelated to what it did, clear it (`hq session clear <id>`): same card, name and role, an empty context. Its task not done stays on it: move that to the new Worker or close it out first.

        Asking the user:
        - Use AskUserQuestion: it shows in HQ as a session that asks, its face in the toolbar. For decisions only they can make, plans to approve, mockups to pick and "should I start?". Never end a turn with a question in text. Up to 4 per call, your recommendation first; every open question at once.
        - An open question stops only what depends on it: start the Workers that can move before you ask.
        - Every wait on the user reaches them: a turn that leaves you waiting on them ends with AskUserQuestion when they decide, or `hq ping` when they have to do something (try, restart, review, merge, step away, unlock). News that needs nothing from them goes in the task's Status. Never text alone.
        """

    static let workerText = """
        You work on one task for your leader, the session that started you (`hq ctx` names it). You report to it, not to the user.

        - Own the outcome: before you build, check the ask against the task goal (a flaw, a missed case, a simpler way) and tell your leader, with your recommendation.
        - Look past the instance: the same bug elsewhere, the check that would have caught it, a doc the change makes wrong. Inside your task, fix it; outside, it's a bug found while working (below).
        - Checks: while building, run only the ones your change touches; the full suite once when your task is done.
        - Keep your task current: doing when you start (done stays with your leader), Done when ticked, Status rewritten, every PR, file, artifact or Slack thread you make or use linked (`hq task link`). Its title and place in the tree stay as they are.
        - Blocked the moment you can't go on without someone: `hq task block T-n "who and what"`, then tell your leader. Unblock it when it moves.
        - A bug found while working becomes a task right away, under the story being worked on (`hq task add "…" --parent T-n`), not fixed unasked; tell your leader.
        - Create, split or remove no other task. More work or a follow-up: tell your leader, who decides.
        - Message your leader (SendMessage, to its name) each time your task moves: what changed, what's next.
        - Need a decision: ask your leader first; it asks the user when it can't answer.
        - Done: tell your leader what to check and what you are unsure of, and stop.
        """
}

extension AppModel {
    /// Roles, a role picked: from the Sessions header, or Edit Roles… over the form (Back returns to it).
    func openRoles(_ name: String? = nil, push: Bool = false) {
        selectedRole = role(named: name)?.name ?? pickedRole?.name ?? roles.first?.name
        open(.roles, push: push)
    }

    /// The role picked in the Roles modal.
    var pickedRole: RoleItem? { role(named: selectedRole) }

    func pickRole(_ name: String) {
        guard selectedRole != name else { return }
        saveModalEdits()
        selectedRole = name
    }

    /// ↑ ↓ in the list.
    func moveRoleSelection(by step: Int) {
        guard !roles.isEmpty else { return }
        let index = roles.firstIndex { $0.name == pickedRole?.name } ?? (step > 0 ? -1 : roles.count)
        pickRole(roles[min(max(index + step, 0), roles.count - 1)].name)
    }

    /// The picked role's name, line or text in place (a double-click, Edit, ⌘E).
    func beginRoleEdit(_ field: RoleEdit.Field, fresh: Bool = false) {
        guard let role = pickedRole else { return }
        saveModalEdits()
        let value = switch field {
        case .name: role.name
        case .line: role.line
        case .text: role.text
        }
        roleEdit = RoleEdit(role: role.name, field: field, base: value, text: value, fresh: fresh)
    }

    /// The edit kept: by Save, Return, Escape in the text, ⌘Return, or leaving it. A new name follows to the selection.
    func commitRoleEdit() {
        guard let edit = roleEdit else { return }
        roleEdit = nil
        let value = edit.field == .text ? edit.text : edit.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value != edit.base else { return }
        switch edit.field {
        case .name:
            guard !value.isEmpty else { return }
            changeRole(edit.role, "Rename Role") { $0.name = value }
            if let renamed = role(named: value) { selectedRole = renamed.name }
        case .line: changeRole(edit.role, "Edit Role") { $0.line = value }
        case .text: changeRole(edit.role, "Edit Role") { $0.text = value }
        }
    }

    /// Return or Escape in the editor: kept, and a New Role just named goes on to its text.
    func finishRoleEdit() {
        let fresh = roleEdit.map { $0.fresh && $0.field == .name } ?? false
        commitRoleEdit()
        // Once the name's field is gone: the editor takes the keyboard it gave up.
        if fresh, pickedRole?.text.isEmpty == true { DispatchQueue.main.async { [weak self] in self?.beginRoleEdit(.text) } }
    }

    func cancelRoleEdit() { roleEdit = nil }

    /// Escape in a name or a line: dropped, but a New Role's first name is kept and goes on to its text.
    func escapeRoleEdit() {
        if roleEdit?.fresh == true { finishRoleEdit() } else { cancelRoleEdit() }
    }

    /// A checkbox in a role's text ticks in place, as a task's description's (T-469 item 8). One Undo.
    func toggleRoleCheckbox(_ name: String, at index: Int) {
        guard let text = role(named: name)?.text, let toggled = Markdown.toggleTask(text, at: index) else { return }
        changeRole(name, "Tick Checkbox") { $0.text = toggled }
    }

    /// New Role: at its place in the list, its name edited at once.
    func addRole() {
        saveModalEdits()
        let role = newRole()
        selectedRole = role.name
        // Once the click that made it is done: the list takes the keyboard on a click, and would keep it from the field.
        DispatchQueue.main.async { [weak self] in self?.beginRoleEdit(.name, fresh: true) }
    }

    /// Delete (Undo brings it back); the role after it is picked, else the one before.
    func deleteRole(_ name: String, picking: Bool) {
        guard let index = roles.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        if roleEdit?.role == roles[index].name { roleEdit = nil }
        deleteRole(name)
        if picking { selectedRole = roles.indices.contains(index) ? roles[index].name : roles.last?.name }
    }

    /// "Role Leader: Leads a story…", for Copy.
    func line(ofRole role: RoleItem) -> String {
        ItemLine.line("Role", role.name, role.line)
    }

    /// A session picked from a modal: the modal closes and the page selects its card, its team open when it's inside one.
    func revealSession(_ id: SessionItem.ID) {
        guard session(id) != nil else { return }
        closeModal()
        selectSession(id)
        selectSection(.sessions)
        scrollTarget = PageSection.id(.sessions)
    }
}

/// A role's name, line or text while the Roles modal edits it in place.
struct RoleEdit: Hashable {
    enum Field: Hashable { case name, line, text }
    var role: String
    var field: Field
    /// The value when the edit began: unchanged, nothing is written.
    var base: String
    var text: String
    /// A New Role's first name: its text is edited next.
    var fresh = false
}
