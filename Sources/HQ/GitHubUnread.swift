import Foundation
import HQKit

/// What's new on a PR or an issue since the user last looked (DESIGN.md §6, T-893): what people wrote after its read mark
/// and the user's own last word on it. Its row counts them; opening it, answering on GitHub, reading it on github.com or
/// Mark as Read clears them.
extension AppModel {
    static func readKey(_ url: String) -> String { "read:\(url)" }

    /// Comments, reviews with something in them, replies and mentions by people, newest last. An approval with no words
    /// is the pill's news, not this.
    func newActivity(_ item: GitHubItem) -> [GitHubItem.Activity] {
        guard let mark = seen[Self.readKey(item.url)] else { return [] }
        let said = written(item)
        let viewer = github?.viewer ?? ""
        let answered = said.filter { $0.author == viewer }.map(\.at).max() ?? .distantPast
        return said.filter { $0.author != viewer && $0.at > max(mark, answered) && !$0.bot && ($0.kind != .approved || $0.text != nil) }
    }

    /// Its reviews and comments; an issue's, the comment that made its thread unread.
    private func written(_ item: GitHubItem) -> [GitHubItem.Activity] {
        guard item.kind == .issue, let latest = githubThread(item.url)?.latest else { return item.activity }
        return item.activity + [latest]
    }

    func githubThread(_ url: String) -> GitHubThreads.Thread? {
        github?.threads?.first { $0.url == url }
    }

    /// Opened in HQ, or read on github.com: nothing new on it any more.
    func markGitHubRead(_ url: String) {
        guard let item = githubItem(url), !newActivity(item).isEmpty else { return }
        let old = seen[Self.readKey(url)]
        seen[Self.readKey(url)] = .now
        registerUndo("Mark as Read") { $0.seen[Self.readKey(url)] = old }
    }

    /// Mark as Unread: what people wrote last is new again.
    func markGitHubUnread(_ url: String) {
        guard let item = githubItem(url), let last = lastWritten(item) else { return }
        let old = seen[Self.readKey(url)]
        seen[Self.readKey(url)] = last.at.addingTimeInterval(-1)
        registerUndo("Mark as Unread") { $0.seen[Self.readKey(url)] = old }
    }

    /// Mark as Unread is on: nothing new, and someone wrote on it.
    func canMarkUnread(_ item: GitHubItem) -> Bool {
        newActivity(item).isEmpty && lastWritten(item) != nil
    }

    private func lastWritten(_ item: GitHubItem) -> GitHubItem.Activity? {
        let viewer = github?.viewer ?? ""
        return written(item).last { $0.author != viewer && !$0.bot && ($0.kind != .approved || $0.text != nil) }
    }

    /// A PR's window opens at the first thing new on it, and reads it.
    func openingGitHub(_ url: String) {
        guard let item = githubItem(url) else { return }
        if let first = newActivity(item).first?.url, first.hasPrefix(url) { githubPage = (url, first) }
        if !newActivity(item).isEmpty { seen[Self.readKey(url)] = .now }
    }

    /// GitHub's unread threads as `/notifications` answered: those gone from it since were read on github.com.
    func noteThreads(_ threads: [GitHubThreads.Thread]) {
        guard var snapshot = github, snapshot.threads != threads else { return }
        if let before = snapshot.threads {
            for url in GitHubThreads.read(before: before, now: threads, floor: githubFloor()) where seen[Self.readKey(url)] != nil {
                guard let item = githubItem(url), !newActivity(item).isEmpty else { continue }
                seen[Self.readKey(url)] = .now
                AppLog.write("read on GitHub: \(item.reference)", to: "notices.log")
            }
        }
        snapshot.threads = threads
        github = snapshot
        seedReadMarks()
    }

    /// What HQ sees for the first time is read as of now, but what GitHub says is unread: news from just before its
    /// thread changed. An unread GitHub row of the notification center shows on its PR instead. Marks of what GitHub no
    /// longer sends go.
    func seedReadMarks() {
        guard let snapshot = github else { return }
        var marks = seen
        let threads = Dictionary((snapshot.threads ?? []).map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        var rows: [String: Date] = [:]
        for row in notices where row.kind == .github && row.readAt == nil {
            if let url = row.source { rows[url] = min(rows[url] ?? row.at, row.at) }
        }
        let viewer = snapshot.viewer
        for item in snapshot.items where marks[Self.readKey(item.url)] == nil {
            if let at = rows[item.url] {
                marks[Self.readKey(item.url)] = at.addingTimeInterval(-1)
            } else if let thread = threads[item.url] {
                let latest = item.activity.last { $0.author != viewer && !$0.bot }?.at ?? thread.updatedAt
                marks[Self.readKey(item.url)] = min(latest, thread.updatedAt).addingTimeInterval(-1)
            } else {
                marks[Self.readKey(item.url)] = .now
            }
        }
        let known = Set(snapshot.items.map { Self.readKey($0.url) })
        marks = marks.filter { !$0.key.hasPrefix("read:") || known.contains($0.key) }
        if marks != seen { seen = marks }
    }

    /// Mentions and replies outside the inbox, while something in them is new: the inbox's Replies group, the latest first.
    var prReplies: [GitHubItem] {
        let replies = (github?.threads ?? []).filter(\.asksTheUser).compactMap { githubItem($0.url) }
            .filter { !inInbox($0) && !newActivity($0).isEmpty }
        return inShownProjects(replies) { $0.pullRequest($1) }
            .sorted { (newActivity($0).last?.at ?? .distantPast, $0.url) > (newActivity($1).last?.at ?? .distantPast, $1.url) }
    }

    /// An open PR the user reviews or wrote: its place is one of the inbox's other groups.
    func inInbox(_ item: GitHubItem) -> Bool {
        item.kind == .pullRequest && (item.state == .open || item.state == .draft) && (item.mine || item.reviewRequested || item.reviewedByMe)
    }

    /// A PR row's date column (T-939): a Replies row's latest word, "Mentioned you" or "Replied", else `PRRow.date`.
    func prDate(_ item: GitHubItem) -> (what: String, at: Date) {
        guard !inInbox(item), let thread = githubThread(item.url), thread.asksTheUser else { return PRRow.date(item) }
        return (thread.reason == "comment" ? "Replied" : "Mentioned you", newActivity(item).last?.at ?? thread.updatedAt)
    }
}
