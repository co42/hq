import Foundation

/// A session's ping or a reminder (DESIGN.md §5, §11; T-893): what waits on the user until they look, or comes back at its time.
public struct Notice: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case session, reminder }

    public var id: UUID
    public var kind: Kind
    /// A ping's session; a reminder: the session that set it, if one did.
    public var source: String?
    public var text: String
    /// Pings of its session it took the place of, counting itself.
    public var count: Int
    /// Item keys of what it links: `task:12`, `file:<id>`, `artifact:<url>`, `github:<url>`, `session:<id>`.
    public var links: [String]
    public var at: Date
    /// Read (a ping), done (a reminder).
    public var readAt: Date?
    /// A reminder's time, until it comes.
    public var dueAt: Date?
    /// The texts this ping had before newer ones of its session replaced them, newest first (T-511).
    public var replaced: [String]?
    /// A reminder's own project, when what it links has none: the one the Projects filter showed alone as it was made (T-916).
    public var project: String?

    public init(id: UUID = UUID(), kind: Kind, source: String? = nil, text: String, count: Int = 1, links: [String] = [], at: Date,
                readAt: Date? = nil, dueAt: Date? = nil, replaced: [String]? = nil, project: String? = nil) {
        self.id = id
        self.kind = kind
        self.source = source
        self.text = text
        self.count = count
        self.links = links
        self.at = at
        self.readAt = readAt
        self.dueAt = dueAt
        self.replaced = replaced
        self.project = project
    }

    /// Only what a row can't do without is required: its kind, text and time.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        kind = try c.decode(Kind.self, forKey: .kind)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        text = try c.decode(String.self, forKey: .text)
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 1
        links = (try? c.decodeIfPresent([String].self, forKey: .links)) ?? []
        at = try c.decode(Date.self, forKey: .at)
        readAt = try? c.decodeIfPresent(Date.self, forKey: .readAt)
        dueAt = try? c.decodeIfPresent(Date.self, forKey: .dueAt)
        replaced = try? c.decodeIfPresent([String].self, forKey: .replaced)
        project = try? c.decodeIfPresent(String.self, forKey: .project)
    }

    /// Not read nor done, and its time came.
    public func unread(now: Date) -> Bool {
        readAt == nil && (dueAt.map { $0 <= now } ?? true)
    }

    /// A session's ping the user hasn't read.
    public func isUnreadPing(now: Date) -> Bool { kind == .session && unread(now: now) }
}

extension Notice: Editable {
    /// What the user changes of a reminder or ping: done or read, its time, words and project.
    public static var editFields: [ItemField<Notice>] {
        [ItemField("text", \.text), ItemField("at", \.at), ItemField("readAt", \.readAt), ItemField("dueAt", \.dueAt),
         ItemField("project", \.project), ItemField("links", \.links)]
    }
}

/// What `reminders.json` keeps: reminders and pings (T-893).
public struct NoticeStore: Codable, Sendable {
    public var notices: [Notice]
    /// When the user last looked at what waits: who waits and the menu bar's mark breathe for what came after.
    public var waitsSeenAt: Date
    /// Review requests that had their banner, by key, for a month: none repeats.
    public var githubEvents: [String: Date]
    /// Rows the last read couldn't decode: the file then goes aside before HQ saves over it.
    public var dropped = 0

    enum CodingKeys: String, CodingKey { case notices, waitsSeenAt = "bellSeenAt", githubEvents }

    public init(notices: [Notice] = [], waitsSeenAt: Date = .distantPast, githubEvents: [String: Date] = [:]) {
        self.notices = notices
        self.waitsSeenAt = waitsSeenAt
        self.githubEvents = githubEvents
    }

    /// Every key may be missing, and a row that doesn't decode costs that row only: a field added later, or a new
    /// case an older build doesn't know, never empties the reminders.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notices = []
        if var rows = try? c.nestedUnkeyedContainer(forKey: .notices) {
            while !rows.isAtEnd {
                if let row = try? rows.decode(Notice.self) {
                    notices.append(row)
                } else {
                    _ = try? rows.decode(Skipped.self)
                    dropped += 1
                }
            }
        }
        waitsSeenAt = (try? c.decodeIfPresent(Date.self, forKey: .waitsSeenAt)) ?? .distantPast
        githubEvents = (try? c.decodeIfPresent([String: Date].self, forKey: .githubEvents)) ?? [:]
    }

    /// Reads past one row.
    private struct Skipped: Decodable { init(from decoder: Decoder) {} }

    /// How many replaced texts a ping keeps.
    public static let replacedKept = 9

    /// A session pings the user (`hq ping`, T-893): its unread ping takes the new words in, its links first, else a new
    /// one. The row, for its banner.
    public mutating func ping(_ text: String, source: String?, links: [String], now: Date) -> Notice {
        if source != nil, let index = notices.firstIndex(where: { $0.source == source && $0.isUnreadPing(now: now) && $0.dueAt == nil }) {
            var row = notices[index]
            if row.text != text { row.replaced = Array(([row.text] + (row.replaced ?? [])).prefix(Self.replacedKept)) }
            row.text = text
            row.count += 1
            row.links = links + row.links.filter { !links.contains($0) }
            row.at = now
            notices[index] = row
            return row
        }
        let row = Notice(kind: .session, source: source, text: text, links: links, at: now)
        notices.append(row)
        return row
    }

    /// Reminders whose time came: due, dated at their time and unread again (T-921). The ones that came, for their banners.
    public mutating func fireDue(now: Date) -> [Notice] {
        var fired: [Notice] = []
        for index in notices.indices {
            guard let due = notices[index].dueAt, due <= now else { continue }
            notices[index].dueAt = nil
            notices[index].at = due
            notices[index].readAt = nil
            fired.append(notices[index])
        }
        return fired
    }
}
