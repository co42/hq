import AppKit
import HQKit

extension AppModel {
    func put(_ item: SessionItem) {
        if !prompts.isEmpty { endPrompts(after: nil, of: item) }
        if let index = sessions.firstIndex(where: { $0.id == item.id }) {
            if sessions[index] != item {
                keepsStructure = sessions[index].structure == item.structure
                sessions[index] = item
            }
        } else {
            sessions.append(item)
        }
    }

    func session(_ id: String?) -> SessionItem? {
        // The index follows every change of the sessions: an id it lacks has no session.
        guard let id, let index = sessionPlaces[id] else { return nil }
        if sessions.indices.contains(index), sessions[index].id == id { return sessions[index] }
        return sessions.first { $0.id == id }
    }

    /// Each session's place in `sessions`, by id, until their structure changes.
    var sessionPlaces: [String: Int] {
        if sessionIndexCache?.version != sessionsStructure {
            sessionIndexCache = (sessionsStructure, Dictionary(sessions.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }))
        }
        return sessionIndexCache?.index ?? [:]
    }

    /// A session by the start of its id, when only one matches.
    func session(prefix: String) -> SessionItem? {
        let found = sessions.filter { $0.id.hasPrefix(prefix.lowercased()) }
        return found.count == 1 ? found[0] : nil
    }

    /// The grid, in the user's order. A Claude outside Ghostty that hasn't had a prompt yet stays off it: the claude daemon
    /// starts spares around background sessions and kills them seconds later (T-354).
    var gridSessions: [SessionItem] {
        // Reading them makes the views that use the grid follow them.
        _ = (sessions.count, tasks.count)
        let versions = [sessionsStructure, tasksVersion]
        if let gridCache, gridCache.versions == versions { return gridCache.grid.compactMap { session($0) } }
        let grid = sessions.filter(isOpenCard).sorted { ($0.order, $0.started) < ($1.order, $1.started) }
        gridCache = (versions, grid.map(\.id))
        return grid
    }

    private func isOpenCard(_ item: SessionItem) -> Bool {
        item.onGrid && !(item.isRunning && !item.inGhostty && isEmptySession(item))
    }

    /// Sessions as teams: a session another one started sits under it (DESIGN.md §4).
    var sessionTree: SessionTree {
        _ = (sessions.count, tasks.count)
        let versions = [sessionsStructure, tasksVersion]
        if let sessionTreeCache, sessionTreeCache.versions == versions { return sessionTreeCache.tree }
        Self.sessionTreeBuilds += 1
        let tree = SessionTree(sessions.map { SessionTree.Node(id: $0.id, parent: $0.parent, order: $0.order, started: $0.started, open: isOpenCard($0)) })
        sessionTreeCache = (versions, tree)
        return tree
    }

    /// How many trees were built, for the self-test.
    static var sessionTreeBuilds = 0
    /// How many Closed Sessions lists were built, for the self-test.
    static var closedBuilds = 0

    /// The grid's cards: the top-level sessions, and a closed one while a session of its team is open, faded.
    var gridRoots: [SessionItem] {
        sessionTree.roots.compactMap { session($0) }
    }

    /// The sessions inside a team's card, depth first: open ones, and a closed one while one under it is open.
    func team(of id: SessionItem.ID, in tree: SessionTree? = nil) -> [(session: SessionItem, depth: Int)] {
        (tree ?? sessionTree).rows(under: id).compactMap { row in session(row.id).map { ($0, row.depth) } }
    }

    /// A role by its name, case ignored: nil when no note has it (deleted: its sessions lose the chip).
    func role(named name: String?) -> RoleItem? {
        name.flatMap { name in roles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
    }

    /// The session that started it, when it's still known.
    func parentSession(of id: SessionItem.ID) -> SessionItem? {
        session(sessionTree.parent(of: id))
    }

    /// The session a card or row shows now: itself while it runs, else the one continuing it after /clear. A drop or a
    /// menu holds the ids the page showed when it began; each move takes them through here when it runs.
    func currentID(of id: SessionItem.ID) -> SessionItem.ID {
        guard let item = session(id), !item.isRunning else { return id }
        return sessions.filter { $0.cardID == item.cardID && $0.isRunning && $0.started > item.started }.max { $0.started < $1.started }?.id ?? id
    }

    /// The session going on after /clear ended this one, nil while it runs or when nothing continues it.
    func continuing(_ id: SessionItem.ID) -> SessionItem? {
        let current = currentID(of: id)
        return current == id ? nil : session(current)
    }
}
