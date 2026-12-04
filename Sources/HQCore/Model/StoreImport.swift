import Foundation
import HQKit
import SwiftData

// One release (v22): HQ kept sessions, artifacts and seen marks in SwiftData until v21. A launch with no sessions.json
// reads them from HQ.store once and writes the JSON files; HQ.store stays as it was. Goes in v23.

/// A session as v21's store kept it.
@Model
nonisolated final class SessionRecord {
    var sessionID: String = ""
    var customName: String?
    var title: String?
    var renamed: String?
    var firstPrompt: String?
    var stateKey: String = "idle"
    var unread: Bool = false
    var since: Date = Date.now
    var lastActivity: Date = Date.now
    var cwd: String = ""
    var repo: String = ""
    var branch: String = ""
    var origin: String?
    var started: Date = Date.now
    var pid: Int = 0
    var tty: String?
    var inGhostty: Bool = true
    var tool: String?
    var toolInput: String?
    var toolDetail: String?
    var question: String?
    var options: [String] = []
    var questionCount: Int = 0
    var planPath: String?
    var error: String?
    var lastMessage: String?
    var transcriptPath: String?
    var order: Double = 0
    var closedAt: Date?
    var faceSalt: Int = 0
    var links: [String] = []
    var faceID: String?
    var parentID: String?
    var role: String?
    var project: String?

    init(sessionID: String) {
        self.sessionID = sessionID
    }

    var item: SessionItem {
        let state = SessionState(key: stateKey) ?? .idle
        return SessionItem(id: sessionID, customName: customName, title: title, renamed: renamed, firstPrompt: firstPrompt,
                           live: SessionLive(status: SessionStatus(state: state, unread: unread, since: since, lastActivity: lastActivity),
                                             tool: tool, toolInput: toolInput, toolDetail: toolDetail, question: question, options: options,
                                             questionCount: questionCount, planPath: planPath, error: error, lastMessage: lastMessage),
                           cwd: cwd, repo: repo, branch: branch, origin: origin, started: started,
                           pid: pid > 0 ? Int32(pid) : nil, tty: tty, inGhostty: inGhostty, transcriptPath: transcriptPath,
                           order: order,
                           // A session that ended before the cockpit has no closing time: its state's.
                           closedAt: closedAt ?? (state == .ended ? since : nil),
                           faceSalt: faceSalt, links: links, faceID: faceID, parent: parentID, role: role, project: project)
    }
}

/// An artifact as v21's store kept it.
@Model
final class ArtifactRecord {
    var url: String = ""
    var title: String = ""
    var session: String?
    var published: Date = Date.now
    var tasks: [Int] = []
    var project: String?
    var tags: [String] = []
    var pinned: Bool = false

    init(url: String) {
        self.url = url
    }

    var item: ArtifactItem? {
        URL(string: url).map { ArtifactItem(id: $0, title: title, session: session, published: published, tasks: tasks,
                                         project: project, tags: tags, pinned: pinned) }
    }
}

/// A seen mark as v21's store kept it.
@Model
final class SeenRecord {
    var key: String = ""
    var seenAt: Date = Date.now

    init(key: String, seenAt: Date) {
        self.key = key
        self.seenAt = seenAt
    }
}

/// What v21's store held, newest row first where a key had two.
struct StoreImport {
    var sessions: [SessionItem]
    var artifacts: [ArtifactItem]
    var seen: [SeenKey: Date]

    /// Reads a v21 store; nil when it doesn't open or a kind doesn't read, with the reason.
    static func read(_ url: URL) -> Result<StoreImport, Error> {
        Result {
            let container = try ModelContainer(for: SessionRecord.self, ArtifactRecord.self, SeenRecord.self,
                                               configurations: ModelConfiguration(url: url))
            let context = ModelContext(container)
            let sessions = newest(try context.fetch(FetchDescriptor<SessionRecord>()), by: \.sessionID) { $0.lastActivity > $1.lastActivity }
            let artifacts = newest(try context.fetch(FetchDescriptor<ArtifactRecord>()), by: \.url) { $0.published > $1.published }
            let seen = newest(try context.fetch(FetchDescriptor<SeenRecord>()), by: \.key) { $0.seenAt > $1.seenAt }
            return StoreImport(sessions: sessions.map(\.item), artifacts: artifacts.compactMap(\.item),
                               seen: Dictionary(seen.compactMap { record in SeenKey(rawValue: record.key).map { ($0, record.seenAt) } },
                                                uniquingKeysWith: max))
        }
    }

    /// One record per key: the newer of two.
    private static func newest<Record>(_ records: [Record], by key: KeyPath<Record, String>, newer: (Record, Record) -> Bool) -> [Record] {
        var kept: [String: Record] = [:]
        var order: [String] = []
        for record in records {
            let id = record[keyPath: key]
            if let other = kept[id] {
                if newer(record, other) { kept[id] = record }
            } else {
                kept[id] = record
                order.append(id)
            }
        }
        return order.compactMap { kept[$0] }
    }
}
