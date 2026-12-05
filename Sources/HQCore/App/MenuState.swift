import AppKit
import HQKit
import Observation
import SwiftUI

/// What the menus show, made at once from the model: each menu item reads it, so the menu bar's body runs only when one
/// of them changes.
struct MenuSnapshot: Equatable {
    var task: Int?
    var taskIsDone = false
    var taskInBacklog = false
    /// A top-level task is among the ones the Task menu acts on: Archive applies.
    var taskIsTop = false
    /// The archived story Task › Unarchive acts on: the Archive's selection, or the story of the archived task's window.
    var archivedStory: Int?
    var session: String?
    var sessionRunning = false
    var outlineKeyboard = OutlineKeyboard.none
    var canGoBack = false
    var showBacklog = false
    var showDone = false
    var folded: Set<PageSection> = []
    var sectionOrder = PageSection.allCases
    /// A task's modal is open: the Task menu acts on it, not on the outline behind it.
    var inModal = false
    var tasksToBacklog = true
    var allDone = false
    var sessionCanFocus = false
    var sessionClosable = false
    var sessionCanStartAgain = false
    var sessionNotReporting = false
    var sessionRestartable = false
    var sessionRenamable = false
    /// Model ▸, Effort ▸ and Role ▸, as its context menu has them (T-694): its values, the roles, and whether it takes a change now.
    var sessionModel = ""
    var sessionEffort = ""
    var sessionRole = ""
    var roleNames: [String] = []
    var sessionCanChangeRun = false
    /// Outdated sessions at their prompt: Restart Idle Sessions (N) (T-454).
    var restartIdleCount = 0
    var hasClosed = false
    var github = false
    var prFilter = PRFilter.active
    var pinnedOnly = false
    var projectRows: [AppModel.ProjectRow] = []
    var projectsFiltered = false
    var projectNames: [String] = []
    var sessionProject = ""
    var reviewDrafts = false
    var zoom: CGFloat = 1
    var canEditFile = false
    var canEditRole = false
    /// The Session menu's team items: its team shown open, has one, sits under a session, its open sessions as a top card,
    /// and the sessions it can move under.
    var teamShown = false
    var cardsKeyboard = false
    var sessionHasTeam = false
    var sessionHasParent = false
    var teamOpenCount = 0
    var moveUnder: [String] = []
    /// Its moves, as a task's: Move Up, Move Down, Indent, Outdent.
    var sessionUp = false
    var sessionDown = false
    var sessionRight = false
    var sessionLeft = false
    /// A card on two columns: ⇧→ and ⇧← move it on screen, Move Right and Move Left, not Indent and Outdent.
    var sessionMovesOnScreen = false
    var taskDescriptionShown = false
    var taskBlocked = false
    /// What the Task menu acts on: the selected rows, or the one task.
    var tasks: [Int] = []
    var taskStatus: TaskStatus?
    /// A markdown editor or its find bar has the keyboard.
    var editorFind = false
    /// A web page's find bar shows: ⌘G and ⇧⌘G go to its matches (T-876).
    var pageFind = false
    /// A markdown editor itself has the keyboard: Format's items and their keys.
    var editorFormat = false
    /// An expanded diagram shows: View › Zoom acts on it, Zoom to Fit is on.
    var diagram = false
    /// The open item's way out of HQ ("Open on GitHub"), its web link, and what a PR's modal allows.
    var outside: String?
    var link: String?
    var pullRequest = false
    var nextReview = false
    var artifact = false
    /// What Remind Me… acts on: the open or selected task, PR, file or artifact.
    var remindable: ModalRoute?

    init() {}

    init(_ model: AppModel) {
        // The open modal's item wins over the page's selection, and an open modal of another kind leaves none.
        let modalTask: Int? = if case .task(let id) = model.modal { id } else { nil }
        let modalSession: String? = if case .session(let id) = model.modal { id } else { nil }
        let task = model.modal == nil ? model.focusedTask.flatMap { model.task($0) } : model.task(modalTask)
        self.task = task?.id
        self.taskIsDone = task?.status == .done
        self.taskInBacklog = task?.status == .backlog
        let session = model.modal == nil ? model.session(model.selectedSession) : model.session(modalSession)
        self.session = session?.id
        self.sessionRunning = session?.isRunning ?? false
        self.sessionCanFocus = session.map { !$0.isRunning || $0.tty != nil } ?? false
        self.sessionClosable = session.map { ($0.isRunning && $0.tty != nil) || $0.startTrouble != nil } ?? false
        self.sessionCanStartAgain = session?.startTrouble == .didntStart
        self.sessionNotReporting = session?.startTrouble == .notReporting
        self.sessionRestartable = session.map { model.promptBlocked($0) == nil } ?? false
        self.sessionRenamable = session.map { model.renameBlocked($0) == nil } ?? false
        self.sessionModel = session?.model.map { ClaudeModel.family($0).lowercased() } ?? ""
        self.sessionEffort = session?.effort ?? ""
        self.sessionRole = session.flatMap { model.role(named: $0.role)?.name } ?? ""
        self.sessionProject = session?.project ?? ""
        self.roleNames = model.roles.map(\.name)
        self.sessionCanChangeRun = session.map(model.canChangeRun) ?? false
        self.restartIdleCount = model.restartableIdle.count
        let tree = model.sessionTree
        let root = session.map { tree.root(of: $0.id) }
        self.sessionHasTeam = root.map { !tree.rows(under: $0).isEmpty } ?? false
        self.teamShown = root != nil && model.openTeam == root
        self.cardsKeyboard = model.modal == nil && model.cardsKeyboard
        self.sessionHasParent = session.map { tree.parent(of: $0.id) != nil } ?? false
        self.teamOpenCount = session.map { item in tree.parent(of: item.id) == nil && !tree.rows(under: item.id).isEmpty ? model.openSessions(ofTeam: item.id).count : 0 } ?? 0
        self.moveUnder = session.map { model.moveUnderChoices(for: $0.id) } ?? []
        let moves = session.map { model.sessionMoves($0.id) }
        self.sessionUp = moves?.up ?? false
        self.sessionDown = moves?.down ?? false
        self.sessionRight = moves?.right ?? false
        self.sessionLeft = moves?.left ?? false
        self.sessionMovesOnScreen = session.map { model.movesOnScreen($0.id) } ?? false
        self.outlineKeyboard = model.modal == nil ? model.outlineKeyboard : .none
        self.canGoBack = !model.modalStack.isEmpty
        self.showBacklog = model.settings.showBacklog
        self.showDone = model.settings.showDone
        self.folded = model.settings.folded
        self.sectionOrder = model.settings.sectionOrder
        self.inModal = modalTask != nil
        self.github = model.github != nil
        self.prFilter = model.settings.prFilter
        self.pinnedOnly = model.settings.pinnedOnly
        self.projectRows = model.projectRows
        self.projectsFiltered = model.settings.projectFilter.isFiltering
        self.projectNames = model.allProjects
        self.reviewDrafts = model.settings.reviewDrafts
        self.hasClosed = !model.closedSessions.isEmpty || !model.clearedSessions.isEmpty
        self.zoom = model.settings.zoom
        let file: Bool = if case .file = model.modal { model.editingFile == nil } else { false }
        self.canEditFile = file
        self.canEditRole = model.modal == .roles && model.roleEdit == nil && model.role(named: model.selectedRole) != nil
        self.taskDescriptionShown = task.map { model.descriptionShownInOutline($0.id) } ?? false
        self.taskBlocked = task?.blocked ?? false
        let targets = model.modal == nil && !model.selectedTasks.isEmpty ? model.selectedTasks : task.map { [$0.id] } ?? []
        self.taskIsTop = targets.contains { model.taskTree.parent(of: $0) == nil && model.task($0) != nil }
        let archived: Int? = switch model.modal {
        case .archive: model.archiveSelection
        case .archivedTask(let id): model.archiveShown?.index.entry(id)?.root ?? id
        default: nil
        }
        self.archivedStory = archived
        self.tasks = targets
        self.tasksToBacklog = targets.contains { model.task($0)?.status != .backlog }
        self.allDone = !targets.isEmpty && targets.allSatisfy { model.task($0)?.status == .done }
        self.taskStatus = targets.count == 1 ? model.task(targets[0])?.status : nil
        self.editorFind = model.findEditor() != nil
        self.pageFind = model.pageFind?.shown == true
        let editor = model.keyboardEditor() != nil, diagram = model.diagramShown
        self.editorFormat = editor
        self.diagram = diagram
        self.outside = model.outsideTitle(model.menuRoute)
        self.link = model.link(of: model.menuRoute)
        let item: GitHubItem? = if case .github(let url) = model.menuRoute { model.githubItem(url) } else { nil }
        self.pullRequest = item?.kind == .pullRequest
        self.nextReview = model.modal == model.menuRoute && item.flatMap { model.nextReview(after: $0.url) } != nil
        let artifact: Bool = switch model.modal { case .artifact, .github: true; default: false }
        self.artifact = artifact
        let remindable: ModalRoute? = switch model.menuRoute {
        case .task, .github, .file, .artifact: model.menuRoute
        default: model.modal == nil ? task.map { .task($0.id) } : nil
        }
        self.remindable = remindable
    }
}

/// The menus' snapshot, made again under observation once a turn after what it read changed (`AppModel.follow`), and set
/// only when it differs.
@Observable @dynamicMemberLookup
final class MenuState {
    static let shared = MenuState()
    private(set) var snapshot = MenuSnapshot()

    subscript<Value>(dynamicMember path: KeyPath<MenuSnapshot, Value>) -> Value { snapshot[keyPath: path] }

    func update(model: AppModel) {
        let fresh = PerfCount.time("menu state") { MenuSnapshot(model) }
        guard fresh != snapshot else { return }
        let moved = (fresh.outlineKeyboard, fresh.cardsKeyboard, fresh.editorFormat, fresh.diagram)
            != (snapshot.outlineKeyboard, snapshot.cardsKeyboard, snapshot.editorFormat, snapshot.diagram)
        snapshot = fresh
        if moved { Self.refreshMenus() }
    }

    /// SwiftUI rebuilds a menu only when AppKit asks (the menu opened, a key through the menu bar). When the keyboard moves
    /// (the outline, the cards, an editor, a diagram), every menu at once: a stale one would keep a shortcut that a menu
    /// opened alone then shows without its key (T-825).
    private static func refreshMenus() {
        DispatchQueue.main.async {
            PerfCount.time("menu refresh") {
                for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
                    menu.delegate?.menuNeedsUpdate?(menu)
                    menu.update()
                }
            }
        }
    }
}
