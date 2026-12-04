import AppKit
import HQKit

extension AppModel {
    /// What a Claude session learns at its start, on resume, after a compact and after /clear (PLAN.md §7): what it works
    /// on, who started it, how to keep HQ current, then its role's text, the whole never past what a hook can add.
    func startContext(_ id: SessionItem.ID) -> String {
        var lines: [String] = []
        let mine = tasks(of: id)
        if mine.isEmpty {
            lines.append("HQ tracks this session. It works on no task yet: `hq ctx` shows what is doing in its project.")
        } else {
            lines.append("HQ tracks this session. It works on: " + mine.prefix(5).map { "\($0.key) \($0.title) (\($0.status.rawValue))" }.joined(separator: "; ") + ".")
            // A reminder that came back on one of its tasks: the session sent to it should see why.
            let keys = Set(mine.map { ModalRoute.task($0.id).selectionKey })
            for reminder in notices.filter({ $0.kind == .reminder && $0.readAt == nil && ($0.dueAt ?? .distantFuture) <= now && $0.links.contains(where: keys.contains) }).prefix(3) {
                lines.append("A reminder is due on it: \(reminder.text)")
            }
        }
        // Its team: the session that started it, which it reports to, and the ones it started.
        if let parent = parentSession(of: id) {
            let role = role(named: parent.role).map { " (\($0.name))" } ?? ""
            lines.append(parent.closedAt == nil
                         ? "The session “\(parent.name)”\(role) started this one: this session reports to it. Message it with SendMessage, to “\(parent.name)”."
                         : "The session “\(parent.name)”\(role) started this one; it has ended.")
        }
        let team = sessionTree.rows(under: id).filter { session($0.id)?.closedAt == nil }.count
        if team > 0 {
            lines.append("This session started \(team == 1 ? "1 session that reports" : "\(team) sessions that report") to it: `hq ctx` lists them with their state and task.")
        }
        lines.append("Load the hq skill before you change a task or notify the user, and hq-files before you write a note. "
                     + "Artifacts you publish land in HQ on their own.")
        let text = lines.joined(separator: "\n")
        guard let role = role(named: session(id)?.role) else { return text }
        let summary = role.line.isEmpty ? role.name : "\(role.name): \(role.line)"
        let head = "\n\nThis session's role is \(summary)\(summary.last.map { ".!?".contains($0) } == true ? "" : ".") Its text, from HQ:\n\n"
        let cut = "\n\n[HQ cut the role's text here: Claude Code takes \(Self.hookTextLimit) characters from a hook. `hq role show \(role.name)` prints it whole.]"
        // Claude Code counts UTF-16 units; a margin stays under its cap.
        let room = Self.hookTextLimit - 100 - text.utf16.count - head.utf16.count
        guard role.text.utf16.count > room else { return text + head + role.text }
        var kept = "", used = 0
        for character in role.text {
            used += character.utf16.count
            if used > room - cut.utf16.count { break }
            kept.append(character)
        }
        return text + head + kept + cut
    }
}
