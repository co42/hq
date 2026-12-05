import AppKit
import HQKit

extension AppModel {
    /// A session with nothing in it: no prompt, no name or title, no link, no task. Nothing to resume either.
    func isEmptySession(_ item: SessionItem) -> Bool {
        item.customName == nil && (item.title ?? "").isEmpty && item.firstPrompt == nil && item.links.isEmpty && tasks(of: item.id).isEmpty
    }

    /// An empty session that ended leaves no record, in Closed Sessions or the store.
    func forgetIfEmpty(_ id: SessionItem.ID) -> Bool {
        guard let item = session(id), !item.isRunning, isEmptySession(item) else { return false }
        forget(id)
        return true
    }

    func forget(_ id: SessionItem.ID) {
        runtime.titleWatchers.removeValue(forKey: id)?.cancel()
        runtime.backgroundHandles.removeValue(forKey: id)
        runtime.transcripts.removeValue(forKey: id)
        sessions.removeAll { $0.id == id }
    }

    /// Closed in the last 14 days, newest first; a closed parent still on the grid for its team isn't, nor a conversation
    /// before /clear (T-932).
    var closedSessions: [SessionItem] { closedLists.closed.compactMap { session($0) } }

    /// Conversations before /clear closed in the last 14 days, newest first: Closed Sessions shows them to a search only (T-932).
    var clearedSessions: [SessionItem] { closedLists.cleared.compactMap { session($0) } }

    private var closedLists: (closed: [SessionItem.ID], cleared: [SessionItem.ID]) {
        let versions = [sessionsStructure, tasksVersion]
        if closedCache?.versions != versions {
            let tree = sessionTree
            let latest = Dictionary(sessions.map { ($0.cardID, $0.started) }, uniquingKeysWith: max)
            var ended: [(id: SessionItem.ID, at: Date, continued: Bool)] = []
            for item in sessions {
                guard let at = item.closedAt, !tree.isShown(item.id) else { continue }
                ended.append((item.id, at, (latest[item.cardID] ?? .distantPast) > item.started))
            }
            ended.sort { $0.at > $1.at }
            closedCache = (versions, ended)
            Self.closedBuilds += 1
        }
        let recent = now.addingTimeInterval(-14 * 86_400)
        let shown = (closedCache?.ended ?? []).prefix { $0.at >= recent }
        return (shown.filter { !$0.continued }.map(\.id), shown.filter(\.continued).map(\.id))
    }

    /// Tasks a session works on.
    func tasks(of session: String) -> [TaskItem] {
        if sessionTasksCache?.version != tasksVersion {
            var index: [String: [Int]] = [:]
            for task in tasks { for id in Set(task.sessions) { index[id, default: []].append(task.id) } }
            sessionTasksCache = (tasksVersion, index)
        }
        return (sessionTasksCache?.tasks[session] ?? []).compactMap { task($0) }
    }

    /// The sessions on a task: open ones, then with `includeEnded` the ended ones, latest first.
    func sessions(on id: Int, includeEnded: Bool = false) -> [SessionItem] {
        var seen = Set<String>()
        let linked = (task(id)?.sessions ?? []).filter { seen.insert($0).inserted }
        return Self.openFirst(linked.compactMap { session($0) }, includeEnded: includeEnded)
    }

    /// Open sessions in their order, then the ended ones when asked, the latest to end first.
    /// Sessions by what matters most, for the one face a row shows: one that needs the user, one working, the latest
    /// active open one, then ended ones, latest first.
    func byImportance(_ sessions: [SessionItem]) -> [SessionItem] {
        func rank(_ item: SessionItem) -> Int { !item.isRunning ? 0 : item.waitsOnUser ? 3 : item.isWorking ? 2 : 1 }
        return sessions.sorted { (rank($0), lastActivity($0)) > (rank($1), lastActivity($1)) }
    }

    /// When a session last sent a hook event, tool calls kept aside included.
    func lastActivity(_ session: SessionItem) -> Date {
        max(runtime.activity[session.id] ?? .distantPast, session.status.lastActivity)
    }

    /// The tool calls kept aside go into the sessions: on the clock's tick, and before a save at quit.
    func settleActivity() {
        guard !runtime.activity.isEmpty else { return }
        let pending = runtime.activity
        runtime.activity = [:]
        for (id, date) in pending {
            guard var item = session(id), date > item.status.lastActivity else { continue }
            item.status.lastActivity = date
            put(item)
        }
    }

    static func openFirst(_ sessions: [SessionItem], includeEnded: Bool) -> [SessionItem] {
        let open = sessions.filter { $0.closedAt == nil }
        guard includeEnded else { return open }
        return open + oneCardEach(sessions).filter { $0.closedAt != nil }.sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
    }

    /// One entry per card: an ended session leaves a list that holds a later conversation of its card (after /clear).
    static func oneCardEach(_ sessions: [SessionItem]) -> [SessionItem] {
        sessions.filter { item in
            item.closedAt == nil || !sessions.contains { $0.id != item.id && $0.cardID == item.cardID && $0.started > item.started }
        }
    }
}

extension AppModel {
    /// The grid, filtered by the search field.
    var filteredGrid: [SessionItem] {
        let sessions = shownSessions
        guard !search.isEmpty else { return sessions }
        return sessions.filter { $0.searchText.localizedStandardContains(search) }
    }
}
