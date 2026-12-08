import Foundation
import HQKit

/// What the page shows under items, and the PRs' review state.
extension AppModel {
    /// Dismiss: a snooze with no end (2026-12-08, Co). In Dismissed until it changes for the user: their review asked
    /// again or a commit (T-693); on theirs, a commit or someone else's word (T-818). A snooze on it goes, one Undo.
    func dismissReview(_ url: String) {
        let old = seen[.dismissed(url)], snoozes = snoozeReminders(of: url)
        seen[.dismissed(url)] = .now
        notices.removeAll { snoozes.contains($0) }
        registerUndo("Dismiss") { model in
            model.seen[.dismissed(url)] = old
            model.notices += snoozes
            model.scheduleDue()
        }
        scheduleDue()
    }

    /// Bring Back on a dismissed or snoozed PR: back in its group, orange again where it waits for the user (T-710); its
    /// snooze's reminder deleted, one Undo.
    func bringBackReview(_ url: String) {
        let old = seen[.dismissed(url)], snoozes = snoozeReminders(of: url)
        seen[.dismissed(url)] = nil
        notices.removeAll { snoozes.contains($0) }
        registerUndo("Bring Back") { model in
            model.seen[.dismissed(url)] = old
            model.notices += snoozes
            model.scheduleDue()
        }
        scheduleDue()
    }

    /// The open reminders still to come about a PR: what snoozes it.
    func snoozeReminders(of url: String) -> [Notice] {
        let key = ModalRoute.github(url).selectionKey
        return notices.filter { $0.kind == .reminder && $0.readAt == nil && ($0.dueAt ?? .distantPast) > now && $0.links.contains(key) }
    }

    /// Snooze ▸ on a PR (2026-12-08, Co): one reminder linked to it, its line the words, no sheet; a snooze it had moves
    /// to the new time and a dismissal goes, so it comes back then. One Undo.
    func snooze(pullRequest url: String, _ preset: ReminderTime.Preset) {
        let due = ReminderTime.date(preset, now: now)
        let old = seen[.dismissed(url)]
        seen[.dismissed(url)] = nil
        let moved = snoozeReminders(of: url).min { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        let row = moved ?? Notice(kind: .reminder, text: githubItem(url).map(\.title) ?? url, links: [ModalRoute.github(url).selectionKey],
                                  at: .now, dueAt: due, project: shownProject)
        if let index = notices.firstIndex(where: { $0.id == row.id }) {
            notices[index].dueAt = due
            notices[index].at = .now
        } else {
            notices.append(row)
        }
        registerUndo("Snooze") { model in
            model.seen[.dismissed(url)] = old
            model.notices.removeAll { $0.id == row.id }
            if moved != nil { model.notices.append(row) }
            model.scheduleDue()
        }
        scheduleDue()
    }

    /// Where a PR stands for the user: its words, group, seal and whether it waits, as their dismiss or snooze leaves them.
    func standing(_ item: GitHubItem) -> PRStanding {
        PRStanding(item, dismissedAt: seen[.dismissed(item.url)], snoozed: snoozes[item.url], now: now)
    }

    /// Its menus offer Dismiss: any open PR the user wrote or reviews, in every group, not one already away (2026-12-08, Co).
    func canDismiss(_ item: GitHubItem) -> Bool { inInbox(item) && standing(item).away == nil }

    /// Its menus offer Bring Back: dismissed or snoozed.
    func canBringBack(_ item: GitHubItem) -> Bool { standing(item).away != nil }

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

    /// Its window's line, "noor · retry-budget", before its row's pill (T-1066, T-1150); the window's title names it, its
    /// checks' glyph follows (T-870).
    func prSummary(_ item: GitHubItem) -> String {
        [item.author, item.headBranch].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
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
