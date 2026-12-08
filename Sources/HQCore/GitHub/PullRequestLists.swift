import Foundation
import HQKit

extension AppModel {
    /// Reviews in the shown projects; the filter picks their groups (`prGroup`, T-941).
    var reviewRequests: [GitHubItem] {
        inShownProjects(allReviewRequests) { $0.pullRequest($1) }
    }

    /// The PRs a reminder still to come snoozes, from when it was set until it comes due, the soonest when there are
    /// several: read once per change of the reminders, of GitHub or tick of the clock.
    var snoozes: [String: (since: Date, until: Date)] {
        if let cached = snoozeCache, cached.now == now { return cached.snoozes }
        var snoozes: [String: (since: Date, until: Date)] = [:]
        for notice in noticeStore.notices {
            guard let due = notice.dueAt else { continue }
            for url in snoozed(by: notice) where due < snoozes[url]?.until ?? .distantFuture {
                snoozes[url] = (notice.at, due)
            }
        }
        snoozeCache = (now, snoozes)
        return snoozes
    }

    /// What a snooze is (2026-12-08, Co): an open reminder still to come, linking a PR HQ has from GitHub; these are its PRs.
    func snoozed(by notice: Notice) -> [String] {
        guard notice.kind == .reminder, notice.readAt == nil, let due = notice.dueAt, due > now else { return [] }
        return notice.links.compactMap { key in
            guard case .github(let url) = ModalRoute(key: key), githubItem(url)?.kind == .pullRequest else { return nil }
            return url
        }
    }

    /// Every open PR that asks for the user's review, waiting or reviewed, and the others' open PRs they reviewed:
    /// the latest asked first. Drafts only with Show Drafts, here and in Needs You (T-457).
    var allReviewRequests: [GitHubItem] {
        let drafts = settings.reviewDrafts
        return (github?.items ?? []).filter { $0.role == .reviewer && ($0.state == .open || $0.state == .draft && drafts) }
            .sorted { ($0.reviewAskedAt, $0.number) > ($1.reviewAskedAt, $1.number) }
    }

    /// The user's open PRs, the latest updated first.
    var allOwnPullRequests: [GitHubItem] {
        (github?.items ?? []).filter { $0.role == .mine && ($0.state == .open || $0.state == .draft) }
            .sorted { ($0.updatedAt, $0.number) > ($1.updatedAt, $1.number) }
    }

    /// Yours, as the filter shows them: dismissed and snoozed ones only under All (T-818, T-1119).
    var ownPullRequests: [GitHubItem] { ownPullRequests(under: settings.prFilter) }

    func ownPullRequests(under filter: PRFilter) -> [GitHubItem] {
        inShownProjects(filter == .all ? allOwnPullRequests : allOwnPullRequests.filter { standing($0).away == nil }) { $0.pullRequest($1) }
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
        let place = sessionPlaces
        return unique.sorted { (place[$0] ?? 0) < (place[$1] ?? 0) }.compactMap { session($0) }
    }

    private static func branchKey(_ repo: String, _ branch: String) -> String { "\(repo.lowercased())#\(branch)" }
}
