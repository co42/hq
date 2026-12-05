import AppKit
import Combine
import HQKit
import Observation
import SwiftUI
import UserNotifications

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
            storage.save(sessions: sessions)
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
    /// Pages Claude published, captured from its hooks. Saved a second after a change.
    var artifacts: [ArtifactItem] = [] { didSet { outputsCache = nil; lookupCache = nil; artifactIndex = nil; if artifacts != oldValue { storage.save(artifacts: artifacts) } } }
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
    var seen: [SeenKey: Date] = [:] { didSet { storage.save(seen: seen); syncMenuSoon() } }
    /// The pings and reminders, and what HQ remembers of them (`reminders.json`).
    var noticeStore = NoticeStore() { didSet { reminderMarks = nil; shownNoticesCache = nil; applyPings(); storage.reminders.save(noticeStore); syncMenuSoon() } }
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

    // MARK: The page

    var search = ""
    /// What the user sets and HQ remembers: the page's toggles, folds and filters, the zoom, the projects.
    let settings = Settings.load()
    var taskShow: TaskShow { TaskShow(backlog: settings.showBacklog, done: settings.showDone) }
    /// Each list's own search, in its header.
    var taskSearch = ""
    /// Files and Artifacts' own search, by title.
    var filesSearch = ""
    /// Claude Code's own model and effort, which the Model and Effort pop-ups name: read with its version, and as Start a
    /// Session and Roles open.
    var claudeDefaults: (model: String?, effort: String?) = (nil, nil)
    func readClaudeDefaults() {
        world.claude.defaults { [weak self] model, effort in
            guard let self, claudeDefaults != (model, effort) else { return }
            claudeDefaults = (model, effort)
        }
    }
    /// GitHub is being asked: the PR section's Refresh turns into a spinner.
    var githubPolling = false
    /// GitHub's rate limit is nearly spent: no poll before this.
    var githubLimitedUntil: Date?
    /// When GitHub last answered, when that's later than `github`: a poll that changed nothing sets only this.
    var githubAnswered: Date?
    var githubUpdated: Date? { [githubAnswered, github?.fetchedAt].compactMap(\.self).max() }
    static let defaultLookback = 10
    static let lookbackChoices = [3, 7, 10, 14, 30]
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
    /// Names for running sessions away from their prompt, typed as /rename once each reaches it (T-1062).
    @ObservationIgnored var queuedRenames: [SessionItem.ID: String] = [:]
    @ObservationIgnored var claudeCheckedAt = Date.distantPast
    /// The sessions open when HQ quit whose Claude was gone at launch: Closed Sessions offers to reopen them (T-505).
    var reopenOffer: ReopenOffer?
    /// The sessions still open at launch, and until when one that ends joins that offer: its end was kept while HQ was off,
    /// or its Claude was still quitting (T-505).
    @ObservationIgnored var openAtLaunch: (ids: Set<SessionItem.ID>, until: Date) = ([], .distantPast)
    /// Counts moves by keys and the Task menu (Move Up, Move Down, Indent, Outdent): the rows take each at once, as a drop,
    /// with no slide (Co, 2026-11-16, T-514).
    @ObservationIgnored var keyMoves = 0
    /// The project the chip's Edit Project… opens Settings › Projects on.
    var projectEditing: String?
    /// The toolbar's Projects popover shows (T-910).
    var projectsOpen = false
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
    /// The section that takes the keyboard next: Tab and ⇧Tab.
    var sectionFocus: PageSection?
    /// A row of Pull Requests or Files and Artifacts that the keyboard selected: the page scrolls to it.
    var scrollTarget: String?
    /// The section whose selection shows; nil when nothing on the page is selected.
    var selectedSection: PageSection?
    /// What each section had selected when it lost the selection, for when Tab comes back: a row's key, a session's id.
    @ObservationIgnored var parkedItems: [PageSection: String] = [:]
    /// The task rows selected when Tab left the tasks, and the focus among them: kept here, the page's outline is made again on zoom.
    @ObservationIgnored var parkedTasks: (ids: [Int], focus: Int?) = ([], nil)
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

    /// "4 minutes ago", against the model's clock, which snapshots hold on the seed's.
    func ago(_ date: Date) -> String {
        date.formatted(Date.AnchoredRelativeFormatStyle(anchor: now, presentation: .named))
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
    var awaitsHandOver = World.current.watchesMac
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

    @ObservationIgnored private var clock: AnyCancellable?
    /// Held while a session works: macOS doesn't nap HQ, so its commands and hooks are answered with the screen locked (T-1033).
    @ObservationIgnored private(set) var workActivity: NSObjectProtocol?
    @ObservationIgnored let storage = Storage()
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
    @ObservationIgnored var lookupCache: ProjectLookup? { didSet { if lookupCache == nil { shownNoticesCache = nil; labelsCache = nil } } }
    /// The projects' and tags' names (`labelNames`): emptied with the lookup.
    @ObservationIgnored var labelsCache: LabelNames?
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
    /// Each artifact's place in `artifacts`, by its URL (`artifactItem`).
    @ObservationIgnored var artifactIndex: [URL: Int]?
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
    /// What HQ reaches outside itself: Ghostty, or a test copy's recording.
    @ObservationIgnored let world = LaunchHooks.world
    @ObservationIgnored var gitHubService: GitHubService?
    @ObservationIgnored var slackService: SlackService?
    /// Files HQ couldn't read and moved aside this run (Problem.movedAside shows them).
    @ObservationIgnored var movedAside: [String] = []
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
        let stored = storage.load()
        sessions = stored.sessions
        artifacts = stored.artifacts
        seen = stored.seen
        if !stored.aside.isEmpty {
            movedAside += stored.aside
            problem = .movedAside
        }
        TaskEditLog.shared.load()
        loadNotices()
        // A test run starts on its own empty preferences (Prefs): zoom 1, nothing folded.
        Zoom.factor = settings.zoom
        KitType.resetFonts()
        settings.changed = { [weak self] field in self?.settingChanged(field) }
        clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect().sink { [weak self] date in
            MainActor.assumeIsolated {
                // A test copy's timing check measures its own steps only; snapshots keep the seed's clock.
                guard !TestRun.measuring, !TestRun.snapshotting else { return }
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
        if world.watchesMac {
            bannerDelegate.model = self
            UNUserNotificationCenter.current().delegate = bannerDelegate
        }
    }

    /// A section's header shows it or folds it.
    func sectionOpen(_ section: PageSection) -> Binding<Bool> {
        Binding(get: { !self.settings.folded.contains(section) }, set: { open in
            if open { self.settings.folded.remove(section) } else { self.settings.folded.insert(section) }
        })
    }

    /// What follows a setting the user changed: the menus that show it, the sizes for the zoom, the caches that read it.
    private func settingChanged(_ field: PartialKeyPath<Settings>) {
        switch field {
        case \Settings.zoom:
            Zoom.factor = settings.zoom
            KitType.resetFonts()
            updateWideWindow()
        case \Settings.projectLinks:
            lookupCache = nil
        case \Settings.projectFilter:
            projectKeptCache = nil
            shownNoticesCache = nil
        case \Settings.reviewDrafts:
            syncMenuSoon()
        default:
            break
        }
        let menus: [PartialKeyPath<Settings>] = [\.showBacklog, \.showDone, \.folded, \.sectionOrder, \.zoom, \.projectFilter, \.defaultProjectName]
        if menus.contains(field) { syncMenu() }
    }

    /// Zoom In and Zoom Out: the next step of View › Zoom, if there is one.
    func zoom(by step: Int) {
        // An expanded diagram takes View › Zoom while it shows, as Preview's page does (T-490).
        if diagramShown { return diagramZoom.step(step) }
        let steps = Zoom.steps
        let index = steps.firstIndex(of: settings.zoom) ?? steps.firstIndex(of: 1) ?? 0
        let next = min(max(index + step, 0), steps.count - 1)
        if steps[next] != settings.zoom { settings.zoom = steps[next] }
    }

    // MARK: The modal

    /// From the page or Next: a fresh modal. From inside it: pushed, so Back returns.
    /// `replacing`: in the open modal's place, what Back goes to kept (Next Review, T-456).
    func open(_ route: ModalRoute, push: Bool = false, replacing: Bool = false) {
        restoreScroll = nil
        // A web page opens in the browser, a Slack link in Slack: HQ shows its own items only.
        if case .web(let url) = route {
            if let address = URL(string: url) { world.open(address) }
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
