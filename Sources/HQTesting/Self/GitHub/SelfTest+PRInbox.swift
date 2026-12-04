import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: PR inbox

    /// The PR inbox: its groups under Active and All, pills, dates and order, and hq ls prs beside it.
    static func prInboxChecks(_ model: AppModel) {
        // Replies read, as the notices section leaves them: the checks below judge the other groups.
        for item in model.prReplies { model.markGitHubRead(item.url) }
        // The inbox (T-868): Active is what needs the user, Review, Fix and Merge, and Waiting for review; All adds Waiting on
        // others, which Active folds into the card's foot line (T-961).
        let github = model.github
        let filter = model.prFilter
        if model.github == nil { model.github = GitHubService.fixture() }
        model.prFilter = .active
        let active = model.reviewRequests
        let inbox = model.prInbox
        let activeListed = AppModel.prListed(inbox, under: .active), allListed = AppModel.prListed(inbox, under: .all)
        check("the section's count is what the card lists, each PR once", model.search.isEmpty && model.prListedCount == activeListed.count
              && Set(allListed.map(\.item.url)).count == allListed.count,
              "\(model.prListedCount) counted, \(activeListed.count) listed")
        model.prFilter = .all
        let all = model.reviewRequests
        check("under All the section counts Waiting on others too", model.prListedCount == allListed.count, "\(model.prListedCount) of \(allListed.count)")
        // T-941: a review approved by someone else that still asks for the user's stays in Review under Active; T-946: its pill
        // says "Waiting for you", its tooltip who approved it.
        let approvedWaiting = (inbox[.review] ?? []).joined().filter { $0.review == .approved && model.waitsForReview($0) }
        check("Active shows a review someone else approved that waits for the user, in Review, \"Waiting for you\", approved by noor in its tooltip",
              active.map(\.url) == all.map(\.url) && approvedWaiting.map(\.number) == [436]
              && model.reviewText(approvedWaiting[0]) == "Waiting for you"
              && model.reviewHelp(approvedWaiting[0]) == "Approved by noor; your review is still asked",
              "\(active.count) of \(all.count), approved and waiting in Review: \(approvedWaiting.map { "#\($0.number) \(model.reviewText($0)) (\(model.reviewHelp($0)))" })")
        // T-1066: a PR's window says what its row says.
        if let waiting = approvedWaiting.first {
            let key = SeenKey.dismissed(waiting.url), saved = model.seen[key]
            let waitingLine = model.prSummary(waiting)
            model.seen[key] = .now
            let dismissedLine = model.prSummary(waiting), dismissedRow = model.reviewText(waiting)
            model.seen[key] = saved
            check("a PR's window says what its row says: Waiting for you, then Dismissed once dismissed",
                  waitingLine.hasSuffix(" · Waiting for you") && dismissedRow == "Dismissed" && dismissedLine.hasSuffix(" · Dismissed"),
                  "\(waitingLine) / \(dismissedLine)")
        } else {
            check("a PR's window says what its row says: Waiting for you, then Dismissed once dismissed", false, "no PR waits")
        }
        // T-945: every pill's words fit whole beside its seal in the 176 pt column, at any window width; who asked for
        // changes is in the tooltip.
        let font = NSFont.systemFont(ofSize: KitType.secondary.nsFont.pointSize, weight: .semibold)
        let pills = (model.github?.items ?? []).map { model.reviewText($0) }
            + ["Waiting for you", "You asked for changes", "Approved by you", "Changes requested", "Review required", "Dismissed"]
        let room = Metric.rowStatus - 2 * Space.sm - Metric.iconMark - Space.xs
        let wide = pills.filter { ($0 as NSString).size(withAttributes: [.font: font]).width > room }
        let changes = (model.github?.items ?? []).first { $0.mine && $0.review == .changesRequested }
        check("every PR pill's words fit beside its seal; changes requested names who in its tooltip",
              wide.isEmpty && changes.map { model.reviewText($0) == "Changes requested" && model.reviewHelp($0) == "Changes requested by theo" } == true,
              "too wide for \(room) pt: \(wide); \(changes.map { "\(model.reviewText($0)) / \(model.reviewHelp($0))" } ?? "no PR with changes requested")")
        let listedGroups = { (listed: [(item: GitHubItem, group: PRGroupKind)]) in Set(listed.map(\.group)) }
        check("Active leaves out Waiting on others, All lists it; the other groups are the same under both",
              !listedGroups(activeListed).contains(.waiting) && listedGroups(allListed).contains(.waiting)
              && activeListed.map(\.item.url) == allListed.filter { !AppModel.prOnlyUnderAll.contains($0.group) }.map(\.item.url),
              PRGroupKind.allCases.map { kind in "\(kind): \(activeListed.filter { $0.group == kind }.count)/\(allListed.filter { $0.group == kind }.count)" }.joined(separator: ", "))
        // T-936: the user's PRs that wait for a reviewer are Waiting for review, under Active and All (T-961); Waiting on
        // others holds the reviews they gave; what they dismissed is Dismissed (T-1039).
        let forReview = (inbox[.waitingReview] ?? []).joined()
        let others = (inbox[.waiting] ?? []).joined()
        check("the user's PRs waiting for a review are Waiting for review under both filters; Waiting on others is the reviews given (T-1039)",
              !forReview.isEmpty && !others.isEmpty
              && forReview.allSatisfy { $0.mine && !$0.reviewRequested && $0.review != .approved && $0.state == .open }
              && others.allSatisfy { !model.dismissed($0) && (!$0.mine || $0.reviewRequested) },
              "for review \(forReview.map(\.number)), waiting on others \(others.map(\.number))")
        // T-959: one of the user's, approved, stays in Merge while its checks run.
        let onChecks = (model.github?.items ?? []).filter { $0.mine && !$0.reviewRequested && $0.state == .open && $0.review == .approved && $0.checks == .running }
        check("the user's approved PR stays in Merge while its checks run",
              !onChecks.isEmpty && onChecks.allSatisfy { item in (inbox[.merge] ?? []).joined().contains(item) },
              onChecks.map { "#\($0.number): \(model.prGroup($0))" }.joined(separator: ", "))
        let grouped = { (kind: PRGroupKind) in inbox[kind]?.map { $0[0] } ?? [] }
        check("the inbox groups by what to do: Review what waits, Fix changes requested or failed checks, Merge what's approved",
              !grouped(.review).isEmpty && grouped(.review).allSatisfy(model.waitsForReview)
              && grouped(.fix).allSatisfy { $0.mine && ($0.review == .changesRequested || $0.checks == .failed) }
              && grouped(.merge).allSatisfy { $0.mine && $0.review == .approved && $0.checks != .failed }
              && !grouped(.waiting).isEmpty, PRGroupKind.allCases.map { "\($0): \(grouped($0).map(\.number))" }.joined(separator: ", "))
        check("each group lists the latest first", PRGroupKind.allCases.allSatisfy { kind in
            let dates = grouped(kind).map { $0.mine && !$0.reviewRequested ? $0.updatedAt : $0.reviewAskedAt }
            return dates == dates.sorted(by: >)
        })
        check("reviews come the latest asked first", all.map(\.reviewAskedAt) == all.map(\.reviewAskedAt).sorted(by: >),
              all.map { "\($0.number)" }.joined(separator: " "))
        let mine = model.ownPullRequests
        check("the user's own come the latest updated first", mine.count > 1 && mine.map(\.updatedAt) == mine.map(\.updatedAt).sorted(by: >),
              mine.map { "\($0.number)" }.joined(separator: " "))
        let items: [ModalRoute] = [.task(12), .session("4f2a-77"), .file("2026-12-04 - Plan"), .artifact(URL(string: "https://claude.ai/artifact/a1")!),
                                   .github("https://github.com/a/b/pull/1"), .web("https://example.com/a:b"), .slack("https://acme.slack.com/archives/C1/p2")]
        let lost = items.filter { ModalRoute(key: $0.selectionKey) != $0 || ModalRoute(key: $0.chipKey(task: 3)) != $0 }
        check("every item's key names it again, a chip's under a task too; a sheet's names none", lost.isEmpty
              && ModalRoute(key: ModalRoute.start.selectionKey) == nil && ModalRoute(key: "task:twelve") == nil, "\(lost)")
        // hq ls prs: as on the page, by group, each with its status.
        let listed = (agent("ls", ["kind": "prs"])["prs"] as? [JSONObject]) ?? []
        let groups = listed.compactMap { ($0["group"] as? String).flatMap(PRGroupKind.init(rawValue:)) }
        let order = groups.compactMap { PRGroupKind.allCases.firstIndex(of: $0) }
        check("hq ls prs lists by group, Review first, as on the page", !groups.isEmpty && order == order.sorted() && groups.first == .review
              && (listed.first?["status"] as? String)?.lowercased().hasSuffix("waiting for you") == true, groups.map(\.rawValue).joined(separator: " "))
        let everyGroup = ((agent("ls", ["kind": "prs", "all": "true"])["prs"] as? [JSONObject]) ?? []).compactMap { $0["group"] as? String }
        check("hq ls prs lists Waiting for review and not Waiting on others, as Active does; --all, both",
              !groups.contains(.waiting) && !groups.contains(.dismissed) && groups.contains(.waitingReview)
              && everyGroup.contains(PRGroupKind.waiting.rawValue) && everyGroup.contains(PRGroupKind.waitingReview.rawValue),
              "\(groups.map(\.rawValue).joined(separator: " ")); --all: \(everyGroup.joined(separator: " "))")
        // T-939: a PR row's date column says what its date is.
        let dated = PRGroupKind.allCases.flatMap { (inbox[$0] ?? []).joined() }
        let wrong = dated.filter { item in
            let date = model.prDate(item)
            let expected: (String, Date) = item.mine ? ("Updated", item.updatedAt)
                : item.reviewRequestedAt.map { ("Review asked", $0) } ?? item.myReviewAt.map { ("Reviewed", $0) } ?? ("Updated", item.updatedAt)
            return date != expected
        }
        let help = RowDate.help("Review asked", .now.addingTimeInterval(-3600), now: .now)
        check("each PR row's date says what it is, Review asked, Reviewed or Updated, its full date in the tooltip",
              !dated.isEmpty && wrong.isEmpty && help.hasPrefix("Review asked ") && help.contains(" at "),
              "\(wrong.map { "#\($0.number) \(model.prDate($0).what)" }) · \(help)")
        // T-941: hq ls prs lists what the page lists, group by group, under each filter: the folded stacks' PRs too (T-961).
        for (pageFilter, args) in [(PRFilter.active, ["kind": "prs"]), (.all, ["kind": "prs", "all": "true"])] {
            model.prFilter = pageFilter
            let page = AppModel.prListed(model.prInbox, under: pageFilter).map { "\($0.group.rawValue) #\($0.item.number)" }
            let cli = ((agent("ls", args)["prs"] as? [JSONObject]) ?? []).compactMap { pr in
                (pr["group"] as? String).map { "\($0) #\(pr["number"] as? Int ?? 0)" }
            }
            check("hq ls prs lists what the page lists under \(pageFilter.title), stacked PRs folded on the page too", !page.isEmpty && cli == page
                  && (81...84).allSatisfy { number in cli.contains { $0.hasSuffix(" #\(number)") } },
                  "page: \(page.joined(separator: ", "))\ncli: \(cli.joined(separator: ", "))")
        }
        stackFoldChecks(model)
        model.prFilter = filter
        model.github = github
        check("the PR section says when GitHub last answered", PullRequestsSection.updated(.now, now: .now) == "Updated just now"
              && PullRequestsSection.updated(.now.addingTimeInterval(-180), now: .now).hasPrefix("Updated 3 min"),
              PullRequestsSection.updated(.now.addingTimeInterval(-180), now: .now))
    }
}
