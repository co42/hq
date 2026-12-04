import Foundation
import HQKit

/// One Claude Code conversation.
nonisolated struct SessionItem: Identifiable, Hashable, Sendable {
    /// Claude's session_id.
    var id: String
    /// The user's name for it, or the one HQ gave a session it started.
    var customName: String?
    /// Claude's title for it.
    var title: String?
    /// The last /rename read from its transcript: a new one names the session.
    var renamed: String?
    var firstPrompt: String?
    var status: SessionStatus
    var cwd: String
    var repo: String
    var branch: String
    /// `owner/name` of the repository's origin, for matching pull requests.
    var origin: String?
    var started: Date
    /// Claude's process and terminal, while it runs.
    var pid: Int32?
    var tty: String?
    var inGhostty = true
    /// Permission: the tool and its input.
    var tool: String?
    var toolInput: String?
    /// What the tool says it does (its `description`), as the terminal shows it.
    var toolDetail: String?
    /// Question: what Claude asks, and the options it offers.
    var question: String?
    var options: [String] = []
    /// How many it asks: `question` and `options` are the first one's.
    var questionCount = 0
    /// Plan: the plan file Claude wrote.
    var planPath: String?
    /// Failed: the error.
    var error: String?
    /// Claude's last message, from Stop. Markdown.
    var lastMessage: String?
    var transcriptPath: String?
    /// The user's place for it in the grid.
    var order: Double = 0
    /// When it ended: it leaves the grid for Closed Sessions.
    var closedAt: Date?
    /// Chosen once so its face differs from the other open sessions'.
    var faceSalt = 0
    /// Pull requests it opened.
    var links: [String] = []
    /// The session whose face it wears: the one it continues after /clear.
    var faceID: String?
    /// The subagent whose wait it shows; nil: the main thread's.
    var waiter: String?
    /// The session that started it, by hq or from the page: its card sits in that one's team.
    var parent: String?
    /// The name of the role it started with: a note in hq/roles/.
    var role: String?
    /// Its own project, set in its menu or by `hq session new --project`: else its team's top session's tasks and folder say (T-863).
    var project: String?
    /// What its last reply ran on and the tokens its context holds, from its transcript; not stored (T-446, T-475).
    var model: String?
    var effort: String?
    var contextTokens: Int?
    /// When HQ last typed /model or /effort in its terminal: a reply older than that doesn't undo it.
    var runChangedAt: Date?
    /// HQ opened its tab and waits for its Claude to report, since then; not stored (T-507).
    var awaitingStart: Date?
    /// Its Claude never reported from the tab HQ opened, or runs there without reporting; not stored (T-507).
    var startTrouble: StartTrouble?
    /// How HQ started it, for Start Again; nil for a resume. Not stored.
    var startRequest: StartRequest?
    /// Started or resumed by a session through `hq`, not by the user.
    var startedBySession = false
    /// The Claude Code version its Claude runs, from where its executable lives; not stored (T-454).
    var claudeVersion: String?
    /// Restart Session: its Claude was asked to quit, `claude --resume` follows in its terminal; not stored (T-454).
    var restarting = false
    /// Its ping that waits on the user, from `hq ping`; not stored here: its notification is (DESIGN.md §5, T-893).
    var ping: SessionPing?

    /// It waits on the user: it asks, wants a permission, has a plan ready or failed, or it pinged them.
    var waitsOnUser: Bool { (isRunning && status.needsYou) || ping != nil }

    /// The user's name, else Claude's title, else the first prompt, else the repository.
    var name: String {
        customName ?? title ?? firstPrompt.map { String($0.prefix(120)) } ?? (repo.isEmpty ? "New session" : repo)
    }

    var face: FaceSpec { FaceSpec(id: faceID ?? id, salt: faceSalt, style: FaceChoice.style) }

    /// The first conversation of its card: the same for every one /clear continued.
    var cardID: String { faceID ?? id }

    /// On the grid: open.
    var onGrid: Bool { closedAt == nil }

    /// What places it on the page, in its team and on its PRs, and whether it's empty: a change of anything else (its tool,
    /// its last message, its state while it runs) leaves the teams, the grid's order, Closed Sessions and the PRs' sessions as
    /// they were (T-891).
    struct Structure: Equatable {
        var id: String
        var parent: String?
        var order: Double
        var started: Date
        var closedAt: Date?
        var running: Bool
        var inGhostty: Bool
        var customName: String?
        var title: String?
        var firstPrompt: String?
        var links: [String]
        var branch: String
        var origin: String?
    }

    var structure: Structure {
        Structure(id: id, parent: parent, order: order, started: started, closedAt: closedAt, running: isRunning, inGhostty: inGhostty,
                  customName: customName, title: title, firstPrompt: firstPrompt, links: links, branch: branch, origin: origin)
    }

    var searchText: String { "\(name) \(repo) \(branch)" }

    /// The state and what it waits on, for the state machine.
    /// The tool it runs, as a permission names it.
    struct HeldTool: Equatable {
        var tool: String?
        var input: String?
        var detail: String?
    }

    var heldTool: HeldTool {
        get { HeldTool(tool: tool, input: toolInput, detail: toolDetail) }
        set { (tool, toolInput, toolDetail) = (newValue.tool, newValue.input, newValue.detail) }
    }

    var live: SessionLive {
        get {
            var live = SessionLive(status: status)
            live.tool = tool
            live.toolInput = toolInput
            live.toolDetail = toolDetail
            live.question = question
            live.options = options
            live.questionCount = questionCount
            live.planPath = planPath
            live.error = error
            live.lastMessage = lastMessage
            live.waiter = waiter
            return live
        }
        set {
            status = newValue.status
            tool = newValue.tool
            toolInput = newValue.toolInput
            toolDetail = newValue.toolDetail
            question = newValue.question
            options = newValue.options
            questionCount = newValue.questionCount
            planPath = newValue.planPath
            error = newValue.error
            lastMessage = newValue.lastMessage
            waiter = newValue.waiter
        }
    }

    /// What the session needs from the user, as a sentence without a subject (DESIGN.md §14).
    var reason: String? {
        switch status.state {
        case .waiting(.permission): ["Wants to run \(tool ?? "a tool")", toolInput].compactMap(\.self).joined(separator: " · ")
        case .waiting(.question): "Asks: \(question ?? "a question")"
        case .waiting(.plan): "Plan ready for review"
        case .failed: "Failed: \(error ?? "unknown error")"
        default: nil
        }
    }

    /// The needs-you box's title: what it asks, the tool's input and description drawn below it.
    var askTitle: String? {
        switch status.state {
        case .waiting(.permission): "Wants to run \(tool ?? "a tool")"
        case .waiting(.question): PendingPrompt.asks(questionCount)
        default: reason
        }
    }

    /// What it waits on the user for; its ping's words when it pinged them (T-893).
    var waitReason: String? { reason ?? ping.map { "Pinged: \($0.text)" } }

    /// Its capsule's word (T-964): "Asks", "Permission", "Plan ready", "Pinged", "Working"; the sentence is `stateWords`.
    var stateShort: String {
        if startTrouble == nil, !restarting, isRunning, !showsPinged {
            if status.state == .waiting(.permission) { return "Permission" }
            if status.state == .waiting(.question) { return "Asks" }
        }
        return stateWords
    }

    /// When its state began: when it ended for a closed one.
    var stateSince: Date { isRunning ? status.since : closedAt ?? status.since }

    /// "Working", "Asks a question", "Wants permission", "Done": its whole state, for tooltips and menus; the
    /// capsule says `stateShort`.
    var stateWords: String {
        if let startTrouble { return startTrouble.title }
        if restarting { return "Restarting" }
        guard isRunning else { return "Ended" }
        if showsPinged { return "Pinged" }
        return status.state == .waiting(.question) ? "Asks a question" : status.title
    }

    /// Its capsule says Pinged (T-893): at its prompt with a ping the user hasn't seen; a working one keeps Working and glows.
    var showsPinged: Bool {
        isRunning && ping != nil && startTrouble == nil && !restarting && !status.needsYou && ![.working, .compacting].contains(status.state)
    }

    var place: String { branch.isEmpty ? repo : "\(repo) · \(branch)" }

    var resumeCommand: String { "claude --resume \(id)" }

    var isRunning: Bool { status.state != .ended }
    var isWorking: Bool { status.state == .working }
}

/// A session's ping (T-893): what it said, what it links and when, until the user looks at it.
nonisolated struct SessionPing: Hashable, Sendable {
    var id: UUID
    var text: String
    var at: Date
    var links: [String]
}

/// A session HQ opened a tab for whose Claude didn't report in time (T-507).
nonisolated enum StartTrouble: String, Hashable, Sendable {
    /// No Claude reported, and none runs on its terminal.
    case didntStart
    /// Claude runs on its terminal but sends HQ nothing: its hooks aren't loaded.
    case notReporting

    var title: String {
        switch self {
        case .didntStart: "Didn't start"
        case .notReporting: "Not reporting"
        }
    }

    /// Why, as a sentence after the session's name.
    var because: String {
        switch self {
        case .didntStart: "didn't start: Claude never reported from its Ghostty tab"
        case .notReporting: "runs but doesn't report to HQ: its Claude has no HQ hooks (is the hq plugin installed?)"
        }
    }
}

/// What Start a Session or `hq session new` asked for, to start it again.
nonisolated struct StartRequest: Hashable, Sendable {
    var name: String
    var directory: String
    var task: Int?
    var pullRequest: String?
    var message: String
    var parent: String?
    var role: String?
    var history: String?
    var model: String?
    var effort: String?
}

/// One field of an item: compared, and copied from another copy of the item. An edit's Undo puts back the fields
/// it changed only, so it never reverts what a session or Obsidian changed since.
nonisolated struct ItemField<Item> {
    let name: String
    let differs: (Item, Item) -> Bool
    let copy: (inout Item, Item) -> Void

    init<Value: Equatable>(_ name: String, _ path: WritableKeyPath<Item, Value>) {
        self.name = name
        differs = { $0[keyPath: path] != $1[keyPath: path] }
        copy = { $0[keyPath: path] = $1[keyPath: path] }
    }

    /// `old`'s values of the fields `edited` changed, put back on `current`.
    static func undo(_ fields: [ItemField], from old: Item, into current: inout Item) {
        for field in fields { field.copy(&current, old) }
    }
}

/// A task note: <vault>/hq/tasks/T-<n>.md.
nonisolated struct TaskItem: Identifiable, Hashable, Sendable, Codable {
    var id: Int
    var title: String
    var status: TaskStatus = .todo
    var project: String?
    var tags: [String] = []
    var parent: Int?
    var order: Double = 0
    /// When it was done.
    var done: Date?
    /// When it last moved to doing, while it is (T-934).
    var doing: Date?
    var links: [URL] = []
    /// Tasks linked to it: they show under its row, not it under theirs.
    var related: [Int] = []
    /// Blocked: it can't be done now; the user or a session sets it and clears it.
    var blocked = false
    /// Why it's blocked, when someone said.
    var blockedReason: String?
    /// Tasks it can't go on without: it's blocked until each is done.
    var blockedBy: [Int] = []
    /// Tasks it comes after: the order the user means. It never moves a task.
    var after: [Int] = []
    var sessions: [String] = []
    var created: Date
    var modified: Date
    /// The description: the note's markdown after the front matter.
    var body: String = ""
    /// The note on disk; nil for sample data.
    var path: String?

    var key: String { "T-\(id)" }

    /// Whole days it has been doing, counted at midnight: 0 on its first day; nil when it isn't doing or HQ didn't see it start.
    func daysDoing(at now: Date, calendar: Calendar = .current) -> Int? {
        guard status == .doing, let doing else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: doing), to: calendar.startOfDay(for: now)).day
    }

    var searchText: String { "\(key) \(title) \(tags.map { "#\($0)" }.joined(separator: " ")) \(project ?? "")" }

    /// Everything hq writes back: all but the file's own dates.
    func sameNote(as other: TaskItem) -> Bool {
        !Self.noteFields.contains { $0.differs(self, other) }
    }

    typealias Field = ItemField<TaskItem>
    /// Every stored field but the id, the note's path and its dates. Undo puts back only the fields an edit changed,
    /// so it never reverts what a session wrote since; the self-test holds this list to the type's fields.
    static var noteFields: [Field] {
        [Field("title", \.title), Field("status", \.status), Field("project", \.project),
         Field("tags", \.tags), Field("parent", \.parent), Field("order", \.order),
         Field("done", \.done), Field("doing", \.doing),
         Field("links", \.links), Field("related", \.related), Field("blocked", \.blocked), Field("blockedReason", \.blockedReason),
         Field("blockedBy", \.blockedBy), Field("after", \.after), Field("sessions", \.sessions), Field("body", \.body)]
    }

    var node: TaskTree.Node { TaskTree.Node(id: id, parent: parent, order: order) }

    static func key(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: "T-", with: ""))
    }
}

extension TaskItem {
    /// Reads tasks saved before Blocked and its links (`hq task history`): those keys default.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        status = try c.decode(TaskStatus.self, forKey: .status)
        project = try c.decodeIfPresent(String.self, forKey: .project)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        parent = try c.decodeIfPresent(Int.self, forKey: .parent)
        order = try c.decodeIfPresent(Double.self, forKey: .order) ?? 0
        done = try c.decodeIfPresent(Date.self, forKey: .done)
        doing = try c.decodeIfPresent(Date.self, forKey: .doing)
        links = try c.decodeIfPresent([URL].self, forKey: .links) ?? []
        related = try c.decodeIfPresent([Int].self, forKey: .related) ?? []
        blocked = try c.decodeIfPresent(Bool.self, forKey: .blocked) ?? false
        blockedReason = try c.decodeIfPresent(String.self, forKey: .blockedReason)
        blockedBy = try c.decodeIfPresent([Int].self, forKey: .blockedBy) ?? []
        after = try c.decodeIfPresent([Int].self, forKey: .after) ?? []
        sessions = try c.decodeIfPresent([String].self, forKey: .sessions) ?? []
        created = try c.decode(Date.self, forKey: .created)
        modified = try c.decode(Date.self, forKey: .modified)
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        path = try c.decodeIfPresent(String.self, forKey: .path)
    }
}

/// A markdown note under <vault>/hq/files/.
nonisolated struct FileItem: Identifiable, Hashable, Sendable {
    /// The path inside hq/files/.
    var id: String
    var title: String
    var date: Date
    var modified: Date
    var status: String?
    var sessions: [String] = []
    /// Tasks it belongs to.
    var tasks: [Int] = []
    var project: String?
    var tags: [String] = []
    var pinned = false
    /// The note on disk; nil for sample data.
    var path: String?

    var searchText: String { "\(title) \(tags.map { "#\($0)" }.joined(separator: " ")) \(project ?? "")" }

    func sameNote(as other: FileItem) -> Bool {
        title == other.title && status == other.status && sessions == other.sessions && tasks == other.tasks
            && project == other.project && tags == other.tags && pinned == other.pinned
    }

    /// What hq writes back of a file note, and what Undo puts back.
    static var noteFields: [ItemField<FileItem>] {
        [ItemField("title", \.title), ItemField("status", \.status), ItemField("sessions", \.sessions), ItemField("tasks", \.tasks),
         ItemField("project", \.project), ItemField("tags", \.tags), ItemField("pinned", \.pinned)]
    }
}

/// A page Claude published on claude.ai.
nonisolated struct ArtifactItem: Identifiable, Hashable, Sendable {
    var id: URL
    var title: String
    var session: String?
    var published: Date
    var tasks: [Int] = []
    var project: String?
    var tags: [String] = []
    var pinned = false

    var searchText: String { "\(title) \(tags.map { "#\($0)" }.joined(separator: " ")) \(project ?? "")" }

    /// What Undo puts back of an artifact.
    static var fields: [ItemField<ArtifactItem>] {
        [ItemField("title", \.title), ItemField("session", \.session), ItemField("published", \.published), ItemField("tasks", \.tasks),
         ItemField("project", \.project), ItemField("tags", \.tags), ItemField("pinned", \.pinned)]
    }
}

/// A role: <vault>/hq/roles/<Name>.md, its color and line in the front matter and its text in the body. A session started
/// with it gets the text at its start, on resume and after a compact (PLAN.md §7).
nonisolated struct RoleItem: Identifiable, Hashable, Sendable {
    var id: String { name }
    /// The note's name, unique, case ignored.
    var name: String
    var color: LabelColor
    /// One line: what a session with it does.
    var line: String = ""
    /// What a session with it starts with: markdown.
    var text: String = ""
    /// The model and effort a session with it starts on, as `claude --model --effort` takes them; nil, Claude Code's own (T-446).
    var model: String?
    var effort: String?
    /// One that ships with HQ (Leader, Worker): Restore Default brings its text back.
    var builtin = false
    var modified: Date = .distantPast
    /// The note on disk; nil for sample data.
    var path: String?
}
