import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// Every item's menu in the plan's order (T-540, DESIGN.md §18 Context menus): a sibling that drifts fails.
extension SelfTest {
    static func menuChecks(_ model: AppModel) {
        let tree = model.taskTree
        let open = model.tasks.filter { $0.status != .done && !$0.blocked }
        let made = open.contains { tree.parent(of: $0.id) == nil && !tree.children(of: $0.id).isEmpty } ? nil
            : model.addTask(status: .todo, title: "A story for its menu").map { story in model.addSubtask(to: story.id, title: "Its step"); return story }
        if let story = made ?? open.first(where: { tree.parent(of: $0.id) == nil && !tree.children(of: $0.id).isEmpty }) {
            menu("a task's menu", TaskMenu(ids: [story.id]), model, ["Open", "Open in Obsidian", "Start Session…", "Add Subtask", "—", "Status ▸", "Project ▸",
                 "Links ▸", "—", "Show ▸", "Remind Me…", "Copy", "—", "Archive", "Delete"])
            menu("its Show menu", TaskMenu(ids: [story.id]), model, ["Description", "Subtasks", "Only Blocked and Doing"], in: "Show")
            menu("its Links menu", TaskMenu(ids: [story.id]), model, ["Link…", "—", "Blocked By ▸", "After ▸", "—", "Block…"], in: "Links")
        } else {
            check("the seed has an open story with subtasks", false)
        }
        // A project made in Settings › Projects, on no item yet, is a choice too (T-1067).
        if let task = require("an open task in the seed", open.first) {
            model.setLinks("Settings Only", folders: [])
            let titles = submenuTitles(TaskMenu(ids: [task.id]), model, "Project")
            check("a task's Project menu lists a project made in Settings", titles.contains("Settings Only"), titles.joined(separator: " | "))
            model.deleteProject("Settings Only", into: nil)
        }
        // T-760: a Blocked task's reason is edited from its menu too.
        if let task = open.first {
            model.block(task.id, reason: "Menus")
            menu("a Blocked task's Links menu", TaskMenu(ids: [task.id]), model, ["Link…", "—", "Blocked By ▸", "After ▸", "—", "Edit Reason…", "Unblock"],
                 in: "Links")
            model.unblock(task.id)
        } else {
            check("the seed has an open task", false)
        }
        // The seed's subtask, or the step of the story made above.
        if let subtask = require("an open subtask", model.tasks.first { $0.status != .done && !$0.blocked && model.taskTree.parent(of: $0.id) != nil }) {
            menu("a subtask's menu: no Archive", TaskMenu(ids: [subtask.id]), model, ["Open", "Open in Obsidian", "Start Session…", "Add Subtask", "—", "Status ▸",
                 "Project ▸", "Links ▸", "—", "Show ▸", "Remind Me…", "Copy", "—", "Delete"])
        }
        let tops = open.filter { tree.parent(of: $0.id) == nil }.prefix(2).map(\.id)
        if let tops = require("two open tasks at the top", tops.count == 2 ? tops : nil) {
            menu("several tasks' menu", TaskMenu(ids: tops), model, ["Status ▸", "Project ▸", "—", "Show ▸", "Copy", "—", "Archive 2", "Delete 2 Tasks"])
        }
        if let session = model.gridRoots.first(where: { $0.isRunning && $0.tty != nil && $0.startTrouble == nil && model.team(of: $0.id).isEmpty }) {
            menu("a running session's menu", SessionMenu(session: session), model, ["Focus", "Restart Session", "Clear Conversation", "Start ▸", "—", "Rename…", "Model ▸",
                 "Effort ▸", "Role ▸", "Team ▸", "Project ▸", "—", "Copy ▸", "—", "Close Session"])
            menu("its Copy menu", SessionMenu(session: session), model, ["Copy", "Copy Resume Command", "Copy Session ID"], in: "Copy")
        } else {
            check("the seed has a running session alone on its card", false)
        }
        if let closed = require("a closed session at the top of its tree", model.sessions.first(where: { !$0.isRunning && $0.startTrouble == nil && model.sessionTree.parent(of: $0.id) == nil })) {
            menu("a closed session's menu", SessionMenu(session: closed), model, ["Resume", "Start ▸", "—", "Rename…", "Team ▸", "Project ▸", "—", "Copy ▸"])
        }
        if let item = require("a PR or an issue outside the inbox, as a reply is", model.github?.items.first(where: { !model.inInbox($0) })) {
            let titles = submenuTitles(PullRequestMenu(item: item), model, nil)
            check("a reply's menu: no Dismiss nor Bring Back, Mark as Read takes it out (2026-12-08, Co)",
                  !titles.contains("Dismiss") && !titles.contains("Bring Back"), titles.joined(separator: " | "))
        }
        // Dismiss on every PR the user wrote or reviews, in every group, and Bring Back once it's away (2026-12-08, Co).
        let filter = model.settings.prFilter
        model.settings.prFilter = .all
        let inbox = model.prInbox(searched: false)
        for group in [PRGroupKind.review, .fix, .merge, .waitingReview, .waiting, .drafts] {
            guard let pr = inbox[group]?.first?.first else { continue }
            let read = !model.newActivity(pr).isEmpty ? ["Mark as Read"] : model.canMarkUnread(pr) ? ["Mark as Unread"] : []
            let rows = { (words: String) in ["Open", "Open on GitHub", "Start Review Session…", words] + read + ["—", "Link to Task…", "Link to Session ▸",
                                             "—", "Snooze ▸", "Copy ▸"] }
            menu("a PR in \(group.title): Dismiss", PullRequestMenu(item: pr), model, rows("Dismiss"))
            model.dismissReview(pr.url)
            menu("dismissed from \(group.title), Bring Back", PullRequestMenu(item: pr), model, rows("Bring Back"))
            model.bringBackReview(pr.url)
        }
        check("the seed has a PR in Review, Fix, Merge, Waiting for review, Waiting on others and Drafts",
              [PRGroupKind.review, .fix, .merge, .waitingReview, .waiting, .drafts].allSatisfy { inbox[$0]?.isEmpty == false },
              [PRGroupKind.review, .fix, .merge, .waitingReview, .waiting, .drafts].filter { inbox[$0]?.isEmpty != false }.map(\.title).joined(separator: ", "))
        model.settings.prFilter = filter
        if let own = model.ownPullRequests.first {
            menu("a PR's chip on a task: Dismiss", LinkMenu(route: .github(own.url)), model, ["Open", "Open on GitHub", "Start Review Session…", "Dismiss",
                 "—", "Snooze ▸", "Copy ▸"])
            model.dismissReview(own.url)
            menu("its chip once dismissed: Bring Back", LinkMenu(route: .github(own.url)), model, ["Open", "Open on GitHub", "Start Review Session…",
                 "Bring Back", "—", "Snooze ▸", "Copy ▸"])
            model.bringBackReview(own.url)
            let times = ReminderTime.Preset.available(now: model.now).map(\.title) + ["—", "Custom…"]
            menu("Snooze ▸ on a PR: the When picker's times, then Custom… (2026-12-08, Co)", PullRequestMenu(item: own), model, times, in: "Snooze")
            menu("Snooze ▸ on its chip: the same", LinkMenu(route: .github(own.url)), model, times, in: "Snooze")
        } else {
            check("the seed has a PR of the user's", false)
        }
        // Its own file on a task: one left by another check isn't to be counted on (T-909).
        if let task = model.tasks.first?.id, let file = model.addFile(title: "Menu note", task: task) {
            let pin = model.output(.file(file.id))?.pinned == true ? "Unpin" : "Pin"
            menu("a file's menu", OutputMenu(route: .file(file.id)), model, ["Open", "Open in Obsidian", "—", "Link to Task…", pin, "—",
                 "Remind Me…", "Copy", "—", "Delete"])
            menu("a file's chip on its task", LinkMenu(route: .file(file.id), task: task), model, ["Open", "Open in Obsidian", "—",
                 "Remind Me…", "Copy", "—", "Unlink from T-\(task)", "Delete"])
            menu("a file's row in a session's window: no Unlink", LinkMenu(route: .file(file.id)), model, ["Open", "Open in Obsidian", "—",
                 "Remind Me…", "Copy", "—", "Delete"])
            model.deleteFile(file.id)
        } else {
            check("a task and a file on it for their menus", false)
        }
        if let artifact = require("an artifact in the seed", model.artifacts.first) {
            let pin = model.output(.artifact(artifact.id))?.pinned == true ? "Unpin" : "Pin"
            menu("an artifact's menu", OutputMenu(route: .artifact(artifact.id)), model, ["Open", "Open in Browser", "—", "Link to Task…", pin,
                 "—", "Remind Me…", "Copy ▸", "—", "Remove from HQ"])
        }
        if let role = require("a role as it ships", model.roles.first(where: { !model.isChangedDefault($0) })) {
            menu("a role's menu", RoleMenu(role: role), model, ["Edit", "Open in Obsidian", "—", "Rename", "Color ▸", "—", "Copy", "—", "Delete"])
        }
        if let task = require("a task in the seed", model.tasks.first) {
            let linked = model.remind("Menu reminder", at: model.now, links: [ModalRoute.task(task.id).selectionKey])
            let bare = model.remind("Bare reminder", at: model.now)
            menu("a reminder's menu", ReminderMenu(notice: linked), model, ["Open", "Edit…", "—", "Done", "Later ▸", "—", "Copy", "—", "Delete"])
            menu("a reminder on nothing: no Open", ReminderMenu(notice: bare), model, ["Edit…", "—", "Done", "Later ▸", "—", "Copy", "—", "Delete"])
            model.removeNotice(linked.id)
            model.removeNotice(bare.id)
        }
    }

    /// Its titles, a separator as "—" and a submenu as "Title ▸"; `in` reads that submenu's.
    static func menu(_ name: String, _ view: some View, _ model: AppModel, _ expected: [String], in submenu: String? = nil) {
        let titles = submenuTitles(view, model, submenu)
        check("\(name) in order", titles == expected, titles.joined(separator: " | "))
    }

    /// A menu's titles, or its submenu's.
    private static func submenuTitles(_ view: some View, _ model: AppModel, _ submenu: String?) -> [String] {
        let menu = NSHostingMenu(rootView: view.environment(model))
        menu.update()
        let shown = submenu.map { title in menu.items.first { $0.title == title }?.submenu ?? NSMenu() } ?? menu
        shown.update()
        return shown.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "—" : $0.hasSubmenu ? "\($0.title) ▸" : $0.title }
    }

    /// The menu bar's Session menu has everything a running session's context menu has (DESIGN.md §18): Model ▸, Effort ▸
    /// and Role ▸ with the same choices, checked and on alike (T-694).
    static func sessionMenuBarChecks(_ model: AppModel) async {
        guard let bar = NSApp.mainMenu?.items.first(where: { $0.title == "Session" })?.submenu else { return check("the menu bar has a Session menu", false) }
        let running = model.sessions.filter { $0.isRunning && $0.tty != nil }
        guard !running.isEmpty else { return check("the seed has running sessions for the Session menu", false) }
        // The context menu's names where the menu bar's say more.
        let renamed = ["Child Session…": "Start Child Session…", "From Its History…": "Start Session from Its History…", "Copy": "Copy Session"]
        let runMenus: Set = ["Model", "Effort", "Role"]
        /// Each item a click acts on: inside Model, Effort or Role by its path, with its check and whether its submenu is on.
        func leaves(_ menu: NSMenu, under run: NSMenuItem? = nil) -> [String: String] {
            menu.update()
            var found: [String: String] = [:]
            for item in menu.items where !item.isHidden && !item.isSeparatorItem {
                if let sub = item.submenu {
                    found.merge(leaves(sub, under: runMenus.contains(item.title) ? item : run)) { first, _ in first }
                } else if let run {
                    found["\(run.title) ▸ \(item.title)"] = "\(item.state == .on ? "checked" : "-") \(run.isEnabled && item.isEnabled ? "on" : "off")"
                } else {
                    found[renamed[item.title] ?? item.title] = ""
                }
            }
            return found
        }
        let (selected, selectedTasks, team) = (model.selectedSession, model.selectedTasks, model.openTeam)
        model.selectedTasks = []
        for session in running.prefix(3) {
            model.selectedSession = session.id
            let context = leaves(NSHostingMenu(rootView: SessionMenu(session: session).environment(model)))
            var shown: [String: String] = [:]
            var missing: [String] = []
            await expect("the Session menu has what \(session.name)'s context menu has (\(model.canChangeRun(session) ? "it takes a change" : "busy"))", {
                bar.delegate?.menuNeedsUpdate?(bar)
                shown = leaves(bar)
                missing = context.filter { shown[$0.key] != $0.value }.map { "\($0.key) \($0.value) ≠ \(shown[$0.key] ?? "none")" }.sorted()
                let off = context.values.filter { $0.hasSuffix("off") }.count
                return missing.isEmpty && context.keys.contains { $0.hasPrefix("Role ▸") } && (off == 0) == model.canChangeRun(session)
            }(), missing.joined(separator: " | "))
        }
        model.selectedSession = selected
        model.selectedTasks = selectedTasks
        // Selecting a session in a folded team opened it on the grid.
        model.openTeam = team
    }
}

extension SelfTest {
    /// The menu bar shows HQ's ring and dot): a template at rest, orange while something needs the user.
    static func menuBarChecks() {
        func ink(_ image: NSImage, _ x: Int, _ y: Int) -> CGFloat {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: [.ctm: AffineTransform(scale: 2)]) else { return 0 }
            return NSBitmapImageRep(cgImage: cg).colorAt(x: x * cg.width / 18, y: y * cg.height / 18)?.alphaComponent ?? 0
        }
        let quiet = MenuBarIcon.mark(color: nil)
        let needs = MenuBarIcon.mark(color: Ink.attention.mark.ns)
        // In an 18 pt square: the ring's right side at (15, 9), the dot at (5, 5), nothing at the center.
        check("the menu bar mark is HQ's ring and dot, not a bell", ink(quiet, 15, 9) > 0.5 && ink(quiet, 5, 5) > 0.5 && ink(quiet, 9, 9) < 0.1,
              "ring \(ink(quiet, 15, 9)), dot \(ink(quiet, 5, 5)), center \(ink(quiet, 9, 9))")
        check("a template at rest, orange while something needs the user", quiet.isTemplate && !needs.isTemplate)
        let count = MenuBarIcon.countTitle(3)
        check("its count is drawn orange, never in the menu bar's dark text", count.string == "3"
              && (count.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == Ink.attention.mark.ns)
    }

    /// Settings › Keys and the menus agree both ways: it lists every menu shortcut, and each ⌘ key it lists under Everywhere is a menu's.
    static func keysChecks() {
        // The system adds these to the Edit menu itself.
        let system: Set<Selector?> = [NSSelectorFromString("orderFrontCharacterPalette:"), NSSelectorFromString("startDictation:")]
        func shortcut(_ item: NSMenuItem) -> String? {
            guard !item.keyEquivalent.isEmpty, !system.contains(item.action) else { return nil }
            let key = item.keyEquivalent
            var flags = item.keyEquivalentModifierMask
            if key.count == 1, key.uppercased() == key, key.lowercased() != key { flags.insert(.shift) }
            let names: [String: String] = ["\r": "Return", "\u{7f}": "⌫", "\u{8}": "⌫", "-": "−",
                                           String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!): "↑",
                                           String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!): "↓"]
            let mods = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { flags.contains($0.0) }.map(\.1).joined()
            return mods + (names[key] ?? key.uppercased())
        }
        var menus: [String: String] = [:]
        // Hidden items too: a second key for one command (Quick Open's ⌘P) is a hidden item.
        var hidden: Set<String> = []
        func walk(_ menu: NSMenu) {
            menu.update()
            for item in menu.items {
                if let key = shortcut(item) { if item.isHidden || item.isAlternate { hidden.insert(key) } else { menus[key] = item.title } }
                if let sub = item.submenu { walk(sub) }
            }
        }
        if let main = NSApp.mainMenu { walk(main) }
        func tokens(_ list: [(String, String)]) -> Set<String> {
            Set(list.flatMap { $0.1.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init) })
        }
        // The Mac's own: every app has them, Settings › Keys doesn't repeat them.
        let standard: Set<String> = ["⌘Q", "⌘H", "⌥⌘H", "⌘W", "⌥⌘W", "⌘M", "⌘C", "⌘X", "⌘V", "⌥⇧⌘V", "⌘A", "⌘Z", "⇧⌘Z", "⌘,", "⌃⌘F", "⌘?"]
        let listed = tokens(KeysSettings.all)
        let unlisted = menus.filter { !standard.contains($0.key) && !listed.contains($0.key) }.map { "\($0.value) \($0.key)" }.sorted()
        check("Settings › Keys lists every menu shortcut (\(menus.count) in the menus)", !menus.isEmpty && unlisted.isEmpty, unlisted.joined(separator: ", "))
        // App.swift's key monitor: second keys for Quick Open and Zoom In.
        let monitored: Set<String> = ["⌘P", "⌘="]
        let missing = tokens(KeysSettings.keys).filter { $0.contains("⌘") && menus[$0] == nil && !hidden.contains($0) && !monitored.contains($0) }.sorted()
        check("each ⌘ key Settings › Keys lists is in a menu", missing.isEmpty, missing.joined(separator: ", "))
    }
}
