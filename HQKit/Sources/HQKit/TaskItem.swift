import Foundation

/// A task note: <vault>/hq/tasks/T-<n>.md.
public struct TaskItem: Identifiable, Hashable, Sendable, Codable {
    public var id: Int
    public var title: String
    public var status: TaskStatus
    public var project: String?
    public var tags: [String]
    public var parent: Int?
    public var order: Double
    /// When it was done.
    public var done: Date?
    /// When it last moved to doing, while it is (T-934).
    public var doing: Date?
    /// When it last moved to todo, while it is (T-1120).
    public var todo: Date?
    /// When it last moved to the backlog, while it is (T-1120).
    public var backlog: Date?
    public var links: [URL]
    /// Tasks linked to it: they show under its row, not it under theirs.
    public var related: [Int]
    /// Blocked: it can't be done now; the user or a session sets it and clears it.
    public var blocked: Bool
    /// Why it's blocked, when someone said.
    public var blockedReason: String?
    /// Tasks it can't go on without: it's blocked until each is done.
    public var blockedBy: [Int]
    /// Tasks it comes after: the order the user means. It never moves a task.
    public var after: [Int]
    public var sessions: [String]
    public var created: Date
    public var modified: Date
    /// The description: the note's markdown after the front matter.
    public var body: String
    /// The note on disk; nil for sample data.
    public var path: String?

    public init(id: Int, title: String, status: TaskStatus = .todo, project: String? = nil, tags: [String] = [], parent: Int? = nil,
                order: Double = 0, done: Date? = nil, doing: Date? = nil, todo: Date? = nil, backlog: Date? = nil, links: [URL] = [], related: [Int] = [], blocked: Bool = false,
                blockedReason: String? = nil, blockedBy: [Int] = [], after: [Int] = [], sessions: [String] = [], created: Date,
                modified: Date, body: String = "", path: String? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.project = project
        self.tags = tags
        self.parent = parent
        self.order = order
        self.done = done
        self.doing = doing
        self.todo = todo
        self.backlog = backlog
        self.links = links
        self.related = related
        self.blocked = blocked
        self.blockedReason = blockedReason
        self.blockedBy = blockedBy
        self.after = after
        self.sessions = sessions
        self.created = created
        self.modified = modified
        self.body = body
        self.path = path
    }

    public var key: String { "T-\(id)" }

    /// The one way its status changes: each status takes the time it starts and leaving it drops its date (T-934, T-1120);
    /// done keeps the date it was first done and ends Blocked. Taking backlog parents along is the app's.
    public mutating func set(status new: TaskStatus, now: Date = .now) {
        guard new != status else { return }
        status = new
        stamp(now: now)
        if new == .done {
            blocked = false
            blockedReason = nil
        }
    }

    /// Dates the status it's in and drops the others' dates: on a move, and on a new task.
    public mutating func stamp(now: Date = .now) {
        done = status == .done ? (done ?? now) : nil
        doing = status == .doing ? now : nil
        todo = status == .todo ? now : nil
        backlog = status == .backlog ? now : nil
    }

    /// When it moved into its status: nil when HQ didn't see it move.
    public var since: Date? {
        switch status {
        case .backlog: backlog
        case .todo: todo
        case .doing: doing
        case .done: done
        }
    }

    /// Whole days in its status, counted at midnight, 0 on its first day, and whether they count from the day it was made: a
    /// todo or backlog task HQ never saw move (T-1120). Nil for a doing or done task with no date.
    public func daysInStatus(at now: Date, calendar: Calendar = .current) -> (days: Int, fromCreated: Bool)? {
        let fromCreated = since == nil && (status == .todo || status == .backlog)
        guard let start = since ?? (fromCreated ? created : nil) else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)).day ?? 0
        return (max(0, days), fromCreated)
    }

    public var searchText: String { "\(key) \(title) \(tags.map { "#\($0)" }.joined(separator: " ")) \(project ?? "")" }

    public typealias Field = ItemField<TaskItem>
    /// Every stored field but the id, the note's path and its dates. Undo puts back only the fields an edit changed,
    /// so it never reverts what a session wrote since; the self-test holds this list to the type's fields.
    public static var editFields: [Field] {
        [Field("title", \.title), Field("status", \.status), Field("project", \.project),
         Field("tags", \.tags), Field("parent", \.parent), Field("order", \.order),
         Field("done", \.done), Field("doing", \.doing), Field("todo", \.todo), Field("backlog", \.backlog),
         Field("links", \.links), Field("related", \.related), Field("blocked", \.blocked), Field("blockedReason", \.blockedReason),
         Field("blockedBy", \.blockedBy), Field("after", \.after), Field("sessions", \.sessions), Field("body", \.body)]
    }

    public var node: TaskTree.Node { TaskTree.Node(id: id, parent: parent, order: order) }

    public static func key(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: "T-", with: ""))
    }
}

extension TaskItem: Editable {
    /// A place is its parent and order: Undo puts both.
    public static var fieldGroups: [Set<String>] { [["parent", "order"]] }
    public mutating func edited() { modified = .now }
}

extension TaskItem {
    /// Reads tasks saved before Blocked and its links (`hq task history`): those keys default.
    public init(from decoder: Decoder) throws {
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
        todo = try c.decodeIfPresent(Date.self, forKey: .todo)
        backlog = try c.decodeIfPresent(Date.self, forKey: .backlog)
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
