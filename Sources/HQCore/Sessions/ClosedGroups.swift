import AppKit
import HQKit
import SwiftUI

extension AppModel {
    /// Closed Sessions at rest as teams: each under its top session, the team that closed last first.
    var closedGroups: [ClosedGroup] { closedGroups(of: closedSessions) }

    /// What a search looks in: the closed sessions and the conversations before /clear (T-932).
    var searchableClosed: [SessionItem] {
        (closedSessions + clearedSessions).sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
    }

    /// These closed sessions as teams, each under its top session, the team that closed last first.
    func closedGroups(of closed: [SessionItem]) -> [ClosedGroup] {
        let ids = Set(closed.map(\.id))
        let tree = sessionTree
        // When each session, or one under it, last closed.
        var newest: [String: Date] = [:]
        for item in closed {
            let at = item.closedAt ?? .distantPast
            for id in [item.id] + tree.ancestors(of: item.id) where newest[id].map({ $0 < at }) ?? true { newest[id] = at }
        }
        // An open session between two closed ones adds no row and no step.
        func walk(_ parent: String, _ depth: Int, into rows: inout [(session: SessionItem, depth: Int)]) {
            let children = tree.children(of: parent).filter { newest[$0] != nil }
            for child in children.sorted(by: { (newest[$0] ?? .distantPast) > (newest[$1] ?? .distantPast) }) {
                if ids.contains(child), let item = session(child) {
                    rows.append((item, depth))
                    walk(child, depth + 1, into: &rows)
                } else {
                    walk(child, depth, into: &rows)
                }
            }
        }
        var groups: [ClosedGroup] = []
        var placed = Set<String>()
        for item in closed {
            let top = tree.root(of: item.id)
            guard placed.insert(top).inserted, let head = session(top) else { continue }
            var rows: [(session: SessionItem, depth: Int)] = []
            walk(top, 1, into: &rows)
            groups.append(ClosedGroup(head: head, rows: rows))
        }
        return groups
    }

    /// The teams with every word of the query in a session's name, tasks' keys and titles, role or folder: found in its rows,
    /// the team shows open with those, each with the rows above it; found in its top session alone, folded as it was. And how
    /// many closed sessions matched. A search finds the conversations before /clear too; none shows at rest (T-932).
    func closedGroups(matching query: String) -> (groups: [ClosedGroup], found: Int) {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return (closedGroups, closedSessions.count) }
        let groups = closedGroups(of: searchableClosed)
        var taskText: [String: String] = [:]
        for task in tasks where !task.sessions.isEmpty {
            for id in task.sessions { taskText[id, default: ""] += " \(task.key) \(task.title)" }
        }
        func matches(_ item: SessionItem) -> Bool {
            let text = "\(item.name) \(item.role ?? "") \(item.repo) \(item.branch) \(item.cwd)\(taskText[item.id] ?? "")".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        var found = 0
        var shown: [ClosedGroup] = []
        for group in groups {
            let rows = group.rows
            var kept = Array(repeating: false, count: rows.count)
            for index in rows.indices where matches(rows[index].session) {
                found += 1
                kept[index] = true
                var depth = rows[index].depth
                for above in rows[..<index].indices.reversed() where depth > 1 && rows[above].depth < depth {
                    kept[above] = true
                    depth = rows[above].depth
                }
            }
            let headMatches = matches(group.head)
            if headMatches, group.head.closedAt != nil { found += 1 }
            if kept.contains(true) {
                shown.append(ClosedGroup(head: group.head, rows: rows.indices.filter { kept[$0] }.map { rows[$0] }, searched: true))
            } else if headMatches {
                shown.append(group)
            }
        }
        return (shown, found)
    }
}
