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
        isDismissed(item) ? "Dismissed" : GitHubItem.reviewText(item, waits: waitsForReview(item))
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
}
