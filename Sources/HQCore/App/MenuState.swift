import AppKit
import Combine
import HQKit
import Observation
import SwiftUI
import UserNotifications

/// A mirror of what the menus need. SwiftUI Commands don't observe @Observable models.
@MainActor
final class MenuState: ObservableObject {
    static let shared = MenuState()
    @Published private(set) var task: Int?
    @Published private(set) var taskIsDone = false
    @Published private(set) var taskInBacklog = false
    /// A top-level task is among the ones the Task menu acts on: Archive applies.
    @Published private(set) var taskIsTop = false
    /// The archived story Task › Unarchive acts on: the Archive's selection, or the story of the archived task's window.
    @Published private(set) var archivedStory: Int?
    @Published private(set) var session: String?
    @Published private(set) var sessionRunning = false
    @Published private(set) var outlineKeyboard = OutlineKeyboard.none
    @Published private(set) var canGoBack = false
    @Published private(set) var showBacklog = false
    @Published private(set) var showDone = false
    @Published private(set) var folded: Set<PageSection> = []
    @Published private(set) var sectionOrder = PageSection.allCases
    /// A task's modal is open: the Task menu acts on it, not on the outline behind it.
    @Published private(set) var inModal = false
    @Published private(set) var tasksToBacklog = true
    @Published private(set) var allDone = false
    @Published private(set) var sessionCanFocus = false
    @Published private(set) var sessionClosable = false
    @Published private(set) var sessionCanStartAgain = false
    @Published private(set) var sessionNotReporting = false
    @Published private(set) var sessionRestartable = false
    @Published private(set) var sessionRenamable = false
    /// Model ▸, Effort ▸ and Role ▸, as its context menu has them (T-694): its values, the roles, and whether it takes a change now.
    @Published private(set) var sessionModel = ""
    @Published private(set) var sessionEffort = ""
    @Published private(set) var sessionRole = ""
    @Published private(set) var roleNames: [String] = []
    @Published private(set) var sessionCanChangeRun = false
    /// Outdated sessions at their prompt: Restart Idle Sessions (N) (T-454).
    @Published private(set) var restartIdleCount = 0
    @Published private(set) var hasClosed = false
    @Published private(set) var github = false
    @Published private(set) var prFilter = PRFilter.active
    @Published private(set) var pinnedOnly = false
    @Published private(set) var projectRows: [AppModel.ProjectRow] = []
    @Published private(set) var projectsFiltered = false
    @Published private(set) var projectNames: [String] = []
    @Published private(set) var sessionProject = ""
    @Published private(set) var reviewDrafts = false
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var canEditFile = false
    @Published private(set) var canEditRole = false
    /// The Session menu's team items: its team shown open, has one, sits under a session, its open sessions as a top card,
    /// and the sessions it can move under.
    @Published private(set) var teamShown = false
    @Published private(set) var cardsKeyboard = false
    @Published private(set) var sessionHasTeam = false
    @Published private(set) var sessionHasParent = false
    @Published private(set) var teamOpenCount = 0
    @Published private(set) var moveUnder: [String] = []
    /// Its moves, as a task's: Move Up, Move Down, Indent, Outdent.
    @Published private(set) var sessionUp = false
    @Published private(set) var sessionDown = false
    @Published private(set) var sessionRight = false
    @Published private(set) var sessionLeft = false
    /// A card on two columns: ⇧→ and ⇧← move it on screen, Move Right and Move Left, not Indent and Outdent.
    @Published private(set) var sessionMovesOnScreen = false
    @Published private(set) var taskDescriptionShown = false
    @Published private(set) var taskBlocked = false
    /// What the Task menu acts on: the selected rows, or the one task.
    @Published private(set) var tasks: [Int] = []
    @Published private(set) var taskStatus: TaskStatus?
    /// A markdown editor or its find bar has the keyboard.
    @Published private(set) var editorFind = false
    /// A web page's find bar shows: ⌘G and ⇧⌘G go to its matches (T-876).
    @Published private(set) var pageFind = false
    /// A markdown editor itself has the keyboard: Format's items and their keys.
    @Published private(set) var editorFormat = false
    /// An expanded diagram shows: View › Zoom acts on it, Zoom to Fit is on.
    @Published private(set) var diagram = false
    /// The open item's way out of HQ ("Open on GitHub"), its web link, and what a PR's modal allows.
    @Published private(set) var outside: String?
    @Published private(set) var link: String?
    @Published private(set) var pullRequest = false
    @Published private(set) var nextReview = false
    @Published private(set) var artifact = false
    /// What Remind Me… acts on: the open or selected task, PR, file or artifact.
    @Published private(set) var remindable: ModalRoute?

    func update(model: AppModel) {
        let keyboard = (outlineKeyboard, cardsKeyboard, editorFormat, diagram)
        PerfCount.time("menu state") { updateNow(model: model) }
        if keyboard != (outlineKeyboard, cardsKeyboard, editorFormat, diagram) { Self.refreshMenus() }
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

    private func updateNow(model: AppModel) {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<MenuState, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        // The open modal's item wins over the page's selection, and an open modal of another kind leaves none.
        let modalTask: Int? = if case .task(let id) = model.modal { id } else { nil }
        let modalSession: String? = if case .session(let id) = model.modal { id } else { nil }
        let task = model.modal == nil ? model.focusedTask.flatMap { model.task($0) } : model.task(modalTask)
        set(\.task, task?.id)
        set(\.taskIsDone, task?.status == .done)
        set(\.taskInBacklog, task?.status == .backlog)
        let session = model.modal == nil ? model.session(model.selectedSession) : model.session(modalSession)
        set(\.session, session?.id)
        set(\.sessionRunning, session?.isRunning ?? false)
        set(\.sessionCanFocus, session.map { !$0.isRunning || $0.tty != nil } ?? false)
        set(\.sessionClosable, session.map { ($0.isRunning && $0.tty != nil) || $0.startTrouble != nil } ?? false)
        set(\.sessionCanStartAgain, session?.startTrouble == .didntStart)
        set(\.sessionNotReporting, session?.startTrouble == .notReporting)
        set(\.sessionRestartable, session.map { model.promptBlocked($0) == nil } ?? false)
        set(\.sessionRenamable, session.map { model.renameBlocked($0) == nil } ?? false)
        set(\.sessionModel, session?.model.map { ClaudeModel.family($0).lowercased() } ?? "")
        set(\.sessionEffort, session?.effort ?? "")
        set(\.sessionRole, session.flatMap { model.role(named: $0.role)?.name } ?? "")
        set(\.sessionProject, session?.project ?? "")
        set(\.roleNames, model.roles.map(\.name))
        set(\.sessionCanChangeRun, session.map(model.canChangeRun) ?? false)
        set(\.restartIdleCount, model.restartableIdle.count)
        let tree = model.sessionTree
        let root = session.map { tree.root(of: $0.id) }
        set(\.sessionHasTeam, root.map { !tree.rows(under: $0).isEmpty } ?? false)
        set(\.teamShown, root != nil && model.openTeam == root)
        set(\.cardsKeyboard, model.modal == nil && model.cardsKeyboard)
        set(\.sessionHasParent, session.map { tree.parent(of: $0.id) != nil } ?? false)
        set(\.teamOpenCount, session.map { item in tree.parent(of: item.id) == nil && !tree.rows(under: item.id).isEmpty ? model.openSessions(ofTeam: item.id).count : 0 } ?? 0)
        set(\.moveUnder, session.map { model.moveUnderChoices(for: $0.id) } ?? [])
        let moves = session.map { model.sessionMoves($0.id) }
        set(\.sessionUp, moves?.up ?? false)
        set(\.sessionDown, moves?.down ?? false)
        set(\.sessionRight, moves?.right ?? false)
        set(\.sessionLeft, moves?.left ?? false)
        set(\.sessionMovesOnScreen, session.map { model.movesOnScreen($0.id) } ?? false)
        set(\.outlineKeyboard, model.modal == nil ? model.outlineKeyboard : .none)
        set(\.canGoBack, !model.modalStack.isEmpty)
        set(\.showBacklog, model.settings.showBacklog)
        set(\.showDone, model.settings.showDone)
        set(\.folded, model.settings.folded)
        set(\.sectionOrder, model.settings.sectionOrder)
        set(\.inModal, modalTask != nil)
        set(\.github, model.github != nil)
        set(\.prFilter, model.settings.prFilter)
        set(\.pinnedOnly, model.settings.pinnedOnly)
        set(\.projectRows, model.projectRows)
        set(\.projectsFiltered, model.settings.projectFilter.isFiltering)
        set(\.projectNames, model.allProjects)
        set(\.reviewDrafts, model.settings.reviewDrafts)
        set(\.hasClosed, !model.closedSessions.isEmpty || !model.clearedSessions.isEmpty)
        set(\.zoom, model.settings.zoom)
        let file: Bool = if case .file = model.modal { model.editingFile == nil } else { false }
        set(\.canEditFile, file)
        set(\.canEditRole, model.modal == .roles && model.roleEdit == nil && model.role(named: model.selectedRole) != nil)
        set(\.taskDescriptionShown, task.map { model.descriptionShownInOutline($0.id) } ?? false)
        set(\.taskBlocked, task?.blocked ?? false)
        let targets = model.modal == nil && !model.selectedTasks.isEmpty ? model.selectedTasks : task.map { [$0.id] } ?? []
        set(\.taskIsTop, targets.contains { model.taskTree.parent(of: $0) == nil && model.task($0) != nil })
        let archived: Int? = switch model.modal {
        case .archive: model.archiveSelection
        case .archivedTask(let id): model.archiveShown?.index.entry(id)?.root ?? id
        default: nil
        }
        set(\.archivedStory, archived)
        set(\.tasks, targets)
        set(\.tasksToBacklog, targets.contains { model.task($0)?.status != .backlog })
        set(\.allDone, !targets.isEmpty && targets.allSatisfy { model.task($0)?.status == .done })
        set(\.taskStatus, targets.count == 1 ? model.task(targets[0])?.status : nil)
        set(\.editorFind, model.findEditor() != nil)
        set(\.pageFind, model.pageFind?.shown == true)
        let editor = model.keyboardEditor() != nil, diagram = model.diagramShown
        set(\.editorFormat, editor)
        set(\.diagram, diagram)
        set(\.outside, model.outsideTitle(model.menuRoute))
        set(\.link, model.link(of: model.menuRoute))
        let item: GitHubItem? = if case .github(let url) = model.menuRoute { model.githubItem(url) } else { nil }
        set(\.pullRequest, item?.kind == .pullRequest)
        set(\.nextReview, model.modal == model.menuRoute && item.flatMap { model.nextReview(after: $0.url) } != nil)
        let artifact: Bool = switch model.modal { case .artifact, .github: true; default: false }
        set(\.artifact, artifact)
        let remindable: ModalRoute? = switch model.menuRoute {
        case .task, .github, .file, .artifact: model.menuRoute
        default: model.modal == nil ? task.map { .task($0.id) } : nil
        }
        set(\.remindable, remindable)
    }
}
