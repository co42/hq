import Foundation
import HQKit

extension AppModel {
    /// Reviews, without those the user set a reminder on for later; the filter picks their groups (`prGroup`, T-941).
    var reviewRequests: [GitHubItem] {
        let reminded = inLater
        return inShownProjects(allReviewRequests) { $0.pullRequest($1) }.filter { !reminded.contains($0.url) }
    }

    /// The PRs something in Later is about, a reminder, a notification or the review itself: out of the Reviews list
    /// until it comes back (T-392, T-462).
    var inLater: Set<String> {
        var urls = Set<String>()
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
}
