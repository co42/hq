import AppKit
import HQKit
import SwiftUI

extension AppModel {
    /// The cards the grid shows: the top-level sessions; while the search filters, those with a match in their team.
    var shownRoots: [SessionItem] {
        let roots = settings.projectFilter.isFiltering ? gridRoots.filter(shows) : gridRoots
        guard !search.isEmpty else { return roots }
        let matches = Set(filteredGrid.map(\.id))
        let tree = sessionTree
        return roots.filter { root in matches.contains(root.id) || tree.rows(under: root.id).contains { matches.contains($0.id) } }
    }

    /// Show or hide a team's sessions in its card: one team open at a time.
    func toggleTeam(_ id: SessionItem.ID) {
        if openTeam == id { return foldTeam() }
        guard !team(of: id).isEmpty else { return }
        foldTeam()
        openTeam = id
    }

    /// The open team folds; one of its sessions that was selected hands the selection to its top card.
    func foldTeam() {
        guard let open = openTeam else { return }
        if let selected = selectedSession, selected != open, sessionTree.root(of: selected) == open { selectedSession = open }
        openTeam = nil
    }

    /// A session brought back shows where it sits: a parent's team opens on it, so a resume never comes back hidden,
    /// folded under its card (T-1231).
    func showTeam(of id: SessionItem.ID) {
        let root = sessionTree.root(of: id)
        guard root != id, openTeam != root else { return }
        openTeam = root
    }

    /// Selects a session: a selection that leaves the open team folds it, and one inside a folded team opens it.
    func selectSession(_ id: SessionItem.ID) {
        let root = sessionTree.root(of: id)
        if let open = openTeam, root != open { foldTeam() }
        if root != id, openTeam != root { openTeam = root }
        if selectedSession != id { selectedSession = id }
    }

    /// A session in drags.log: its id's start and its name.
    func dragLabel(_ id: SessionItem.ID) -> String {
        "\(id.prefix(8)) “\(session(id).map { MenuAction.short($0.name) } ?? "gone")”"
    }

    /// A session's place in drags.log: under its parent, or at the top level.
    func dragPlace(_ parent: SessionItem.ID?) -> String {
        parent.map { "under \(dragLabel($0))" } ?? "at the top level"
    }

    /// A session's drop or drop menu choice, with what it changed (T-716).
    func logDrop(_ line: String) {
        AppLog.write(line, to: "drags.log")
    }

    /// A session can go under `target`: another running one, not of its own team below it. Both as their cards show them now.
    func canDrop(_ id: SessionItem.ID, on target: SessionItem.ID) -> Bool {
        let (id, target) = (currentID(of: id), currentID(of: target))
        return id != target && session(target)?.isRunning == true && sessionTree.canMove(id, under: target)
    }

    /// A team's open sessions: its top card's, then the ones under it, depth first.
    func openSessions(ofTeam id: SessionItem.ID) -> [SessionItem] {
        ([session(id)].compactMap { $0 } + team(of: id).map(\.session)).filter(\.isRunning)
    }

    /// Close Team (N sessions)…: asks with the count, then closes each one as Close Session does. One that waits on the
    /// user is left for them to answer, and the alert says so; the ones with background tasks are named, and the one
    /// answer stops them too (T-830).
    func closeTeam(_ id: SessionItem.ID) {
        let open = openSessions(ofTeam: id)
        guard let top = session(id), !open.isEmpty else { return }
        let waiting = open.filter { if case .waiting = $0.status.state { true } else { false } }
        let closing = open.filter { item in !waiting.contains { $0.id == item.id } }
        let tasks = backgroundSentence(closing, "closing")
        let question = Question(
            title: "Close “\(top.name)” and its team, \(open.count) session\(open.count == 1 ? "" : "s")?",
            detail: "Each one quits its Claude and closes its terminal; they go to Closed Sessions, where Resume brings each back."
                + (waiting.isEmpty ? "" : " \(waiting.count == 1 ? "One waits" : "\(waiting.count) wait") on you and stay\(waiting.count == 1 ? "s" : "") open: answer \(waiting.count == 1 ? "it" : "them") first.") + tasks,
            buttons: ["Close \(open.count) Session\(open.count == 1 ? "" : "s")", "Cancel"],
            line: "confirm close team \(id), \(open.count) sessions" + tasks)
        ask(question) { [weak self] yes in
            if yes { for item in closing.reversed() { self?.closeSession(item.id, force: true) } }
        }
    }
}
