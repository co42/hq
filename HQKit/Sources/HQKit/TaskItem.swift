import Foundation

/// One field of an item: compared, and copied from another copy of the item. An edit's Undo puts back the fields
/// it changed only, so it never reverts what a session or Obsidian changed since.
public struct ItemField<Item> {
    public let name: String
    public let differs: (Item, Item) -> Bool
    public let copy: (inout Item, Item) -> Void

    public init<Value: Equatable>(_ name: String, _ path: WritableKeyPath<Item, Value>) {
        self.name = name
        differs = { $0[keyPath: path] != $1[keyPath: path] }
        copy = { $0[keyPath: path] = $1[keyPath: path] }
    }

    /// `old`'s values of the fields `edited` changed, put back on `current`.
    public static func undo(_ fields: [ItemField], from old: Item, into current: inout Item) {
        for field in fields { field.copy(&current, old) }
    }
}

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
                order: Double = 0, done: Date? = nil, doing: Date? = nil, links: [URL] = [], related: [Int] = [], blocked: Bool = false,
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

    /// The one way its status changes: done keeps the date it was first done and ends Blocked; doing takes the time it
    /// starts (T-934); leaving done or doing drops its date. Taking backlog parents along is the app's.
    public mutating func set(status new: TaskStatus, now: Date = .now) {
        guard new != status else { return }
        status = new
        done = new == .done ? (done ?? now) : nil
        doing = new == .doing ? now : nil
        if new == .done {
            blocked = false
            blockedReason = nil
        }
    }

    /// Whole days it has been doing, counted at midnight: 0 on its first day; nil when it isn't doing or HQ didn't see it start.
    public func daysDoing(at now: Date, calendar: Calendar = .current) -> Int? {
        guard status == .doing, let doing else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: doing), to: calendar.startOfDay(for: now)).day
    }

    public var searchText: String { "\(key) \(title) \(tags.map { "#\($0)" }.joined(separator: " ")) \(project ?? "")" }

    /// Everything hq writes back: all but the file's own dates.
    public func sameNote(as other: TaskItem) -> Bool {
        !Self.noteFields.contains { $0.differs(self, other) }
    }

    public typealias Field = ItemField<TaskItem>
    /// Every stored field but the id, the note's path and its dates. Undo puts back only the fields an edit changed,
    /// so it never reverts what a session wrote since; the self-test holds this list to the type's fields.
    public static var noteFields: [Field] {
        [Field("title", \.title), Field("status", \.status), Field("project", \.project),
         Field("tags", \.tags), Field("parent", \.parent), Field("order", \.order),
         Field("done", \.done), Field("doing", \.doing),
         Field("links", \.links), Field("related", \.related), Field("blocked", \.blocked), Field("blockedReason", \.blockedReason),
         Field("blockedBy", \.blockedBy), Field("after", \.after), Field("sessions", \.sessions), Field("body", \.body)]
    }

    public var node: TaskTree.Node { TaskTree.Node(id: id, parent: parent, order: order) }

    public static func key(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: "T-", with: ""))
    }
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
