import HQKit
@testable import HQCore

extension SelfTest {
    /// Quick Open's lists (DESIGN.md §13, T-966): a top hit, then three of each kind, words before scattered letters, closed
    /// sessions in their own group with Resume.
    static func quickOpenChecks(_ model: AppModel) {
        let before = model.projectFilter
        defer { model.projectFilter = before }
        model.projectFilter = .all
        let list = QuickOpen.list(model, query: "retry")
        let results = list.results
        let tiers = results.map { Fuzzy.match("retry", in: searched($0, model))?.tier ?? .scattered }
        check("typed, row 1 is the top hit, a word that starts so", list.headings[0]?.kind == nil && tiers.first == .words,
              results.first?.title ?? "none")
        let groups = list.headings.filter { $0.value.kind != nil && $0.value.kind != .archive }.keys.sorted()
        let sizes = groups.map { start in results[start...].prefix { $0.kind == results[start].kind }.count }
        check("then each kind's three at most, the Archive's row last", sizes.allSatisfy { $0 <= QuickOpen.perKind }
              && results.last?.route == .archive, "\(sizes)")
        check("“retry” lists a kind's words before “re·gis·try”'s scattered letters",
              results.indices.dropFirst(2).allSatisfy { at in results[at - 1].kind != results[at].kind || at - 1 == 0 || tiers[at - 1] >= tiers[at] },
              zip(results, tiers).map { "\($0.title) \($1)" }.joined(separator: " | "))
        let sessions = results.filter { $0.kind == .sessions }
        check("Sessions shows three words, not five matches", sessions.count == 3
              && sessions.allSatisfy { Fuzzy.match("retry", in: $0.title)?.tier == .words }, sessions.map(\.title).joined(separator: " | "))

        // Closed sessions: found, in their own group, Resume on ⌘Return.
        let cdn = QuickOpen.results(model, query: "cdn")
        let closed = cdn.filter { $0.kind == .closed }
        check("a closed session is found, under Closed Sessions, with when it closed", closed.contains { $0.title == "CDN pull cron analysis" }
              && closed.allSatisfy { $0.detail?.hasPrefix("Closed ") == true }, cdn.map { "\($0.kind) \($0.title)" }.joined(separator: " | "))
        check("Resume is its ⌘Return", closed.first.map { QuickOpen.actionTitle($0, model: model) == "Resume" } ?? false)
        let rollout = QuickOpen.results(model, query: "v2 rollout").first { $0.title == "image-sync: v2 rollout" }
        check("a closed leader still on the page for its team stays in Sessions", rollout?.kind == .sessions, "\(String(describing: rollout?.kind))")

        // Show All: every match of a kind, until the query changes.
        let more = QuickOpen.list(model, query: "re").headings.values.first { $0.kind == .sessions }?.more ?? 0
        let all = QuickOpen.list(model, query: "re", expanded: .sessions)
        check("Show All adds the kind's other matches", more > 0
              && all.results.dropFirst().filter { $0.kind == .sessions }.count == QuickOpen.perKind + more, "\(more) more")
        let rest = QuickOpen.list(model, query: "")
        check("empty, no top hit and no closed session", rest.headings[0]?.kind != nil && !rest.results.contains { $0.kind == .closed })
    }

    /// The text Quick Open searched for a result: a task's key and title, a PR's reference and title, else its title.
    private static func searched(_ result: QuickOpenResult, _ model: AppModel) -> String {
        switch result.route {
        case .task(let id): model.task(id).map { "\($0.key) \($0.title)" } ?? result.title
        case .github(let url): model.githubItem(url).map { "\($0.reference) \($0.title)" } ?? result.title
        default: result.title
        }
    }
}
