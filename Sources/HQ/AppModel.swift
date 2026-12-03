import AppKit
import Combine
import HQKit
import Observation
import SwiftUI
import UserNotifications

/// What the modal shows. Opening an item from inside the modal pushes; from the page it starts fresh.
enum ModalRoute: Hashable {
    case task(Int)
    case session(String)
    case file(String)
    case artifact(URL)
    case github(String)
    /// Any other web page linked to a task (T-299): it opens in the browser.
    case web(String)
    /// A Slack message, thread or channel linked to a task or a reminder (T-312): it opens in Slack.
    case slack(String)
    /// New Task…: a small sheet of its own (T-332), a todo or a backlog task.
    case newTask(TaskStatus)
    /// New Reminder…: a small sheet of its own.
    case newReminder
    /// New File… and Import Artifact…: small sheets of their own.
    case newFile, importArtifact
    case start
    case closedSessions
    /// The Archive (T-471): its search and stories; an archived task, read only, opens over it.
    case archive
    case archivedTask(Int)
    /// The Roles modal (T-415): the roles' list beside the one picked.
    case roles
    /// A table or a diagram expanded to the whole sheet (T-490), over the note or task it's in.
    case block(ExpandedBlock)
}

/// The Start a session form, before it starts.
struct StartDraft: Hashable {
    var name: String
    var folder: String
    var message: String
    var task: Int?
    var pullRequest: String?
    /// The session it starts under: nil, the top level.
    var parent: String?
    /// The name of its role.
    var role: String?
    /// The session whose conversation it starts with.
    var history: String?
    /// The user picked the role: a new parent no longer changes it.
    var roleChosen = false
    /// Its model and effort, from its role until the user picks them; nil, Claude Code's own (T-446).
    var model: String?
    var effort: String?
    var modelChosen = false
    /// Its own project: the one the Projects filter shows, for a session that starts on nothing (T-916).
    var project: String?
}

/// The Backlog's filter bar.
/// What the Pull Requests' inbox lists (DESIGN.md §6, T-868): what's active, or all of it.
enum PRFilter: String, CaseIterable, Identifiable {
    case active, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .active: "Active"
        case .all: "All"
        }
    }
}


/// An editor's text: the task it edits, the text it started from, and what's typed (TextMerge decides what's written).
struct TextDraft: Equatable {
    var id: Int
    var base: String
    var text: String

    init(id: Int, base: String) {
        self.id = id
        self.base = base
        text = base
    }
}

/// What a task shows of its subtasks: none or all; its chevron toggles them (2026-11-12).
enum FoldMode: String, CaseIterable {
    case hidden, all

    /// What the user chose, by task; the tasks folded before the modes stay hidden, v14's "only some" shows them all.
    static func remembered() -> [Int: FoldMode] {
        let defaults = Prefs.defaults
        if let saved = defaults.dictionary(forKey: "outline.fold") as? [String: String] {
            return Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in Int(key).flatMap { id in FoldMode(rawValue: value).map { (id, $0) } } })
        }
        return Dictionary(uniqueKeysWithValues: ((defaults.array(forKey: "outline.collapsed") as? [Int]) ?? []).map { ($0, .hidden) })
    }

    static func remember(_ fold: [Int: FoldMode]) {
        Prefs.defaults.set(Dictionary(uniqueKeysWithValues: fold.map { (String($0.key), $0.value.rawValue) }), forKey: "outline.fold")
    }
}

/// A problem HQ shows in its banner (DESIGN.md §3).
enum Problem: String, CaseIterable {
    case pluginMissing, ghosttyAccess, ghosttyUnreachable, githubSignedOut, githubMissing, githubFailing, vaultUnreadable, movedAside

    var message: String {
        switch self {
        case .pluginMissing: "The hq plugin isn’t installed"
        case .ghosttyAccess: "HQ can’t control Ghostty"
        case .ghosttyUnreachable: "Ghostty didn’t open the tab"
        case .githubSignedOut: "GitHub CLI is signed out"
        case .githubMissing: "GitHub CLI isn’t installed"
        case .githubFailing: "GitHub isn’t answering"
        case .vaultUnreadable: "HQ can’t read the vault"
        case .movedAside: "HQ couldn’t read some of its own data"
        }
    }

    var detail: String {
        switch self {
        case .pluginMissing: "Claude sessions show up here once the plugin is installed. Sessions you start after that report to HQ."
        case .ghosttyAccess: "Allow HQ in System Settings › Privacy & Security › Automation."
        case .ghosttyUnreachable: "Nothing was lost: try again once Ghostty is running."
        case .githubSignedOut: "Run `gh auth login` in a terminal, then HQ shows your pull requests."
        case .githubMissing: "Install it with `brew install gh`, then run `gh auth login`."
        case .githubFailing: "HQ shows what it had and tries again in a few minutes."
        case .vaultUnreadable: "Your tasks and files stay as HQ last read them, and nothing is written over. HQ tries again every few seconds."
        case .movedAside: "It was moved aside, never written over: Show in Finder. HQ started that part fresh."
        }
    }

    var fixTitle: String {
        switch self {
        case .pluginMissing: "Install Plugin"
        case .ghosttyAccess: "Open Settings…"
        case .ghosttyUnreachable, .githubFailing, .vaultUnreadable: "Try Again"
        case .movedAside: "Show in Finder"
        case .githubSignedOut, .githubMissing: "Copy Command"
        }
    }
}

/// The things HQ needs (DESIGN.md §15).
struct SetupStatus: Hashable {
    var pluginInstalled = false
    /// The installed plugin's version, and whether it is the one bundled in this HQ.
    var pluginVersion: String?
    var pluginCurrent = false
    var ghosttyAllowed = false
    var vaultPath: String?
    /// GitHub: `gh` found, and the account it's signed in to.
    var ghPath: String?
    var githubAccount: String?

    var isComplete: Bool { pluginInstalled && ghosttyAllowed && vaultPath != nil }

    static let defaultVault = "~/Library/Mobile Documents/iCloud~md~obsidian/Documents/Notes"

    /// "“Notes” in iCloud Drive" for Obsidian’s iCloud folder, else the path.
    var vaultName: String? {
        guard let path = vaultPath else { return nil }
        let name = (path as NSString).lastPathComponent
        return path.contains("iCloud~md~obsidian") ? "“\(name)” in iCloud Drive" : path
    }
}

/// App-wide state that menus, toolbars and views share.
@Observable
final class AppModel {
    /// Every session HQ heard of. Saved a second after a change.
    var sessions: [SessionItem] = [] {
        didSet {
            applyPings()
            lookupCache = nil
            if keepsStructure { keepsStructure = false } else { sessionsStructure += 1 }
            syncMenuSoon()
            saveSessionsSoon()
            holdAwakeWhileWorking()
        }
    }
    /// Notes in the vault; a change writes the notes that changed.
    var tasks: [TaskItem] = [] {
        didSet {
            tasksVersion += 1
            outputsCache = nil
            lookupCache = nil
            taskIndex = Dictionary(tasks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            persistTasks(from: oldValue)
            syncMenuSoon()
        }
    }
    var files: [FileItem] = [] { didSet { outputsCache = nil; lookupCache = nil; persistFiles(from: oldValue) } }
    /// The roles a session can start with: notes in <vault>/hq/roles/, Leader and Worker first.
    var roles: [RoleItem] = [] { didSet { if roles.map(\.name) != oldValue.map(\.name) { syncMenu() } } }
    /// Pages Claude published, captured from its hooks. Saved at once.
    var artifacts: [ArtifactItem] = [] { didSet { outputsCache = nil; lookupCache = nil; if artifacts != oldValue { storage?.save(artifacts) } } }
    /// GitHub's last answer, shown while the next one comes.
    var github: GitHubSnapshot? { didSet { outputsCache = nil; lookupCache = nil; githubIndex = nil; syncMenuSoon() } }
    /// Failed PRs' failing checks, by URL, read once per commit after a poll (T-870).
    var githubFailing: [String: FailingChecks] = [:]
    /// The web page shown, for Find (⌘F, ⌘G; T-876).
    @ObservationIgnored var pageFind: PageFind? { didSet { syncMenu() } }
    /// The Slack messages links show, read once each (`slack.json`), by permalink.
    var slackMessages: [String: SlackMessage] = [:]
    /// Who the Slack token in Settings › Slack is for; nil without one, or when Slack refused it.
    var slackAccount: SlackAccount?
    /// What Slack said when it refused the token or a link.
    var slackError: String?

    /// When the user acknowledged a card (`blink:<id>`) or marked a PR reviewed (`review:<url>`).
    var seen: [String: Date] = [:] { didSet { saveAttentionSoon(); syncMenuSoon() } }
    /// The notification center's rows, and what it remembers (`notifications.json`).
    var noticeStore = NoticeStore() { didSet { reminderMarks = nil; shownNoticesCache = nil; applyPings(); saveNoticesSoon(); syncMenuSoon() } }
    var notices: [Notice] {
        get { noticeStore.notices }
        set { noticeStore.notices = newValue }
    }
    /// The toolbar's Reminders popover shows (T-893), the reminder it opens on (scrolled to, never selected: T-918) and the
    /// one being edited in its place.
    var remindersShown = false
    var reminderShown: UUID?
    var reminderEditing: UUID?
    /// Remind Me… on a task, a PR, a file or an artifact: what the New Reminder sheet opening now links (T-343).
    var reminderAbout: ModalRoute?
    /// How often HQ asked GitHub to poll soon, for the self-test.
    @ObservationIgnored var githubAsks = 0
    /// The center's reminder form is open.

    // MARK: The page

    var search = ""
    /// The Backlog's disclosure, remembered.
    /// Tasks' Backlog toggle: backlog tasks show, in place (2026-11-16, T-471); remembered, off by default.
    var showBacklog = Prefs.defaults.bool(forKey: "tasks.showBacklog") {
        didSet { remember(showBacklog, as: "tasks.showBacklog"); syncMenu() }
    }
    /// Tasks' Done toggle: done tasks show, in place; remembered, off by default.
    var showDone = Prefs.defaults.bool(forKey: "tasks.showDone") {
        didSet { remember(showDone, as: "tasks.showDone"); syncMenu() }
    }
    var taskShow: TaskShow { TaskShow(backlog: showBacklog, done: showDone) }
    /// Each list's own search, in its header.
    var taskSearch = ""
    /// Files and Artifacts' own search, by title.
    var filesSearch = ""
    /// Sections folded to their header, remembered; the Backlog has its own.
    var folded: Set<PageSection> = Set(((Prefs.defaults.array(forKey: "page.folded") as? [String]) ?? []).compactMap(PageSection.init(rawValue:))) {
        didSet { remember(folded.map(\.rawValue).sorted(), as: "page.folded"); syncMenu() }
    }
    /// The page's sections top to bottom (T-924, Settings › Appearance): the section bar, Tab and View's Show and Hide
    /// follow it; remembered.
    var sectionOrder: [PageSection] = PageSection.ordered(Prefs.defaults.array(forKey: "page.order") as? [String]) {
        didSet { remember(sectionOrder.map(\.rawValue), as: "page.order"); syncMenu() }
    }
    /// The notification center's Earlier, folded by default as the Backlog is; remembered.
    /// A note's card as wide as the sheet (T-523); remembered, off by default.
    var wideNotes = Prefs.defaults.bool(forKey: "notes.wide") {
        didSet { remember(wideNotes, as: "notes.wide") }
    }
    /// View › Zoom, remembered: every size scales with it.
    var zoom: CGFloat = {
        let stored = CGFloat(Prefs.defaults.double(forKey: "view.zoom"))
        return Zoom.steps.contains(stored) ? stored : 1
    }() {
        didSet {
            Zoom.factor = zoom
            KitType.resetFonts()
            remember(Double(zoom), as: "view.zoom")
            updateWideWindow()
            syncMenu()
        }
    }
    /// What the Pull Requests' inbox lists, remembered (T-868).
    var prFilter = Prefs.defaults.string(forKey: "prs.filter").flatMap(PRFilter.init(rawValue:)) ?? .active {
        didSet { remember(prFilter.rawValue, as: "prs.filter") }
    }
    /// Claude Code's own model and effort, which the Model and Effort pop-ups name: read as Start a Session and Roles open.
    var claudeDefaults: (model: String?, effort: String?) = (nil, nil)
    func readClaudeDefaults() {
        claudeDefaults = Store.isOverridden ? ("opus", "high") : ClaudeModel.defaults(settings: ClaudeModel.settingsPath)
    }
    /// Draft PRs in Reviews and Needs You: hidden by default, remembered (T-457).
    var reviewDrafts = Prefs.defaults.bool(forKey: "prs.reviewDrafts") {
        didSet { remember(reviewDrafts, as: "prs.reviewDrafts"); syncMenuSoon() }
    }
    /// GitHub is being asked: the PR section's Refresh turns into a spinner.
    var githubPolling = false
    /// GitHub's rate limit is nearly spent: no poll before this.
    var githubLimitedUntil: Date?
    /// When GitHub last answered, when that's later than `github`: a poll that changed nothing sets only this.
    var githubAnswered: Date?
    var githubUpdated: Date? { [githubAnswered, github?.fetchedAt].compactMap(\.self).max() }
    /// How far back GitHub events notify, in days: what HQ catches up on after being off. Settings › GitHub.
    var githubLookback = Prefs.defaults.object(forKey: "github.lookbackDays") as? Int ?? AppModel.defaultLookback {
        didSet { remember(githubLookback, as: "github.lookbackDays") }
    }
    static let defaultLookback = 10
    static let lookbackChoices = [3, 7, 10, 14, 30]
    /// Files and Artifacts shows pinned items only, remembered.
    var pinnedOnly = Prefs.defaults.bool(forKey: "files.pinnedOnly") {
        didSet { remember(pinnedOnly, as: "files.pinnedOnly") }
    }
    /// Descriptions shown one by one.
    var shownDescriptions: Set<Int> = []
    /// The description whose markdown is in an editor in the outline.
    var editingDescription: Int? {
        didSet {
            guard editingDescription != oldValue else { return }
            descriptionEditorHeight = 0
            // A draft is never dropped: the one being left is saved by the editors' rule.
            if let draft = outlineDraft, draft.id != editingDescription {
                outlineDraft = nil
                commitDescription(draft)
            }
            if let id = editingDescription, outlineDraft?.id != id { outlineDraft = TextDraft(id: id, base: task(id)?.body ?? "") }
        }
    }
    /// Its editor's text height, once it reports one: the row grows with it.
    var descriptionEditorHeight: CGFloat = 0
    /// Where a double-click landed on rendered markdown, from its top-left: the next editor puts the caret there.
    @ObservationIgnored var editorCaret: CGPoint?
    /// Notes parsed and measured for the viewer, each with the text it was made from (T-460).
    @ObservationIgnored var preparedNotes: [FileItem.ID: (text: String, blocks: [ViewerBlock])] = [:]
    @ObservationIgnored var preparingNotes: Set<FileItem.ID> = []
    /// Counts the notes prepared off the main thread: a view showing one is drawn again when it lands.
    var notesPrepared = 0
    /// The Claude Code `claude` starts now, read every 10 minutes (T-454).
    var installedClaude: String?
    /// Sessions asked to quit for Restart Session, by their Claude's pid: their terminal gets `claude --resume` once it quits.
    @ObservationIgnored var sessionRestarts: [Int32: (id: String, tty: String)] = [:]
    @ObservationIgnored var claudeCheckedAt = Date.distantPast
    /// The sessions open when HQ quit whose Claude was gone at launch: Closed Sessions offers to reopen them (T-505).
    var reopenOffer: ReopenOffer?
    /// The sessions still open at launch, and until when one that ends joins that offer: its end was kept while HQ was off,
    /// or its Claude was still quitting (T-505).
    @ObservationIgnored var openAtLaunch: (ids: Set<SessionItem.ID>, until: Date) = ([], .distantPast)
    /// Counts moves by keys and the Task menu (Move Up, Move Down, Indent, Outdent): the rows take each at once, as a drop,
    /// with no slide (Co, 2026-11-16, T-514).
    @ObservationIgnored var keyMoves = 0
    /// Tasks whose subtasks are hidden or shown by the user's choice, by key; a task not in it shows them.
    var fold: [Int: FoldMode] = FoldMode.remembered() {
        didSet { FoldMode.remember(fold) }
    }
    /// Stories whose filter is on: their tree shows only its Blocked and doing tasks, with the tasks above them (2026-11-12).
    var storyFilter: Set<Int> = Set((Prefs.defaults.array(forKey: "outline.filter") as? [Int]) ?? []) {
        didSet { Prefs.defaults.set(Array(storyFilter).sorted(), forKey: "outline.filter") }
    }
    /// Colors the user picked, by "tag:name" or "project:name" (lowercased); the others follow their name.
    var labelColors: [String: String] = (Prefs.defaults.dictionary(forKey: "labels.colors") as? [String: String]) ?? [:] {
        didSet { remember(labelColors, as: "labels.colors") }
    }
    /// Each project's folder and repositories, by its key.
    var projectLinks: [String: StoredProject] = Prefs.defaults.data(forKey: "projects.links")
        .flatMap { try? JSONDecoder().decode([String: StoredProject].self, from: $0) } ?? [:] {
        didSet { lookupCache = nil; if let data = try? JSONEncoder().encode(projectLinks) { remember(data, as: "projects.links") } }
    }
    /// Which projects the page shows (DESIGN.md §3, T-863): the toolbar's Projects menu, View › Projects, `hq project`.
    var projectFilter: ProjectFilter = Prefs.defaults.data(forKey: "projects.filter")
        .flatMap { try? JSONDecoder().decode(ProjectFilter.self, from: $0) } ?? .all {
        didSet {
            projectKeptCache = nil
            shownNoticesCache = nil
            if let data = try? JSONEncoder().encode(projectFilter) { remember(data, as: "projects.filter") }
            syncMenu()
        }
    }
    /// The project the chip's Edit Project… opens Settings › Projects on.
    var projectEditing: String?
    /// The toolbar's Projects popover shows (T-910).
    var projectsOpen = false
    /// Default's name in the Projects menu and Settings: what matches no project. Renaming it writes no note.
    var defaultProjectName: String = Prefs.defaults.string(forKey: "projects.defaultName") ?? "Default" {
        didSet { remember(defaultProjectName, as: "projects.defaultName"); syncMenu() }
    }
    /// The tasks the project filter keeps in the outline, with their parents, per tasks' version.
    @ObservationIgnored var projectKeptCache: (key: String, kept: Set<Int>)?
    /// The task row or the session card the Task and Session menus act on.
    var focusedTask: Int? { didSet { syncMenu() } }
    /// Every selected outline row, in order: the Task menu's targets when there are several.
    var selectedTasks: [Int] = [] { didSet { syncMenu() } }
    var selectedSession: String? { didSet { syncMenu() } }
    /// The one team shown open on the grid, its top card's id; nil folds it.
    var openTeam: SessionItem.ID? { didSet { if openTeam != oldValue { syncMenu() } } }
    /// The session cards have the keyboard: the Session menu's ⌘↓ ⌘↑ follow.
    var cardsKeyboard = false { didSet { if cardsKeyboard != oldValue { syncMenu() } } }
    /// The session grid's columns: on two, a card's ⇧ arrows move it on screen, and the Session menu says so.
    var gridColumns = 1 { didSet { if gridColumns != oldValue { syncMenu() } } }
    /// A PR, a chip or a modal row a click selected; a double-click opens it.
    var selectedItem: String? {
        didSet {
            guard selectedItem != oldValue else { return }
            syncMenu()
        }
    }
    /// The outline's rows or a title have the keyboard: the Task menu's keys follow.
    var outlineKeyboard = OutlineKeyboard.none { didSet { syncMenu() } }
    /// ↓ on a task window's last subtask: that task's new subtask card takes the keyboard.
    var newSubtaskFocus: Int?
    /// Edit Reason… in a task's window: its Blocked row's reason takes the keyboard.
    var reasonFocus: Int?
    /// Rename… (T-905): the session whose window edits its name in place.
    var renamingSession: String?
    /// The inline field that has the keyboard and whose Escape drops what's typed (a new project, a tag, a blocked reason):
    /// HQ's key handling clears it before the field ends editing, which would keep it (T-912).
    var escapeDrops: UUID?
    /// New Project… in a project picker: the picker that shows its field (T-912).
    var namingProject: UUID?
    /// Where the outline puts the keyboard after its next update.
    var outlineFocus: OutlineFocus?
    /// A PR opened from a notification at its review or comment: the PR's URL and the page to load (T-328).
    var githubPage: (pr: String, page: String)?
    /// Link… on a task's row: the outline shows the link picker under it (T-298).
    @ObservationIgnored var showLinkPicker: (Int) -> Void = { _ in }
    /// Block…, Blocked By… and After… on a task's row: the outline shows their picker under it.
    @ObservationIgnored var showHoldPicker: (Int, HoldPicker.Kind) -> Void = { _, _ in }
    /// New Project… on task rows: the outline asks for its name under the first.
    @ObservationIgnored var showNewProject: ([Int]) -> Void = { _ in }
    /// Sets what tasks show of their subtasks, as the outline does it: the selection moves to a task that hid it.
    @ObservationIgnored var foldTasks: ([Int], FoldMode) -> Void = { _, _ in }
    /// Turns a story's filter on or off, as its button does.
    @ObservationIgnored var filterStory: (Int) -> Void = { _ in }
    /// The section that takes the keyboard next: Tab and ⇧Tab.
    var sectionFocus: PageSection?
    /// A row of Pull Requests or Files and Artifacts that the keyboard selected: the page scrolls to it.
    var scrollTarget: String?
    /// The section whose selection shows; nil when nothing on the page is selected.
    var selectedSection: PageSection?
    /// What each section had selected when it lost the selection, for when Tab comes back: a row's key, a session's id.
    @ObservationIgnored var parkedItems: [PageSection: String] = [:]
    /// Reload on an artifact's page.
    var artifactReloads = 0
    /// The modal page (an artifact's, a PR's) that is loading: its Reload turns.
    var loadingPage: String?
    /// The cards of rows opened past their first five ("Show N More").
    var expandedCards: Set<RowCard> = []
    /// The PR stacks shown whole, by their base's URL: folded, a stack is its base's row (T-961).
    var openStacks: Set<String> = []
    /// The row selected inside the modal: its own, so the page's selection stays as it was.
    var modalSelection: String?

    // MARK: The modal

    var modal: ModalRoute? {
        // Every way out of an item saves what its editor holds: Back, Close, a chip, ⌘J, a banner.
        willSet { if newValue != modal { saveModalEdits() } }
        didSet {
            syncMenu()
            archiveFollowsModal()
            // Back from a PR's page, where the user may have reviewed it: Reviews catch up in seconds (T-366).
            if case .github? = oldValue, modal != oldValue { pollGitHubSoon() }
        }
    }
    /// What Back returns to, newest last.
    var modalStack: [ModalRoute] = [] { didSet { syncMenu(); archiveFollowsModal() } }
    /// An expanded diagram's zoom (T-490).
    let diagramZoom = DiagramZoom()
    /// Snapshots and UI checks: the blocks' Expand shows as under the pointer, which they can't move.
    var showBlockControls = false
    /// How far each modal page was scrolled, and the one Back returns to, scrolled there again (T-490).
    @ObservationIgnored var pageOffsets: [ModalRoute: CGFloat] = [:]
    @ObservationIgnored var restoreScroll: ModalRoute?
    /// The Archive's window (T-471): its search, the index it shows, read when it opens, and whether HQ holds it.
    var archiveQuery = ""
    /// Closed Sessions' search (T-744).
    var closedQuery = ""
    /// The story selected in the Archive: kept while an archived task's window is over it.
    var archiveSelection: Int? { didSet { syncMenu() } }
    var archiveShown: ArchiveShown?
    var archiveLoading = false
    @ObservationIgnored var archiveHeld = false
    var startDraft: StartDraft?
    /// The role picked in the Roles modal, and its name, line or text while edited in place.
    var selectedRole: String?
    var roleEdit: RoleEdit? { didSet { syncMenu() } }
    /// A file's markdown in the modal's editor, the text it started from, and the text so far.
    var editingFile: FileItem.ID?
    var fileDraftBase = ""
    var fileDraft = ""
    /// The task window's description editor: the task, the text it started from, and the text so far.
    var modalDescription: TextDraft?
    var modalEditingDescription: Bool { modalDescription != nil }
    var descriptionDraft: String {
        get { modalDescription?.text ?? "" }
        set { modalDescription?.text = newValue }
    }
    /// The outline's description editor (`editingDescription`): its task, base and text.
    var outlineDraft: TextDraft?

    // MARK: Window and health

    /// The clock, every 30 s: the counts follow it (a reminder comes due).
    var now = Date.now { didSet { syncMenuSoon() } }
    /// The day the clock is on: the task rows' days in doing read it, so a tick within the day refreshes no row (T-1016).
    private(set) var today = Calendar.current.startOfDay(for: .now)

    /// The clock moves on: `now`, and `today` once the day changes (at midnight, or the first tick after a wake).
    func tick(_ date: Date) {
        now = date
        let day = Calendar.current.startOfDay(for: date)
        if day != today { today = day }
    }

    /// No App Nap while a session works or compacts, idle system sleep still allowed; let go once none does (T-1033).
    func holdAwakeWhileWorking() {
        let working = sessions.contains { $0.status.state == .working || $0.status.state == .compacting }
        if working, workActivity == nil {
            workActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "A session works")
        } else if !working, let activity = workActivity {
            ProcessInfo.processInfo.endActivity(activity)
            workActivity = nil
        }
    }
    /// What the toolbar, the sky, the day's line and the menu bar count, made once a turn after a change (`flushMenu`): a
    /// session's tool call that changes none of it redraws none of them (T-891).
    private(set) var counts = PageCounts()
    /// The sky's mood, on its own: the page and the sky follow it, not every count (`skyMood`).
    private(set) var mood = SkyMood.calm
    var problem: Problem?
    var lastHookEvent: Date?
    /// The questions, plans and permissions HQ holds while their hook waits for the user's answer (Answers.swift).
    var prompts: [PendingPrompt] = []
    /// What the user last answered from HQ, by session, until its turn ends: "Sent: …", or too late, answered in the terminal.
    var answerNotes: [String: AnswerNote] = [:]
    /// Why HQ lets a session's prompt go to its terminal, while it waits on it.
    var unheld: [String: UnheldWhy] = [:]
    /// The first seconds after launch, a prompt the last HQ held may come back from its hook: no line sends it to its
    /// terminal yet. Test runs set it themselves.
    var awaitsHandOver = !Store.isOverridden
    /// The answer form on screen: its keys, taken before the views (App.swift, handleKey).
    @ObservationIgnored var answerKeys: AnswerKeys?
    var setup = SetupStatus()
    var showSetup = false
    var pluginInstalling = false
    /// The installer's last line when it failed.
    var pluginError: String?
    var quickOpenQuery = ""
    var quickOpenIndex = 0
    /// The kind Quick Open shows all of, until the query changes.
    var quickOpenExpanded: QuickOpenResult.Kind?
    /// The window's content size: the modal is sized from it. The page reads `wideWindow`, which changes far less often (T-891).
    var windowSize = CGSize.zero { didSet { updateWideWindow() } }
    /// The window has room for the section bar in its toolbar.
    private(set) var wideWindow = false
    /// Under 900 pt: a PR row's date and task key fold into its byline (T-961).
    private(set) var narrowWindow = false

    func updateWideWindow() {
        let wide = windowSize.width >= Metric.sectionBarWindow
        if wide != wideWindow { wideWindow = wide }
        let narrow = windowSize.width < Metric.narrowWindow
        if narrow != narrowWindow { narrowWindow = narrow }
    }
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: Prefs.defaults.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { Prefs.defaults.set(settingsTab.rawValue, forKey: "settings.tab") }
    }

    @ObservationIgnored private var clock: AnyCancellable?
    /// Held while a session works: macOS doesn't nap HQ, so its commands and hooks are answered with the screen locked (T-1033).
    @ObservationIgnored private(set) var workActivity: NSObjectProtocol?
    @ObservationIgnored let storage: Storage?
    @ObservationIgnored var exitWatchers: [Int32: DispatchSourceProcess] = [:]
    /// Close Session's terminals, by their Claude's pid: they close when it exits.
    @ObservationIgnored var closingTerminals: [Int32: String] = [:]
    /// Sessions whose hook event named another open session's pid, logged once each (T-979).
    @ObservationIgnored var pidClashes: Set<SessionItem.ID> = []
    /// Background sessions (`claude --bg`) by their handle in `claude stop`, learnt when first reached.
    var backgroundHandles: [String: String] = [:]
    /// The background tasks each running session's Claude has running, from its transcript (T-830).
    @ObservationIgnored var backgroundTasks: [String: Int] = [:]
    /// Sessions whose Claude didn't quit on a close from hq: it asked about its background work and HQ pressed Esc (T-830).
    @ObservationIgnored var keptRunning: Set<String> = []
    /// Running sessions' transcripts, watched for a /rename.
    @ObservationIgnored var titleWatchers: [String: DispatchSourceFileSystemObject] = [:]
    /// Hook events that moved only a session's last activity, by session: not in `sessions` yet (`settleActivity`).
    @ObservationIgnored var activity: [String: Date] = [:]
    /// A working session's latest tool, kept aside with its activity: put back on its next event (T-986).
    @ObservationIgnored var heldTools: [String: SessionItem.HeldTool] = [:]
    /// Sessions whose transcript changed, read again in a moment.
    @ObservationIgnored var titleReads: Set<String> = []
    @ObservationIgnored var sessionSave: Task<Void, Never>?
    @ObservationIgnored var attentionSave: Task<Void, Never>?
    @ObservationIgnored var noticeSave: Task<Void, Never>?
    /// Wakes when the next reminder or row put Later is due.
    @ObservationIgnored var dueTimer: Task<Void, Never>?
    @ObservationIgnored let bannerDelegate = BannerDelegate()
    @ObservationIgnored var vault: Vault? = AppModel.resolveVault()
    @ObservationIgnored var vaultWatcher: VaultWatcher?
    @ObservationIgnored var vaultCache = Vault.Cache()
    @ObservationIgnored var vaultScanning = false
    @ObservationIgnored var vaultRescanAgain = false
    /// The Archive's migration to artifact links started this launch (`adoptArchivedArtifactLinks`).
    @ObservationIgnored var archivedArtifactLinksAdopted = false
    /// Task notes the last scan couldn't read, logged once.
    @ObservationIgnored var vaultUnreadable: Set<String> = []
    /// Whether a scan of the vault has finished since it was opened.
    var vaultRead = false
    /// Notes iCloud evicted, asked for and not in yet.
    var vaultDownloading = 0
    /// Tasks and Files say they're loading until the vault is read, and while its notes come from iCloud.
    var vaultLoading: Bool { vault != nil && (!vaultRead || vaultDownloading > 0) }
    /// Set while a scan of the vault replaces tasks and files: nothing to write back.
    @ObservationIgnored var readingVault = false
    /// When HQ last wrote each note (by path).
    @ObservationIgnored var vaultWrites: [String: Date] = [:]
    /// Writes to notes queued or running on the background writer, by path.
    @ObservationIgnored var pendingWrites: [String: Int] = [:]
    /// The tab HQ opened for a session and what it typed there, typed once more when its Claude hasn't started by the deadline.
    @ObservationIgnored var startWatches: [SessionItem.ID: StartWatch] = [:]
    /// Sample files' text, with no vault.
    @ObservationIgnored var fileDrafts: [FileItem.ID: String] = [:]
    /// Notes' and plans' text read in the background, by path, with the date it was read for.
    var diskTexts: [String: DiskText] = [:]
    @ObservationIgnored var tasksVersion = 0
    /// The last search's tasks and their parents, by tasks' version and words.
    @ObservationIgnored var foundCache: (key: String, found: Set<Int>)?
    @ObservationIgnored var treeCache: (version: Int, tree: TaskTree)?
    @ObservationIgnored var flowCache: (version: Int, flow: TaskFlow)?
    @ObservationIgnored var taskIndex: [Int: Int] = [:]
    /// Counts the changes to the sessions' structure (`SessionItem.Structure`): the teams, the grid's and Closed Sessions'
    /// order and each session's place in `sessions` hold until it moves (T-891).
    @ObservationIgnored var sessionsStructure = 0
    /// `put` replaces a session with one of the same structure: the next change of `sessions` keeps it.
    @ObservationIgnored var keepsStructure = false
    /// Each session's place in `sessions`, by their structure.
    @ObservationIgnored var sessionIndexCache: (version: Int, index: [String: Int])?
    /// The grid's sessions and the teams, by the sessions' structure and the tasks' version: tasks keep a session on the grid (T-891).
    @ObservationIgnored var gridCache: (versions: [Int], grid: [SessionItem.ID])?
    @ObservationIgnored var sessionTreeCache: (versions: [Int], tree: SessionTree)?
    /// Every ended session not on the grid, newest first, by the same versions; the clock only cuts it (T-970).
    @ObservationIgnored var closedCache: (versions: [Int], ended: [(id: SessionItem.ID, at: Date, continued: Bool)])?
    /// The tasks each session works on, by tasks' version.
    @ObservationIgnored var sessionTasksCache: (version: Int, tasks: [String: [Int]])?
    /// Each item's project (`projectLookup`): emptied when what it reads changes.
    @ObservationIgnored var lookupCache: ProjectLookup? { didSet { if lookupCache == nil { shownNoticesCache = nil } } }
    /// The notifications the project filter shows: emptied with the lookup, the notifications and the filter.
    @ObservationIgnored var shownNoticesCache: [Notice]?
    /// The menus' and the counts' update waits for the end of the main loop's turn (`syncMenu`).
    @ObservationIgnored var menuPending = false
    /// The data changed since the menus last followed it.
    @ObservationIgnored var menuStale = false
    /// The sessions on each PR by its URL, and on each repository's branch (`owner/name#branch`, lowercased), by the
    /// sessions' structure (`sessions(onPullRequest:)`).
    @ObservationIgnored var prSessionsCache: (version: Int, byLink: [String: [String]], byBranch: [String: [String]])?
    /// The tasks that link each address, by tasks' version (`tasks(linking:)`).
    @ObservationIgnored var linkingCache: (version: Int, byURL: [String: [Int]])?
    /// Each GitHub item's place in `github`, by its URL (`githubItem`).
    @ObservationIgnored var githubIndex: [String: Int]?
    /// Every task's outputs, by task.
    @ObservationIgnored var outputsCache: [Int: [ModalRoute]]?
    /// Open reminders by the selection key of what they link, the soonest first (T-311).
    @ObservationIgnored var reminderMarks: [String: [Notice]]?
    /// Reads of sessions' files under way (`readSessionFiles`): the checks wait for them.
    @ObservationIgnored var sessionReads = 0
    /// The status a done task had, for ⌘Return twice.
    @ObservationIgnored var doneBefore: [Int: TaskStatus] = [:]
    /// The session or "claude" behind a socket command: what it changes turns blue.
    @ObservationIgnored var actor: String?
    /// What a test run would have asked Ghostty to do; with `ghosttyFails`, every call fails.
    @ObservationIgnored var ghosttyLog: [String] = []
    @ObservationIgnored var ghosttyFails = false
    @ObservationIgnored var gitHubService: GitHubService?
    @ObservationIgnored var slackService: SlackService?
    /// The Slack links a test run would have opened.
    @ObservationIgnored var slackLog: [String] = []
    /// Files HQ couldn't read and moved aside this run (Problem.movedAside shows them).
    @ObservationIgnored var movedAside: [String] = []
    /// How many times a test run asked HQ to restart.
    @ObservationIgnored var restarts = 0
    /// While Ghostty is in front: reads the terminal the user looks at, every few seconds.
    @ObservationIgnored var focusTimer: Timer?
    @ObservationIgnored var focusChecking = false
    @ObservationIgnored var activationObserver: NSObjectProtocol?
    /// The main window: its undo manager backs Edit › Undo.
    @ObservationIgnored weak var window: NSWindow?
    var undoManager: UndoManager? { window?.undoManager }

    init() {
        // The faces' style, read before any face is drawn.
        FaceChoice.style = Look.shared.faces
        do {
            storage = try Storage(url: Store.url)
        } catch {
            // A store that doesn't open goes aside and HQ starts on a fresh one: hooks rebuild the sessions.
            AppLog.write("couldn't open the store: \(error)", to: "store.log")
            if let aside = Store.moveAside(Store.url) { movedAside.append(aside.path) }
            storage = try? Storage(url: Store.url)
            problem = .movedAside
        }
        sessions = storage?.sessions() ?? []
        artifacts = storage?.artifacts() ?? []
        seen = storage?.seen() ?? [:]
        storage?.pruneHistoryRegularly()
        TaskEditLog.shared.load { [weak self] in self?.fillDoingFromLog() }
        loadNotices()
        // A test run starts on its own empty preferences (Prefs): zoom 1, nothing folded.
        Zoom.factor = zoom
        KitType.resetFonts()
        clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect().sink { [weak self] date in
            MainActor.assumeIsolated {
                // A test copy's timing check measures its own steps only; snapshots keep the seed's clock.
                guard !Stall.measuring, !Snapshot.running else { return }
                self?.settleActivity()
                self?.tick(date)
                // Every 10 minutes, a newer Claude Code (T-454).
                if let self, date.timeIntervalSince(self.claudeCheckedAt) >= 600 { self.checkClaudeVersions() }
            }
        }
        reviveSessions()
        adoptRenames()
        checkClaudeVersions()
        startVault()
        gitHubService = GitHubService(model: self)
        slackService = SlackService(model: self)
        watchGhosttyFocus()
        if !Store.isOverridden {
            bannerDelegate.model = self
            UNUserNotificationCenter.current().delegate = bannerDelegate
        }
    }

    /// Saves a preference (a test run's own, Prefs).
    /// A section's header shows it or folds it.
    func sectionOpen(_ section: PageSection) -> Binding<Bool> {
        Binding(get: { !self.folded.contains(section) }, set: { open in
            if open { self.folded.remove(section) } else { self.folded.insert(section) }
        })
    }

    private func remember(_ value: Any, as key: String) {
        Prefs.defaults.set(value, forKey: key)
    }

    /// Zoom In and Zoom Out: the next step of View › Zoom, if there is one.
    func zoom(by step: Int) {
        // An expanded diagram takes View › Zoom while it shows, as Preview's page does (T-490).
        if diagramShown { return diagramZoom.step(step) }
        let steps = Zoom.steps
        let index = steps.firstIndex(of: zoom) ?? steps.firstIndex(of: 1) ?? 0
        let next = min(max(index + step, 0), steps.count - 1)
        if steps[next] != zoom { zoom = steps[next] }
    }

    // MARK: Toolbar

    /// "Wednesday 4 November".
    var dateLine: String { now.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    // MARK: The modal

    /// From the page or Next: a fresh modal. From inside it: pushed, so Back returns.
    /// `replacing`: in the open modal's place, what Back goes to kept (Next Review, T-456).
    func open(_ route: ModalRoute, push: Bool = false, replacing: Bool = false) {
        restoreScroll = nil
        // A web page opens in the browser, a Slack link in Slack: HQ shows its own items only.
        if case .web(let url) = route {
            if let address = URL(string: url) { NSWorkspace.shared.open(address) }
            return
        }
        if case .slack(let url) = route { return openInSlack(url) }
        // A PR or an issue HQ hasn't loaded from GitHub yet (a link just made, one waiting its turn) opens in its window
        // all the same, never the browser (T-888); HQ asks GitHub about it at once.
        if case .github(let url) = route, githubItem(url) == nil { pollGitHubSoon() }
        if case .github(let url) = route { openingGitHub(url) }
        if case .github(let url) = route, githubPage?.pr == url {} else { githubPage = nil }
        showWindow()
        saveModalEdits()
        if push, let current = modal, current != route {
            modalStack.append(current)
        } else if !push, !replacing {
            modalStack = []
        }
        modal = route
        if case .session(let id) = route { markSessionSeen(id) }
    }

    func back() {
        saveModalEdits()
        guard let previous = modalStack.popLast() else { return closeModal() }
        restoreScroll = previous
        modal = previous
    }

    /// What went away leaves the modal: the item it was opened from shows again, else the modal closes.
    func leaveModal(_ gone: (ModalRoute) -> Bool) {
        modalStack.removeAll(where: gone)
        if let modal, gone(modal) { back() }
    }

    /// ⌘W hid the window: what opens on it brings it back.
    func showWindow() {
        guard let window, !window.isVisible else { return }
        window.makeKeyAndOrderFront(nil)
    }

    /// Edit Description: in the task's modal when it's open, else in the outline.
    func editDescription(_ id: Int) {
        if modal == .task(id) {
            beginModalDescription(id)
        } else if let outline = OutlineCoordinator.owner(of: id) {
            // The outline that shows its row opens the box at its text's height (T-1045).
            outline.editDescription(id)
        } else {
            shownDescriptions.insert(id)
            editingDescription = id
        }
    }

    func closeModal() {
        saveModalEdits()
        modal = nil
        modalStack = []
    }

    /// Leaving a modal keeps what was typed, by the editors' rule (TextMerge), in the task or file it was typed for.
    func saveModalEdits() {
        if let id = editingFile {
            editingFile = nil
            commitFile(id, base: fileDraftBase, text: fileDraft)
        }
        if let draft = modalDescription {
            modalDescription = nil
            commitDescription(draft)
        }
        if roleEdit != nil { commitRoleEdit() }
    }

    /// The task window's description in its editor.
    func beginModalDescription(_ id: Int) {
        saveModalEdits()
        modalDescription = TextDraft(id: id, base: task(id)?.body ?? "")
    }

    /// Start Session… on a task, a PR, or New Session…; Start Child Session… (`parent`) and Start Session from Its
    /// History… (`history`: at that session's level, with its role and folder, its name marked ⑂).
    func beginStart(task: Int? = nil, pullRequest: GitHubItem? = nil, parent: SessionItem.ID? = nil, history: SessionItem.ID? = nil,
                    push: Bool = false) {
        showWindow()
        readClaudeDefaults()
        let item = self.task(task)
        let source = session(history)
        let under = source.map { $0.parent } ?? session(parent)?.id
        var name = item.map { "\($0.key) \($0.title)" } ?? pullRequest.map { "Review \($0.reference)" } ?? ""
        if let source { name = "\(source.name) ⑂" }
        // The project's folder: the task's (or a parent's) project, or the one the PR's repository belongs to.
        // A session on nothing starts in the one project the filter shows, else it may land in a hidden one.
        let alone = task == nil && pullRequest == nil && parent == nil && history == nil ? shownProject : nil
        let project = alone ?? task.flatMap(project(ofTask:)) ?? pullRequest.flatMap { project(ofRepo: $0.repo) }
        let folder = source?.cwd ?? session(parent)?.cwd ?? project.flatMap { links(of: $0).folder } ?? pullRequest.flatMap { clone(of: $0.repo) }
            ?? recentDirectories(for: task).first ?? NSHomeDirectory()
        let message = item.map(Self.taskPrompt) ?? pullRequest.map(Self.reviewPrompt) ?? ""
        var draft = StartDraft(name: name, folder: folder, message: message + (message.isEmpty ? "" : "\n\n"), task: task,
                               pullRequest: pullRequest?.url, parent: under, role: source.map { $0.role } ?? siblingsRole(under: under),
                               history: source?.id)
        draft.project = alone
        followRole(&draft)
        startDraft = draft
        open(.start, push: push)
    }

    /// The role most of a new session's siblings have, else none: a leader's next session is a Worker, and no rule names one.
    func siblingsRole(under parent: SessionItem.ID?) -> String? {
        let tree = sessionTree
        let roles = (parent.map { tree.children(of: $0) } ?? tree.roots).compactMap { session($0) }.map { role(named: $0.role)?.name ?? "" }
        let counts = Dictionary(roles.map { ($0, 1) }, uniquingKeysWith: +)
        guard let best = counts.max(by: { $0.value < $1.value }), !best.key.isEmpty,
              counts.values.filter({ $0 == best.value }).count == 1 else { return nil }
        return best.key
    }

    /// Start (⌘Return). On failure the form stays with its text and the banner says why.
    func startFromDraft() {
        guard let draft = startDraft, !draft.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        startSession(named: draft.name.trimmingCharacters(in: .whitespaces), in: (draft.folder as NSString).expandingTildeInPath,
                     task: draft.task, pullRequest: draft.pullRequest, message: draft.message,
                     parent: draft.parent, role: draft.role, history: draft.history, model: draft.model, effort: draft.effort,
                     project: draft.project) { [weak self] started in
            guard let self, started else { return }
            if self.modal == .start { self.closeModal() }
        }
    }

    // MARK: Menus

    /// The menus follow at once what the user does: a selection, the keyboard, a modal. The counts wait for the end of the turn.
    func syncMenu() {
        MenuState.shared.update(model: self)
        menuStale = false
        flushSoon()
    }

    /// The menus and the counts follow the data (sessions, tasks, GitHub, notifications) once a turn of the main loop, however
    /// many changes came in it (T-867, T-891).
    func syncMenuSoon() {
        menuStale = true
        flushSoon()
    }

    private func flushSoon() {
        guard !menuPending else { return }
        menuPending = true
        DispatchQueue.main.async { [weak self] in self?.flushMenu() }
    }

    /// What syncMenuSoon waits to do, now: for a key that reads the menus in the same turn as a change.
    func flushMenu() {
        guard menuPending else { return }
        menuPending = false
        if menuStale {
            menuStale = false
            MenuState.shared.update(model: self)
        }
        let fresh = PageCounts(self)
        if fresh != counts { counts = fresh }
        if fresh.mood != mood { mood = fresh.mood }
        // The menu bar's one count: who waits and the reminders due; the Dock's, who waits alone (T-919).
        MenuBarIcon.shared.update(needs: fresh.needs, due: fresh.due, blinks: fresh.blinks)
        let badge = fresh.needs > 0 ? "\(fresh.needs)" : nil
        if NSApp?.dockTile.badgeLabel != badge { NSApp?.dockTile.badgeLabel = badge }
    }
}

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
        set(\.showBacklog, model.showBacklog)
        set(\.showDone, model.showDone)
        set(\.folded, model.folded)
        set(\.sectionOrder, model.sectionOrder)
        set(\.inModal, modalTask != nil)
        set(\.github, model.github != nil)
        set(\.prFilter, model.prFilter)
        set(\.pinnedOnly, model.pinnedOnly)
        set(\.projectRows, model.projectRows)
        set(\.projectsFiltered, model.projectFilter.isFiltering)
        set(\.projectNames, model.allProjects)
        set(\.reviewDrafts, model.reviewDrafts)
        set(\.hasClosed, !model.closedSessions.isEmpty || !model.clearedSessions.isEmpty)
        set(\.zoom, model.zoom)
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
