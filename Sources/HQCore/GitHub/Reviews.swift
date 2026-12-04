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

    /// Where a PR stands for the user: its words, group, seal and whether it waits, as the dismiss they gave it leaves them.
    func standing(_ item: GitHubItem) -> PRStanding {
        PRStanding(item, dismissedAt: seen["dismiss:\(item.url)"])
    }

    /// A review that waits, or one of the user's PRs, dismissed: its menus offer Bring Back.
    func isDismissed(_ item: GitHubItem) -> Bool { standing(item).showsDismissed }

    /// Its menus offer Dismiss: a review in Needs You, or one of the user's open PRs (T-818).
    func canDismiss(_ item: GitHubItem) -> Bool {
        inNeedsYou(item) || item.role == .mine && (item.state == .open || item.state == .draft) && !dismissed(item)
    }

    /// Dismissed since it last changed for the user (`PRStanding.dismissed`).
    func dismissed(_ item: GitHubItem) -> Bool { standing(item).dismissed }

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
    func waitsForReview(_ item: GitHubItem) -> Bool { standing(item).waits }

    /// A PR row's review status, "Dismissed" for one that waits but was dismissed.
    func reviewText(_ item: GitHubItem) -> String { standing(item).words }

    /// Its window's line, "noor · retry-budget · Waiting for you": what its row says (T-1066); the window's title names it,
    /// its checks' glyph follows (T-870).
    func prSummary(_ item: GitHubItem) -> String {
        var parts = [item.author]
        if let branch = item.headBranch { parts.append(branch) }
        if item.kind == .pullRequest { parts.append(reviewText(item)) }
        return parts.joined(separator: " · ")
    }

    /// The review's line in a PR's tooltip (`PRStanding.help`).
    func reviewHelp(_ item: GitHubItem) -> String { standing(item).help }

    func githubItem(_ url: String?) -> GitHubItem? {
        guard let url, let github else { return nil }
        if githubIndex == nil { githubIndex = Dictionary(github.items.enumerated().map { ($1.url, $0) }, uniquingKeysWith: { first, _ in first }) }
        return githubIndex?[url].map { github.items[$0] }
    }

    /// A failed PR's failing checks on its last commit, once read.
    func failingChecks(_ item: GitHubItem) -> [GitHubItem.Check]? {
        githubFailing[item.url].flatMap { $0.oid == item.headOid ? $0.checks : nil }
    }
}
