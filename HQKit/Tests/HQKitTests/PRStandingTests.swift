import Foundation
import Testing
@testable import HQKit

private let start = Date(timeIntervalSince1970: 1_000_000)

private func pr(mine: Bool = false, requested: Bool = false, state: GitHubItem.State = .open, review: GitHubItem.Review = .none,
                reviewers: [String] = [], checks: GitHubItem.Checks = .passed) -> GitHubItem {
    var item = GitHubItem(url: "https://github.com/acme/registry/pull/418", kind: .pullRequest, number: 418, repo: "acme/registry",
                          title: "Retry budget", author: mine ? "me" : "noor", state: state, updatedAt: start, review: review,
                          reviewers: reviewers, checks: checks, lastCommitAt: start, reviewRequested: requested, mine: mine)
    if requested { item.reviewRequestedAt = start.addingTimeInterval(60) }
    return item
}

@Test func roleIsTheUsersPartInIt() {
    var reviewed = pr()
    reviewed.myReviewAt = start
    var issue = pr(mine: true)
    issue.kind = .issue
    #expect(pr(mine: true).role == .mine)
    #expect(pr(requested: true).role == .reviewer && reviewed.role == .reviewer)
    #expect(pr().role == .other && issue.role == .other)
    // A team's request on the user's own PR: they review it.
    #expect(pr(mine: true, requested: true).role == .reviewer)
}

@Test func anOwnPRAskedOfTheUserReadsAsAReview() {
    var item = pr(mine: true, requested: true)
    #expect(item.dated.what == "Review asked")
    // Dismissed after its review was asked: someone else's comment doesn't bring it back, as on any review.
    item.activity = [.init(kind: .commented, author: "noor", at: start.addingTimeInterval(300))]
    let standing = PRStanding(item, dismissedAt: start.addingTimeInterval(120))
    #expect(standing.dismissed && !standing.waits && standing.group == .dismissed && standing.words == "Dismissed")
    // On a PR that is only theirs, it does.
    var own = pr(mine: true)
    own.activity = item.activity
    #expect(!PRStanding(own, dismissedAt: start.addingTimeInterval(120)).dismissed && own.dated.what == "Updated")
}

@Test func aReviewThatWaitsSaysSoEverywhere() {
    let item = pr(requested: true, review: .approved, reviewers: ["noor"])
    let standing = PRStanding(item, dismissedAt: nil)
    #expect(standing.waits && standing.words == "Waiting for you" && standing.help == "Approved by noor; your review is still asked")
    #expect(standing.group == .review && standing.seal == .waitsForYou && standing.tone == .needsYou)
    let dismissed = PRStanding(item, dismissedAt: start.addingTimeInterval(120))
    #expect(!dismissed.waits && dismissed.words == "Dismissed" && dismissed.group == .dismissed)
    // A new commit asks again.
    var pushed = item
    pushed.lastCommitAt = start.addingTimeInterval(180)
    #expect(PRStanding(pushed, dismissedAt: start.addingTimeInterval(120)).waits)
}

@Test func aSnoozedPRIsInSnoozedUntilItsTimeOrAChange() {
    let set = start.addingTimeInterval(120), until = start.addingTimeInterval(7200)
    let review = PRStanding(pr(requested: true), dismissedAt: nil, snoozed: (set, until), now: set)
    #expect(review.group == .snoozed && !review.waits && !review.dismissed && review.snoozedUntil == until)
    #expect(review.words.hasPrefix("Until ") && review.reviewWords == "Waiting for you" && review.help.hasPrefix("Snoozed until "))
    #expect(review.tone == .quiet && review.seal != .waitsForYou)
    let own = PRStanding(pr(mine: true, review: .changesRequested), dismissedAt: nil, snoozed: (set, until), now: set)
    #expect(own.group == .snoozed && own.reviewWords == "Changes requested" && own.tone == .quiet)
    // A commit after the snooze was set brings it back, as it does a dismissed one (2026-12-08, Co).
    var pushed = pr(requested: true)
    pushed.lastCommitAt = start.addingTimeInterval(180)
    #expect(PRStanding(pushed, dismissedAt: nil, snoozed: (set, until), now: set).group == .review)
    // Dismissed and snoozed: Dismissed, a snooze with no end.
    #expect(PRStanding(pr(requested: true), dismissedAt: set, snoozed: (set, until), now: set).group == .dismissed)
}

@Test func aReviewGivenCanBeDismissed() {
    var given = pr(review: .approved)
    given.myReviewAt = start
    given.myReview = .approved
    #expect(PRStanding(given, dismissedAt: nil).group == .waiting)
    let dismissed = PRStanding(given, dismissedAt: start.addingTimeInterval(120))
    #expect(dismissed.group == .dismissed && dismissed.words == "Dismissed")
    // Its review asked again brings it back.
    given.reviewRequested = true
    given.reviewRequestedAt = start.addingTimeInterval(180)
    #expect(PRStanding(given, dismissedAt: start.addingTimeInterval(120)).waits)
}

@Test func everyPillInDismissedIsQuiet() {
    var approved = pr(review: .approved, reviewers: ["noor"])
    approved.myReviewAt = start
    approved.myReview = .approved
    let at = start.addingTimeInterval(120), snooze = (since: at, until: start.addingTimeInterval(7200))
    #expect(PRStanding(approved, dismissedAt: nil).tone == .done)
    #expect(PRStanding(approved, dismissedAt: at).tone == .quiet && PRStanding(approved, dismissedAt: nil, snoozed: snooze).tone == .quiet)
    let own = pr(mine: true, review: .approved, reviewers: ["anna"])
    #expect(PRStanding(own, dismissedAt: at).tone == .quiet && PRStanding(own, dismissedAt: nil, snoozed: snooze).tone == .quiet)
}

@Test func theUsersOwnPRsGoWhereTheirNextStepIs() {
    let changes = PRStanding(pr(mine: true, review: .changesRequested, reviewers: ["theo"]), dismissedAt: nil)
    #expect(changes.group == .fix && changes.words == "Changes requested" && changes.help == "Changes requested by theo")
    #expect(changes.tone == .failed && changes.seal == .changesRequested)
    let approved = PRStanding(pr(mine: true, review: .approved, reviewers: ["anna"], checks: .running), dismissedAt: nil)
    #expect(approved.group == .merge && approved.words == "Approved by anna" && approved.tone == .done)
    let draft = PRStanding(pr(mine: true, state: .draft), dismissedAt: nil)
    #expect(draft.group == .drafts && draft.words == "Draft" && draft.tone == .quiet)
    #expect(PRStanding(pr(mine: true, checks: .failed), dismissedAt: nil).group == .fix)
    #expect(PRStanding(pr(mine: true), dismissedAt: nil).group == .waitingReview)
}

@Test func aReviewGivenSaysHowAndWaitsOnOthers() {
    var item = pr()
    item.myReviewAt = start.addingTimeInterval(60)
    item.myReview = .approved
    let standing = PRStanding(item, dismissedAt: nil)
    #expect(standing.words == "Approved by you" && standing.seal == .approved && standing.tone == .done && standing.group == .waiting)
    item.myReview = .changesRequested
    #expect(PRStanding(item, dismissedAt: nil).words == "You asked for changes")
}

@Test func someoneElsesPRSaysItsState() {
    for (state, words) in [(GitHubItem.State.open, "Open"), (.draft, "Draft"), (.merged, "Merged"), (.closed, "Closed")] {
        let standing = PRStanding(pr(state: state, review: .approved), dismissedAt: nil)
        #expect(standing.words == words && standing.tone == .quiet, "\(state)")
    }
}
