import Foundation
import HQKit

/// What the page shows under items, and the PRs' review state.
extension AppModel {
    /// Dismiss on a review request: out of Needs You and the Review group, no longer orange, "Dismissed", until the user's
    /// review is asked again or a commit lands (T-693). On one of the user's PRs: out of Yours until it changes (T-818).
    func dismissReview(_ url: String) {
        let old = seen["dismiss:\(url)"]
        seen["dismiss:\(url)"] = .now
        registerUndo("Dismiss") { $0.seen["dismiss:\(url)"] = old }
    }

    /// Bring Back on a dismissed review: orange again, in the Review group and Needs You (T-710).
    func bringBackReview(_ url: String) {
        let old = seen["dismiss:\(url)"]
        seen["dismiss:\(url)"] = nil
        registerUndo("Bring Back") { $0.seen["dismiss:\(url)"] = old }
    }

    /// A review that waits, or one of the user's PRs, dismissed: its menus offer Bring Back.
    func isDismissed(_ item: GitHubItem) -> Bool { (item.waitsForReview || item.mine) && dismissed(item) }

    /// Its menus offer Dismiss: a review in Needs You, or one of the user's open PRs (T-818).
    func canDismiss(_ item: GitHubItem) -> Bool {
        inNeedsYou(item) || item.mine && item.kind == .pullRequest && (item.state == .open || item.state == .draft) && !dismissed(item)
    }

    /// Dismissed since its review was last asked and its last commit; one of the user's, since its last commit and the
    /// last review or comment by someone else.
    func dismissed(_ item: GitHubItem) -> Bool {
        guard let at = seen["dismiss:\(item.url)"] else { return false }
        if item.mine {
            let others = item.activity.filter { !$0.bot && $0.author != item.author }.map(\.at).max()
            return at >= max(item.lastCommitAt ?? .distantPast, others ?? .distantPast)
        }
        return at >= max(item.reviewAskedAt, item.lastCommitAt ?? .distantPast)
    }

    /// After a PR the user reviews, the next one in the inbox's Review group (what waits for them, T-868), with the search,
    /// and around; nil when none other waits (T-456).
    func nextReview(after url: String) -> GitHubItem? {
        let order = searched(reviewRequests).filter { waitsForReview($0) || $0.url == url }
        guard let index = order.firstIndex(where: { $0.url == url }) else { return nil }
        return (order[(index + 1)...] + order[..<index]).first
    }

    /// Next Review in a review PR's window: the next one in its place.
    func goToNextReview(from url: String) {
        guard let next = nextReview(after: url) else { return }
        open(.github(next.url), replacing: true)
    }

    /// Waits for the user's review and wasn't dismissed: orange, in the Review group and Needs You.
    func waitsForReview(_ item: GitHubItem) -> Bool {
        item.waitsForReview && !dismissed(item)
    }

    /// A PR row's review status, "Dismissed" for one that waits but was dismissed.
    func reviewText(_ item: GitHubItem) -> String {
        isDismissed(item) ? "Dismissed" : PRRow.reviewText(item, waits: waitsForReview(item))
    }

    /// The review's line in a PR's tooltip: who approved a review that still waits for the user (T-946), who asked for
    /// changes on theirs (T-945), else the pill's words.
    func reviewHelp(_ item: GitHubItem) -> String {
        let text = reviewText(item), names = item.reviewers.joined(separator: ", ")
        guard !names.isEmpty else { return text }
        if waitsForReview(item), item.review == .approved { return "Approved by \(names); your review is still asked" }
        return text == "Changes requested" ? "Changes requested by \(names)" : text
    }

    func githubItem(_ url: String?) -> GitHubItem? {
        guard let url, let github else { return nil }
        if githubIndex == nil { githubIndex = Dictionary(github.items.enumerated().map { ($1.url, $0) }, uniquingKeysWith: { first, _ in first }) }
        return githubIndex?[url].map { github.items[$0] }
    }

    /// A failed PR's failing checks on its last commit, once read.
    func failingChecks(_ item: GitHubItem) -> [GitHubItem.Check]? {
        githubFailing[item.url].flatMap { $0.oid == item.headOid ? $0.checks : nil }
    }

    // MARK: Outputs

    /// What a session made or linked: its files, artifacts and pull requests.
    func outputs(ofSession id: String) -> [ModalRoute] {
        let made: [ModalRoute] = files.filter { $0.sessions.contains(id) }.sorted { $0.modified > $1.modified }.map { .file($0.id) }
            + artifacts.filter { $0.session == id }.sorted { $0.published > $1.published }.map { .artifact($0.id) }
        return made + pullRequests(ofSession: id).map { .github($0.url) }
    }

    /// A task's files, artifacts, PRs and issues.
    func outputs(ofTask id: Int) -> [ModalRoute] {
        outputsIndex[id] ?? []
    }

    /// Files and artifacts the task made (newest first), its PRs and issues, its linked tasks. A PR shows on the task it's
    /// linked to, by the session that works on it (`hq task link`): never on every task its session is on (T-393).
    private var outputsIndex: [Int: [ModalRoute]] {
        // Read what it depends on, so views that show it follow changes.
        _ = (tasks.count, files.count, artifacts.count, github?.fetchedAt)
        if let outputsCache { return outputsCache }
        var index: [Int: [ModalRoute]] = [:]
        for file in files.sorted(by: { $0.modified > $1.modified }) {
            for task in file.tasks { index[task, default: []].append(.file(file.id)) }
        }
        for artifact in artifacts.sorted(by: { $0.published > $1.published }) {
            for task in artifact.tasks { index[task, default: []].append(.artifact(artifact.id)) }
        }
        var related: [Int: [Int]] = [:]
        for task in tasks {
            for other in task.related where other != task.id { related[task.id, default: []].append(other) }
        }
        for task in tasks {
            var urls = Set<String>()
            let github = task.links.map(\.absoluteString).filter(GitHubLinks.isItem).filter { urls.insert($0).inserted }
            var ids = Set<Int>()
            let linked = (related[task.id] ?? []).filter { taskIndex[$0] != nil && ids.insert($0).inserted }
            // Any other web page linked by hand (T-299).
            let web = task.links.map(\.absoluteString).filter { !GitHubLinks.isItem($0) && urls.insert($0).inserted }
            let routes = github.map { ModalRoute.github($0) } + web.map { SlackLink.isLink($0) ? ModalRoute.slack($0) : ModalRoute.web($0) }
                + linked.map { ModalRoute.task($0) }
            if !routes.isEmpty { index[task.id, default: []].append(contentsOf: routes) }
        }
        outputsCache = index
        return index
    }

    /// Tasks with something under their row: files, artifacts, PRs, issues or linked tasks.
    var tasksWithOutputs: Set<Int> { Set(outputsIndex.keys) }

    // MARK: Pull requests

    /// Reviews, without those the user set a reminder on for later; the filter picks their groups (`prGroup`, T-941).
    var reviewRequests: [GitHubItem] {
        let reminded = inLater
        return inShownProjects(allReviewRequests) { $0.pullRequest($1) }.filter { !reminded.contains($0.url) }
    }

    /// The PRs something in Later is about, a reminder, a notification or the review itself: out of the Reviews list
    /// until it comes back (T-392, T-462).
    var inLater: Set<String> {
        var urls = Set((noticeStore.reviewsLater ?? [:]).filter { $0.value > now }.keys)
        for notice in notices where notice.readAt == nil && (notice.dueAt ?? .distantPast) > now {
            for case .github(let url) in notice.links.compactMap(ModalRoute.init(noticeKey:)) { urls.insert(url) }
        }
        return urls
    }

    /// Every open PR that asks for the user's review, waiting or reviewed, and the others' open PRs they reviewed:
    /// the latest asked first. Drafts only with Show Drafts, here and in Needs You (T-457).
    var allReviewRequests: [GitHubItem] {
        let drafts = reviewDrafts
        return (github?.items ?? []).filter { ($0.reviewRequested || $0.reviewedByMe) && $0.kind == .pullRequest && ($0.state == .open || $0.state == .draft && drafts) }
            .sorted { ($0.reviewAskedAt, $0.number) > ($1.reviewAskedAt, $1.number) }
    }

    /// The user's open PRs, the latest updated first.
    var allOwnPullRequests: [GitHubItem] {
        (github?.items ?? []).filter { $0.mine && $0.kind == .pullRequest && ($0.state == .open || $0.state == .draft) && !$0.reviewRequested }
            .sorted { ($0.updatedAt, $0.number) > ($1.updatedAt, $1.number) }
    }

    /// Yours, as the filter shows them: dismissed ones only under All (T-818).
    var ownPullRequests: [GitHubItem] { ownPullRequests(under: prFilter) }

    func ownPullRequests(under filter: PRFilter) -> [GitHubItem] {
        inShownProjects(filter == .all ? allOwnPullRequests : allOwnPullRequests.filter { !dismissed($0) }) { $0.pullRequest($1) }
    }

    /// PRs a session opened, or whose branch and repository are the session's.
    func pullRequests(ofSession id: String) -> [GitHubItem] {
        guard let session = session(id) else { return [] }
        return (github?.items ?? []).filter { item in
            session.links.contains(item.url) || GitHubLinks.matches(item, branch: session.branch, origin: session.origin)
        }
    }

    /// Tasks that link a PR or an issue.
    func tasks(linking url: String) -> [TaskItem] {
        _ = tasks.count
        if linkingCache?.version != tasksVersion {
            var byURL: [String: [Int]] = [:]
            for task in tasks { for link in Set(task.links.map(\.absoluteString)) { byURL[link, default: []].append(task.id) } }
            linkingCache = (tasksVersion, byURL)
        }
        return (linkingCache?.byURL[url] ?? []).compactMap { task($0) }
    }

    /// The sessions on a PR: linked to it, on its branch, or on its task; ended ones too when asked, dimmed after the others.
    func sessions(onPullRequest item: GitHubItem, includeEnded: Bool = false) -> [SessionItem] {
        var seenIDs = Set<String>()
        let direct = directSessions(onPullRequest: item)
        let viaTask = tasks(linking: item.url).flatMap { sessions(on: $0.id, includeEnded: true) }
        return Self.openFirst((direct + viaTask).filter { seenIDs.insert($0.id).inserted }, includeEnded: includeEnded)
    }

    /// The sessions that link a PR or work on its branch, in the sessions' order: from an index built once per change of
    /// where the sessions are (T-891).
    private func directSessions(onPullRequest item: GitHubItem) -> [SessionItem] {
        _ = sessions.count
        if prSessionsCache?.version != sessionsStructure {
            var byLink: [String: [String]] = [:], byBranch: [String: [String]] = [:]
            for session in sessions {
                for link in Set(session.links) { byLink[link, default: []].append(session.id) }
                if !session.branch.isEmpty, let origin = session.origin, !origin.isEmpty {
                    byBranch[Self.branchKey(origin, session.branch), default: []].append(session.id)
                }
            }
            prSessionsCache = (sessionsStructure, byLink, byBranch)
        }
        var ids = prSessionsCache?.byLink[item.url] ?? []
        if item.kind == .pullRequest, let head = item.headBranch { ids += prSessionsCache?.byBranch[Self.branchKey(item.repo, head)] ?? [] }
        guard ids.count > 1 else { return ids.compactMap { session($0) } }
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        _ = session(unique[0])
        let place = sessionIndexCache?.index ?? [:]
        return unique.sorted { (place[$0] ?? 0) < (place[$1] ?? 0) }.compactMap { session($0) }
    }

    private static func branchKey(_ repo: String, _ branch: String) -> String { "\(repo.lowercased())#\(branch)" }

    // MARK: Saving

    func saveAttentionSoon() {
        guard attentionSave == nil else { return }
        attentionSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self else { return }
            self.attentionSave = nil
            self.storage?.save(seen: self.seen)
        }
    }

    /// At quit: what the last second changed.
    func saveAttentionNow() {
        attentionSave?.cancel()
        attentionSave = nil
        storage?.save(seen: seen)
    }
}
