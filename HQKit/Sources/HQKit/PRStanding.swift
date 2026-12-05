import Foundation

extension GitHubItem {
    /// The user's part in it: their PR, one they review, or neither (an issue, someone else's PR).
    public enum Role: Sendable { case mine, reviewer, other }

    /// A review asked of the user or given by them makes them its reviewer, on their own PR too (a team's request).
    public var role: Role {
        guard kind == .pullRequest else { return .other }
        if reviewRequested || reviewedByMe { return .reviewer }
        return mine ? .mine : .other
    }

    /// Its date (T-939): for one the user reviews, when their review was asked, else when they reviewed it; else its last update.
    public var dated: (what: String, at: Date) {
        if role == .mine { return ("Updated", updatedAt) }
        return reviewRequestedAt.map { ("Review asked", $0) } ?? myReviewAt.map { ("Reviewed", $0) } ?? ("Updated", updatedAt)
    }
}

/// The inbox's groups (DESIGN.md §6, T-868): what the user does next with each PR; Replies, a mention or a reply on
/// something outside the others, while it's new (T-893).
public enum PRGroupKind: String, CaseIterable, Sendable {
    case replies, review, fix, merge, waitingReview, waiting, drafts, dismissed

    public var title: String {
        switch self {
        case .replies: "Replies"
        case .review: "Review"
        case .fix: "Fix"
        case .merge: "Merge"
        case .waitingReview: "Waiting for review"
        case .waiting: "Waiting on others"
        case .drafts: "Drafts"
        case .dismissed: "Dismissed"
        }
    }
}

/// Where a PR stands for the user, from the PR and when they last dismissed it: what its row, chip, window, inbox group
/// and menus say of it, read in one place.
public struct PRStanding: Sendable {
    /// Its review as a seal, on its chip and at the start of its pill.
    public enum Seal: Sendable { case waitsForYou, waiting, approved, changesRequested }
    /// Its pill's color.
    public enum Tone: Sendable { case needsYou, failed, done, quiet }

    public let item: GitHubItem
    public let role: GitHubItem.Role
    /// Dismissed since it last changed for the user: their review asked again or a commit (T-693); on theirs, a commit or
    /// someone else's word (T-818).
    public let dismissed: Bool
    /// A reminder or a notification about it is still to come: in Dismissed until then, its words kept (T-1119).
    public let later: Bool
    /// Waits for the user's review, neither dismissed nor later: orange, in Review and Needs You.
    public let waits: Bool

    public init(_ item: GitHubItem, dismissedAt: Date?, later: Bool = false) {
        self.item = item
        self.later = later
        role = item.role
        dismissed = dismissedAt.map { at in
            guard item.role == .mine else { return at >= max(item.reviewAskedAt, item.lastCommitAt ?? .distantPast) }
            let others = item.activity.filter { !$0.bot && $0.author != item.author }.map(\.at).max()
            return at >= max(item.lastCommitAt ?? .distantPast, others ?? .distantPast)
        } ?? false
        waits = item.waitsForReview && !dismissed && !later
    }

    /// A review that waits, or one of the user's PRs, dismissed: it says so, and its menus offer Bring Back (T-710).
    public var showsDismissed: Bool { dismissed && (item.waitsForReview || role == .mine) }

    /// "Waiting for you", "Dismissed", "Approved by noor", "You asked for changes", "Review required", "Open"…: its pill,
    /// its window's line and `hq ls prs`.
    public var words: String {
        if showsDismissed { return "Dismissed" }
        func by(_ what: String) -> String { item.reviewers.isEmpty ? what : "\(what) by \(item.reviewers.joined(separator: ", "))" }
        switch role {
        case .other:
            // A Replies row: someone else's PR, or an issue (T-893).
            switch item.state {
            case .open: return "Open"
            case .draft: return "Draft"
            case .merged: return "Merged"
            case .closed: return "Closed"
            }
        case .reviewer:
            if item.waitsForReview && !dismissed { return "Waiting for you" }
            if item.myReview == .approved { return "Approved by you" }
            if item.review == .approved { return by("Approved") }
            return item.myReview == .changesRequested ? "You asked for changes" : "Reviewed"
        case .mine:
            if item.state == .draft { return "Draft" }
            switch item.review {
            case .approved: return by("Approved")
            case .changesRequested: return "Changes requested"
            case .required, .none: return "Review required"
            }
        }
    }

    /// Its words in a tooltip: who approved a review that still waits for the user (T-946), who asked for changes on
    /// theirs (T-945).
    public var help: String {
        let text = words, names = item.reviewers.joined(separator: ", ")
        guard !names.isEmpty else { return text }
        if waits, item.review == .approved { return "Approved by \(names); your review is still asked" }
        return text == "Changes requested" ? "Changes requested by \(names)" : text
    }

    /// Its inbox group (T-868): one dismissed or later, Dismissed, a draft too (T-1039, T-1119); a draft, Drafts; one the
    /// user reviews, Review while it waits for them, else Waiting on others; one of theirs, Fix for changes requested or
    /// failed checks, Merge once approved, its checks running too (T-959), else Waiting for review (T-936).
    public var group: PRGroupKind {
        if dismissed || later { return .dismissed }
        if item.state == .draft { return .drafts }
        if role != .mine { return waits ? .review : .waiting }
        if item.review == .changesRequested || item.checks == .failed { return .fix }
        return item.review == .approved ? .merge : .waitingReview
    }

    /// Orange while it waits for the user; on one they review, as its words say it; else its reviews'.
    public var seal: Seal {
        if waits { return .waitsForYou }
        if role == .reviewer {
            if item.myReview == .approved || item.review == .approved { return .approved }
            return item.myReview == .changesRequested ? .changesRequested : .waiting
        }
        switch item.review {
        case .changesRequested: return .changesRequested
        case .approved: return .approved
        case .required, .none: return .waiting
        }
    }

    /// Orange while it waits for the user; quiet in Dismissed, as the group is (T-1171); on theirs, red for changes
    /// requested, green once approved.
    public var tone: Tone {
        if waits { return .needsYou }
        if role == .other || group == .dismissed { return .quiet }
        guard role == .mine, item.state != .draft else {
            return item.myReview == .approved || item.review == .approved ? .done : .quiet
        }
        switch item.review {
        case .changesRequested: return .failed
        case .approved: return .done
        case .required, .none: return .quiet
        }
    }
}
