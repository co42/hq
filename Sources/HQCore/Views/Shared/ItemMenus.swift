import AppKit
import HQKit
import SwiftUI

// Every item's menu, one builder per kind: its right-click menu and its window's ⋯ (DESIGN.md §18 Context menus).
// Four groups at most: create or go · set · view, remind, copy · remove.

/// A picker a menu item opens: the menu's host shows it in a popover, else the outline under the task's row.
enum MenuPick: Identifiable {
    case link(Int)
    case hold(Int, HoldKind)
    case newProject([Int])
    case linkToTask(ModalRoute)

    var id: String {
        switch self {
        case .link(let id): "link:\(id)"
        case .hold(let id, let kind): "hold:\(id):\(kind)"
        case .newProject(let ids): "project:\(ids)"
        case .linkToTask(let route): "task:\(route.selectionKey)"
        }
    }
}

/// Shows a menu's picker; one host's stays the same for its views.
struct MenuPicker: Equatable {
    let show: (MenuPick) -> Void

    static func == (_: MenuPicker, _: MenuPicker) -> Bool { true }
}

extension EnvironmentValues {
    /// Where a menu's pickers open: set by the view that hosts the menu.
    @Entry var menuPick: MenuPicker?
}

extension View {
    /// Hosts the pickers its menus open, in a popover under it.
    func menuPicks() -> some View { modifier(MenuPicks()) }
}

private struct MenuPicks: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var pick: MenuPick?

    func body(content: Content) -> some View {
        content
            .environment(\.menuPick, MenuPicker { pick = $0 })
            .popover(item: $pick, arrowEdge: .bottom) { shown in
                Group {
                    switch shown {
                    case .link(let id): LinkPicker(task: id) { pick = nil }
                    case .hold(let id, let kind): HoldPicker(task: id, kind: kind) { pick = nil }
                    case .newProject(let ids):
                        NewProjectField { name in
                            pick = nil
                            if let name { for id in ids { model.setProject(id, name) } }
                        }
                    case .linkToTask(let route): TaskFinder { model.link(route, to: $0); pick = nil }
                    }
                }
                .environment(model)
            }
    }
}

/// What every builder shares: its picker, and whether it shows in its item's own window.
private struct MenuContext {
    let model: AppModel
    let menuPick: MenuPicker?
    let modalRoute: ModalRoute?

    func pick(_ pick: MenuPick) {
        if let menuPick { menuPick.show(pick) } else { model.showPick(pick) }
    }

    /// The menu is its item's window's ⋯: Open would open what is open.
    func inOwnWindow(_ route: ModalRoute) -> Bool { modalRoute == route && model.modal == route }
}

private struct ContextReader<Content: View>: View {
    @ViewBuilder let content: (MenuContext) -> Content
    @Environment(AppModel.self) private var model
    @Environment(\.menuPick) private var menuPick
    @Environment(\.modalRoute) private var modalRoute

    var body: some View { content(MenuContext(model: model, menuPick: menuPick, modalRoute: modalRoute)) }
}

/// A choice in a menu, checked when it is the current one.
private func choice(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Toggle(title, isOn: Binding(get: { on }, set: { _ in action() }))
}

// MARK: Choices

/// Status ▸'s items: each status with its glyph, checked when every item has it.
struct StatusChoices: View {
    let current: [TaskStatus]
    let set: (TaskStatus) -> Void

    var body: some View {
        ForEach(TaskStatus.allCases) { status in
            Toggle(isOn: Binding(get: { !current.isEmpty && current.allSatisfy { $0 == status } }, set: { _ in set(status) })) {
                Label { Text(status.title) } icon: { Image(nsImage: TaskGlyphView.image(status)) }
            }
        }
    }
}

/// Project ▸'s items: none, every project (in use or made in Settings), checked when every item has it, then New Project….
struct ProjectChoices: View {
    let current: [String?]
    var none = "None"
    /// The names when the caller holds them (the menu bar's state); else every project.
    var names: [String]?
    let set: (String?) -> Void
    var newProject: (() -> Void)?
    /// Missing in the menu bar, which passes its names.
    @Environment(AppModel.self) private var model: AppModel?

    var body: some View {
        let names = names ?? model?.allProjects ?? []
        choice(none, !current.isEmpty && current.allSatisfy { $0 == nil }) { set(nil) }
        if !names.isEmpty { Divider() }
        ForEach(names, id: \.self) { name in
            choice(name, !current.isEmpty && current.allSatisfy { $0 == name }) { set(name) }
        }
        if let newProject {
            Divider()
            Button("New Project…", action: newProject)
        }
    }
}

/// Color ▸'s items: Automatic when the label has one, then each color with its swatch, the current one checked.
struct ColorChoices: View {
    /// Nil while it follows its name's own color.
    let current: LabelColor?
    var automatic = false
    let set: (LabelColor?) -> Void

    var body: some View {
        if automatic {
            choice("Automatic", current == nil) { set(nil) }
            Divider()
        }
        ForEach(LabelColor.allCases) { color in
            Toggle(isOn: Binding(get: { current == color }, set: { _ in set(color) })) { color.menuLabel }
        }
    }
}

extension LabelColor {
    /// Its name with its swatch, as menus and pickers show it.
    var menuLabel: some View { Label { Text(title) } icon: { Image(nsImage: swatch) } }
}

// MARK: Tasks

/// A task's menu, or what applies to several selected rows.
struct TaskMenu: View {
    let ids: [Int]
    @Environment(AppModel.self) private var model

    var body: some View {
        ContextReader { context in
            if ids.count > 1 {
                several(context)
            } else if let id = ids.first, let task = model.task(id) {
                one(task, context)
            }
        }
    }

    @ViewBuilder
    private func one(_ task: TaskItem, _ context: MenuContext) -> some View {
        let id = task.id
        let own = context.inOwnWindow(.task(id))
        let tree = model.taskTree
        let top = tree.parent(of: id) == nil
        let hasSubtasks = !tree.children(of: id).isEmpty
        OpenItems(route: .task(id), own: own)
        Button("Start Session…") { model.beginStart(task: id, push: own) }
        Button("Add Subtask") { if let added = model.addSubtask(to: id) { model.outlineFocus = .title(added.id, by: 0) } }
        Divider()
        statusMenu([task])
        projectMenu([task], context)
        Menu("Links") {
            Button("Link…") { context.pick(.link(id)) }
            Divider()
            holdMenu("Blocked By", task.blockedBy, task, .blockedBy, context)
            holdMenu("After", task.after, task, .after, context)
            Divider()
            if task.blocked {
                // In its window, the Blocked row's reason takes the keyboard.
                Button("Edit Reason…") {
                    if context.inOwnWindow(.task(id)) { model.reasonFocus = id } else { context.pick(.hold(id, .block)) }
                }
                Button("Unblock") { model.unblock(id) }
            } else {
                Button("Block…") { context.pick(.hold(id, .block)) }.disabled(task.status == .done)
            }
        }
        Divider()
        if !own {
            Menu("Show") {
                choice("Description", model.descriptionShownInOutline(id)) { model.toggleDescription(id) }
                if hasSubtasks {
                    let shown = model.settings.fold[id] != .hidden
                    choice("Subtasks", shown) { model.foldTasks([id], shown ? .hidden : .all) }
                    if top { choice("Only Blocked and Doing", model.settings.storyFilter.contains(id)) { model.filterStory(id) } }
                }
            }
        }
        Button("Remind Me…") { model.beginReminder(about: .task(id)) }
        Button("Copy") { model.copy([.task(id)]) }
        Divider()
        if top { Button("Archive") { model.archive([id]) } }
        Button("Delete") { model.deleteTasks([id]) }
    }

    /// Blocked By ▸ or After ▸: the tasks it waits on, checked (a click takes one off), then Add….
    private func holdMenu(_ title: String, _ others: [Int], _ task: TaskItem, _ kind: HoldKind, _ context: MenuContext) -> some View {
        Menu(title) {
            ForEach(others, id: \.self) { other in
                choice("T-\(other) \(model.task(other)?.title ?? "")", true) { model.removeLink(task.id, kind == .after ? .after : .blockedBy, other) }
            }
            if !others.isEmpty { Divider() }
            Button("Add…") { context.pick(.hold(task.id, kind)) }.disabled(task.status == .done)
        }
    }

    /// Several selected rows: what applies to all of them.
    @ViewBuilder
    private func several(_ context: MenuContext) -> some View {
        let tasks = ids.compactMap { model.task($0) }
        let ids = tasks.map(\.id)
        statusMenu(tasks)
        projectMenu(tasks, context)
        Divider()
        Menu("Show") {
            choice("Descriptions", ids.allSatisfy(model.descriptionShownInOutline)) { model.toggleDescriptions(ids) }
            let parents = ids.filter { !model.taskTree.children(of: $0).isEmpty }
            if !parents.isEmpty {
                let shown = parents.allSatisfy { model.settings.fold[$0] != .hidden }
                choice("Subtasks", shown) { model.foldTasks(parents, shown ? .hidden : .all) }
            }
        }
        Button("Copy") { model.copy(ids.map { .task($0) }) }
        Divider()
        if ids.allSatisfy({ model.taskTree.parent(of: $0) == nil }) { Button("Archive \(ids.count)") { model.archive(ids) } }
        Button("Delete \(ids.count) Tasks") { model.deleteTasks(ids) }
    }

    private func statusMenu(_ tasks: [TaskItem]) -> some View {
        Menu("Status") {
            StatusChoices(current: tasks.map(\.status)) { status in for task in tasks { model.setStatus(task.id, status) } }
        }
    }

    private func projectMenu(_ tasks: [TaskItem], _ context: MenuContext) -> some View {
        Menu("Project") {
            ProjectChoices(current: tasks.map(\.project), set: { name in for task in tasks { model.setProject(task.id, name) } },
                           newProject: { context.pick(.newProject(tasks.map(\.id))) })
        }
    }
}

// MARK: Sessions

/// A session's menu: a card's or a team row's context menu, a click on its face anywhere, its window's ⋯ (DESIGN.md §5, §10).
struct SessionMenu: View {
    let session: SessionItem
    /// From a task's faces: another session on that task.
    var task: Int?
    /// From a PR's face: another session on that PR.
    var pullRequest: GitHubItem?
    @Environment(AppModel.self) private var model

    var body: some View {
        let tree = model.sessionTree
        let top = tree.parent(of: session.id) == nil
        let team = model.team(of: session.id, in: tree)
        Button(session.isRunning ? "Focus" : "Resume") { model.open(session.id) }
        if session.isRunning {
            Button("Restart Session") { model.restartSession(session.id) }
                .disabled(model.promptBlocked(session) != nil)
                .help(model.promptBlocked(session) ?? "Quits its Claude and resumes it in the same tab, its conversation kept: it picks up a newly installed Claude Code")
            Button("Clear Conversation") { model.clearConversation(session.id) }
                .disabled(model.promptBlocked(session) != nil)
                .help(model.promptBlocked(session) ?? "Types /clear: it starts afresh on its card; Closed Sessions finds the conversation before by its search")
        }
        if session.startTrouble == .didntStart {
            Button("Start Again") { model.startAgain(session.id) }
        }
        Menu("Start") {
            Button("Child Session…") { model.beginStart(parent: session.id) }
                .disabled(!session.isRunning)
            Button("From Its History…") { model.beginStart(history: session.id) }
            if let task, let item = model.task(task) {
                Button("Another Session on \(item.key)…") { model.beginStart(task: task) }
            }
            if let pullRequest {
                Button("Another Session on \(pullRequest.reference)…") { model.beginStart(pullRequest: pullRequest) }
            }
        }
        Divider()
        Button("Rename…") { model.beginRename(session.id) }
            .disabled(model.renameBlocked(session) != nil)
            .help(model.renameBlocked(session) ?? (session.isRunning ? "Types /rename in its terminal: Claude's title and HQ's stay one" : "Renames it in HQ"))
        if session.isRunning { RunMenus(session: session) }
        Menu("Team") {
            if top && !team.isEmpty {
                Button(model.openTeam == session.id ? "Hide Its Sessions" : "Show Its Sessions") { model.toggleTeam(session.id) }
            }
            let choices = Set(model.moveUnderChoices(for: session.id))
            let rows = model.sessionRows.filter { choices.contains($0.session.id) }
            Menu("Move Under") {
                ForEach(rows, id: \.session.id) { row in
                    Button { model.setParent(session.id, to: row.session.id) } label: {
                        Label { Text(MenuAction.short(row.session.name)) } icon: { Image(nsImage: MenuBarMenu.face(row.session, depth: row.depth)) }
                    }
                }
            }
            .disabled(rows.isEmpty)
            Button("Make Root") { model.setParent(session.id, to: nil) }
                .disabled(top)
        }
        // Its own project, else its team's tasks and folder say (T-863): the Projects menu shows or hides it with that one.
        Menu("Project") {
            ProjectChoices(current: [session.project], none: "From Its Tasks and Folder") { model.setSessionProject(session.id, $0) }
        }
        Divider()
        Menu("Copy") {
            Button("Copy") { model.copy([.session(session.id)]) }
            Button("Copy Resume Command") { Pasteboard.copy(session.resumeCommand) }
            Button("Copy Session ID") { Pasteboard.copy(session.id) }
        }
        let closes = (session.isRunning && session.tty != nil) || session.startTrouble != nil
        let teamOpen = top && !team.isEmpty ? model.openSessions(ofTeam: session.id).count : 0
        if closes || teamOpen > 0 { Divider() }
        if closes {
            Button("Close Session") { model.closeSession(session.id) }
                .help(session.startTrouble == .notReporting ? "Removes the card; its Claude keeps running in its tab, where /exit quits it" : "")
        }
        if teamOpen > 0 {
            Button("Close Team (\(teamOpen) session\(teamOpen == 1 ? "" : "s"))…") { model.closeTeam(session.id) }
        }
    }
}

// MARK: Pull requests

/// A PR's or an issue's menu: its row in Pull Requests and its window's ⋯.
struct PullRequestMenu: View {
    let item: GitHubItem
    @Environment(AppModel.self) private var model

    var body: some View {
        ContextReader { context in
            let route = ModalRoute.github(item.url)
            OpenItems(route: route, own: context.inOwnWindow(route))
            ReviewItems(item: item, push: context.inOwnWindow(route))
            if !model.newActivity(item).isEmpty {
                Button("Mark as Read") { model.markGitHubRead(item.url) }
            } else if model.canMarkUnread(item) {
                Button("Mark as Unread") { model.markGitHubUnread(item.url) }
            }
            Divider()
            Button("Link to Task…") { context.pick(.linkToTask(route)) }
            if item.kind == .pullRequest, !model.gridSessions.isEmpty {
                Menu("Link to Session") {
                    ForEach(model.gridSessions) { session in
                        Button(session.name) { model.link(pullRequest: item.url, session: session.id) }
                    }
                }
            }
            Divider()
            if item.kind == .pullRequest {
                Menu("Snooze") { SnoozeItems(url: item.url) }
            } else {
                Button("Remind Me…") { model.beginReminder(about: route) }
            }
            CopyMenu(route: route)
        }
    }
}

/// Copy, plain, or Copy ▸ with Copy Link when the item has a link.
private struct CopyMenu: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        if let link = model.link(of: route) ?? route.address {
            Menu("Copy") {
                Button("Copy") { model.copy([route]) }
                Button("Copy Link") { Pasteboard.copy(link) }
            }
        } else {
            Button("Copy") { model.copy([route]) }
        }
    }
}

/// Open, unless it's the window's own item, then its way out of HQ: Open in Obsidian, in the Browser, on GitHub.
private struct OpenItems: View {
    let route: ModalRoute
    var own = false
    /// Pushed onto the window's back stack.
    var push = false
    @Environment(AppModel.self) private var model

    var body: some View {
        if !own { Button("Open") { model.open(route, push: push) } }
        if let outside = model.outsideTitle(route) { Button(outside) { model.openOutside(route) } }
    }
}

/// Snooze ▸ on a PR (2026-12-08, Co): the When picker's times, one click each, then Custom…, today's reminder sheet.
struct SnoozeItems: View {
    let url: String
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(ReminderTime.Preset.available(now: model.now), id: \.self) { preset in
            Button(preset.title) { model.snooze(pullRequest: url, preset) }
        }
        Divider()
        Button("Custom…") { model.beginReminder(about: .github(url)) }
    }
}

/// A PR's review: Start Review Session…, then Dismiss on one the user wrote or reviews, or Bring Back once it's away.
private struct ReviewItems: View {
    let item: GitHubItem
    var push = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Start Review Session…") { model.beginStart(pullRequest: item, push: push) }
        if model.canBringBack(item) {
            Button("Bring Back") { model.bringBackReview(item.url) }
        } else if model.canDismiss(item) {
            Button("Dismiss") { model.dismissReview(item.url) }
        }
    }
}

/// A note's Delete, an artifact's Remove from HQ; nothing for other items.
private struct RemoveItem: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        switch route {
        case .file(let id): Button("Delete") { model.deleteFile(id) }
        case .artifact(let url): Button("Remove from HQ") { model.removeArtifact(url) }
        default: EmptyView()
        }
    }
}

/// Whether a menu shows a remove item for the route.
private extension ModalRoute {
    var removable: Bool { switch self { case .file, .artifact: true; default: false } }
}

// MARK: Files and artifacts

/// A file's or an artifact's menu: its row in Files and its window's ⋯.
struct OutputMenu: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        ContextReader { context in
            let pinned = model.output(route)?.pinned ?? false
            OpenItems(route: route, own: context.inOwnWindow(route))
            Divider()
            Button("Link to Task…") { context.pick(.linkToTask(route)) }
            Button(pinned ? "Unpin" : "Pin") { model.setPinned(route, !pinned) }
            Divider()
            Button("Remind Me…") { model.beginReminder(about: route) }
            CopyMenu(route: route)
            Divider()
            RemoveItem(route: route)
        }
    }
}

/// A task's link, on its chip and its row in the task's window, and a session's output in its window: open it, its own actions,
/// unlink it from the task, delete it.
struct LinkMenu: View {
    let route: ModalRoute
    /// The task it is on; nil in a session window, where nothing unlinks.
    var task: Int?
    @Environment(AppModel.self) private var model

    var body: some View {
        let output: Bool = switch route { case .file, .artifact, .github: true; default: false }
        let github: GitHubItem? = if case .github(let url) = route { model.githubItem(url) } else { nil }
        switch route {
        case .web: Button("Open in Browser") { model.open(route) }
        case .slack: Button("Open in Slack") { model.open(route) }
        default: OpenItems(route: route, push: model.modal != nil)
        }
        if let github { ReviewItems(item: github, push: model.modal != nil) }
        Divider()
        if let github, github.kind == .pullRequest {
            Menu("Snooze") { SnoozeItems(url: github.url) }
        } else if output {
            Button("Remind Me…") { model.beginReminder(about: route) }
        }
        CopyMenu(route: route)
        let linked = task.map { model.isLinked(route, to: $0) } ?? false
        if linked || route.removable { Divider() }
        if linked, let task { Button("Unlink from \(model.task(task)?.key ?? "the Task")") { model.unlink(route, from: task) } }
        RemoveItem(route: route)
    }
}

// MARK: Reminders

/// A reminder's menu: its row's right-click and ⋯ in the reminders popover.
struct ReminderMenu: View {
    let notice: Notice
    @Environment(AppModel.self) private var model

    var body: some View {
        if let first = notice.links.lazy.compactMap(ModalRoute.init(key:)).first {
            Button("Open") {
                model.remindersShown = false
                model.open(first)
            }
        }
        Button("Edit…") { model.reminderEditing = notice.id }
        Divider()
        Button("Done") { model.setDone(notice.id, true) }
        Menu("Later") {
            ForEach(ReminderTime.Preset.available(now: model.now), id: \.self) { preset in
                Button(preset.title) { model.snooze(notice.id, until: ReminderTime.date(preset, now: model.now)) }
            }
        }
        Divider()
        Button("Copy") { Pasteboard.copy(notice.text) }
        Divider()
        Button("Delete") { model.removeNotice(notice.id) }
    }
}

// MARK: Archive and roles

/// An archived story's or task's menu: its card in the Archive and its window's ⋯.
struct ArchivedMenu: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        ContextReader { context in
            let story = (model.archiveShown?.index ?? ArchiveStore.shared.current)?.entry(id)?.root ?? id
            OpenItems(route: .archivedTask(id), own: context.inOwnWindow(.archivedTask(id)), push: true)
            // A subtask goes back, and goes, with its story: the item names the story.
            Button(story == id ? "Unarchive" : "Unarchive T-\(String(story))") { model.unarchiveFromWindow(story) }
            Divider()
            Button("Copy") { model.copy([.archivedTask(id)]) }
            Divider()
            Button(story == id ? "Delete" : "Delete T-\(String(story))") { model.deleteArchived(story) }
        }
    }
}

/// A role's menu: its row and the Roles window's ⋯.
struct RoleMenu: View {
    let role: RoleItem
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Edit") { model.pickRole(role.name); model.beginRoleEdit(.text) }
        Button("Open in Obsidian") { model.openInObsidian(role.path) }.disabled(role.path == nil)
        Divider()
        Button("Rename") { model.pickRole(role.name); model.beginRoleEdit(.name) }
        RoleColorMenu(role: role)
        Divider()
        Button("Copy") { Pasteboard.copy(model.line(ofRole: role)) }
        Divider()
        if model.isChangedDefault(role) {
            Button("Restore Default") { model.restoreDefault(role.name) }
        }
        Button("Delete") { model.deleteRole(role.name, picking: role.name == model.pickedRole?.name) }
    }
}

/// Color ▸ for a role, the current one checked: its row's and its chip's menu.
struct RoleColorMenu: View {
    let role: RoleItem
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu("Color") {
            ColorChoices(current: role.color) { color in if let color { model.changeRole(role.name, "Change Color") { $0.color = color } } }
        }
    }
}

// MARK: Actions the menus share

extension AppModel {
    /// A menu's picker with no host for it: under the task's row in the outline that shows it.
    func showPick(_ pick: MenuPick) {
        switch pick {
        case .link(let id): showLinkPicker(id)
        case .hold(let id, let kind): showHoldPicker(id, kind)
        case .newProject(let ids): showNewProject(ids)
        case .linkToTask: break
        }
    }
}

extension AppModel {
    /// A task's link as a menu, for a click on its chip.
    func linkMenu(_ route: ModalRoute, task: Int) -> NSMenu {
        NSHostingMenu(rootView: LinkMenu(route: route, task: task).environment(self))
    }
}

/// Every menu HQ pops up on a click of its own: a face's (DESIGN.md §10), a card's status, project, blockers and links.
enum FaceMenu {
    /// Shows it at a point in a view, or at the pointer with no view; the UI test records it instead.
    static var show: (NSMenu, String, NSPoint, NSView?) -> Void = { menu, _, point, view in
        if let view { menu.popUp(positioning: nil, at: point, in: view) } else { menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
    }

    /// Under the face clicked, its left edges lined up, as a task's faces show it; at the pointer without a view.
    static func showUnder(_ view: NSView?, _ menu: NSMenu, _ id: String) {
        let point = view.map { NSPoint(x: 0, y: $0.isFlipped ? $0.bounds.maxY + Space.xs : -Space.xs) } ?? .zero
        show(menu, id, point, view)
    }
}

extension AppModel {
    /// A session's menu; from a task's or a PR's faces, with a new session on it too.
    func faceMenu(_ id: String, task: Int? = nil, pullRequest: GitHubItem? = nil) -> NSMenu? {
        guard let session = session(id) else { return nil }
        return NSHostingMenu(rootView: SessionMenu(session: session, task: task, pullRequest: pullRequest).environment(self))
    }
}
