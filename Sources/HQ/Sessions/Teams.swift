import AppKit
import HQKit
import SwiftUI

extension AppModel {
    /// The cards the grid shows: the top-level sessions; while the search filters, those with a match in their team.
    var shownRoots: [SessionItem] {
        let roots = projectFilter.isFiltering ? gridRoots.filter(shows) : gridRoots
        guard !search.isEmpty else { return roots }
        let matches = Set(filteredGrid.map(\.id))
        let tree = sessionTree
        return roots.filter { root in matches.contains(root.id) || tree.rows(under: root.id).contains { matches.contains($0.id) } }
    }

    /// What a card shows: its session and role, its team, and the selection, the open team and blinking among them.
    func cardContent(_ session: SessionItem, tree: SessionTree? = nil, open: SessionItem.ID?, selected: SessionItem.ID?, width: CGFloat) -> CardContent {
        let tree = tree ?? sessionTree
        let team = self.team(of: session.id, in: tree).map { TeamMember(session: $0.session, depth: $0.depth, role: role(named: $0.session.role)) }
        let everyone = [session] + team.map(\.session)
        return CardContent(session: session, role: role(named: session.role), team: team, open: open == session.id && !team.isEmpty,
                           selected: everyone.contains { $0.id == selected } ? selected : nil,
                           blinking: everyone.contains(where: blinks), trayRoom: SessionCard.trayRoom(width))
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
        let close = { [weak self] in
            for item in closing.reversed() { self?.closeSession(item.id, force: true) }
        }
        if Store.isOverridden {
            ghosttyLog.append("confirm close team \(id), \(open.count) sessions" + tasks)
            return close()
        }
        let alert = NSAlert()
        alert.messageText = "Close “\(top.name)” and its team, \(open.count) session\(open.count == 1 ? "" : "s")?"
        alert.informativeText = "Each one quits its Claude and closes its terminal; they go to Closed Sessions, where Resume brings each back."
            + (waiting.isEmpty ? "" : " \(waiting.count == 1 ? "One waits" : "\(waiting.count) wait") on you and stay\(waiting.count == 1 ? "s" : "") open: answer \(waiting.count == 1 ? "it" : "them") first.") + tasks
        alert.addButton(withTitle: "Close \(open.count) Session\(open.count == 1 ? "" : "s")")
        alert.addButton(withTitle: "Cancel")
        let finish = { (response: NSApplication.ModalResponse) in
            if response == .alertFirstButtonReturn { close() }
        }
        if let window = window.map({ $0.attachedSheet ?? $0 }) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// A session's menu; from a task's or a PR's faces, with a new session on it too.
    func faceMenu(_ id: String, task: Int? = nil, pullRequest: GitHubItem? = nil) -> NSMenu? {
        guard let session = session(id) else { return nil }
        return NSHostingMenu(rootView: SessionMenu(session: session, task: task, pullRequest: pullRequest).environment(self))
    }
}
