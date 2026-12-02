import Foundation
import Testing
@testable import HQKit

// MARK: Titles

@Test("#word in a title becomes a tag", arguments: [
    ("Fix the push #perf", "Fix the push", ["perf"]),
    ("#ux Show progress #chunks #ux", "Show progress", ["ux", "chunks"]),
    ("Merge PR #418 today", "Merge PR #418 today", []),
    ("C# notes", "C# notes", []),
    ("Plain", "Plain", []),
] as [(String, String, [String])])
func titleTags(_ text: String, _ title: String, _ tags: [String]) {
    let split = TitleTags.split(text)
    #expect(split.title == title && split.tags == tags)
}

// MARK: Markdown checkboxes

@Test func checkboxesToggleInTheSource() throws {
    let source = "Intro\r\n\n- [ ] one\n  - [x] nested\n\n```\n- [ ] in code\n```\n> - [ ] quoted\n1. [X] numbered\n- [ ]\n- [] not a box\n"
    #expect(Markdown.taskLines(source) == [2, 3, 8, 9])
    let ticked = try #require(Markdown.toggleTask(source, at: 0))
    #expect(ticked == source.replacingOccurrences(of: "- [ ] one", with: "- [x] one"))
    let cleared = try #require(Markdown.toggleTask(source, at: 3))
    #expect(cleared == source.replacingOccurrences(of: "1. [X] numbered", with: "1. [ ] numbered"))
    #expect(Markdown.toggleTask(source, at: 4) == nil)
    #expect(Markdown.toggleTask(try #require(Markdown.toggleTask(source, at: 2)), at: 2) == source)
}

@Test func checkboxesMatchTheViewer() {
    let source = "- [ ] a\n  - [x] b\n- c\n\n> - [ ] d\n\n1. [x] e\n"
    var checks: [Bool] = []
    func walk(_ blocks: [MarkdownBlock]) {
        for block in blocks {
            switch block {
            case .list(_, _, let items):
                for item in items {
                    if let checked = item.checked { checks.append(checked) }
                    walk(item.blocks)
                }
            case .quote(let inner): walk(inner)
            default: break
            }
        }
    }
    walk(Markdown.blocks(source))
    #expect(checks == [false, true, false, true])
    #expect(Markdown.taskLines(source).count == checks.count)
}

// MARK: Faces

@Test func facesAreStable() {
    let id = "ef032aac-66d1-4b82-b6e1-03b8ee32dc93"
    #expect(FaceSpec(id: id) == FaceSpec(id: id))
    #expect(FaceSpec(id: id, salt: 1) != FaceSpec(id: id))
    #expect(FaceSpec(id: id) != FaceSpec(id: "250a8563-5c74-4592-a463-b41398dc5b55"))
}

@Test func facesSpreadTheirParts() {
    let faces = (0..<10_000).map { FaceSpec(id: "session-\($0)") }
    /// No part shows up more than twice as often as its weight's share.
    func check<T: Hashable>(_ name: String, _ values: [T], weights: [T: Double]) {
        let counts = Dictionary(grouping: values, by: { $0 }).mapValues(\.count)
        let total = weights.values.reduce(0, +)
        for (value, weight) in weights {
            let share = weight / total
            let observed = Double(counts[value] ?? 0) / Double(values.count)
            #expect(observed <= share * 2, "\(name) \(value): \(observed) over twice \(share)")
        }
    }
    let even = { (count: Int) -> [Int: Double] in Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, 1) }) }
    check("background", faces.map(\.background), weights: even(FacePalette.backgrounds.count))
    check("skin", faces.map(\.skin), weights: even(FacePalette.skins.count))
    let hair: [FaceSpec.Hair: Double] = [.bald: 1, .short: 3, .swoop: 3, .curly: 3, .bun: 2, .long: 3, .bob: 3, .afro: 2, .mohawk: 1, .spikes: 1]
    check("hair", faces.map(\.hair), weights: hair)
    let headwear: [FaceSpec.Headwear: Double] = [.none: 12, .beanie: 2, .cap: 2, .topHat: 1, .beret: 1, .party: 1, .headband: 1, .crown: 1, .bucket: 1, .hood: 1]
    check("headwear", faces.map(\.headwear), weights: headwear)
    let eyewear: [FaceSpec.Eyewear: Double] = [.none: 10, .round: 2, .square: 2, .shades: 1, .visor: 1, .monocle: 1]
    check("eyewear", faces.map(\.eyewear), weights: eyewear)
    // Every part shows up.
    #expect(Set(faces.map(\.hair)).count == FaceSpec.Hair.allCases.count)
    #expect(Set(faces.map(\.headwear)).count == FaceSpec.Headwear.allCases.count)
    #expect(Set(faces.map(\.mouth)).count == FaceSpec.Mouth.allCases.count)
}

@Test func facesMeetTheirRules() {
    for index in 0..<10_000 {
        let face = FaceSpec(id: "session-\(index)")
        let skin = FacePalette.skins[face.skin]
        #expect(skin.contrast(FacePalette.backgrounds[face.background]) >= FaceSpec.skinContrast)
        #expect(skin.contrast(FacePalette.ink(on: face.skin)) >= FaceSpec.featureContrast)
        #expect(FaceSpec.fits(face.hair, under: face.headwear))
        if face.headwear != .none && face.headwear != .headband { #expect(!face.extras.contains(.headphones)) }
    }
}

// MARK: GitHub

private func fixture() throws -> GitHubSnapshot {
    try GitHubQuery.parse([GitHubFixture.poll], linked: GitHubFixture.linked, now: GitHubFixture.reference)
}

@Test func githubReviewRequests() throws {
    let snapshot = try fixture()
    #expect(snapshot.viewer == "alex")
    let cdn = try #require(snapshot.items.first { $0.number == 512 })
    #expect(cdn.reviewRequested && !cdn.mine && cdn.review == .required && cdn.checks == .passed && cdn.reference == "static-cdn #512")
    #expect(cdn.waitsForReview)
    let tokio = try #require(snapshot.items.first { $0.number == 430 })
    #expect(tokio.checks == .running && tokio.checkRuns == [.init(name: "ci / test", checks: .running)])
    // The user commented after the last commit: quiet until the next commit.
    let shard = try #require(snapshot.items.first { $0.number == 233 })
    #expect(shard.myReviewAt != nil && !shard.waitsForReview)
    var pushed = shard
    pushed.lastCommitAt = shard.myReviewAt?.addingTimeInterval(60)
    #expect(pushed.waitsForReview)
}

@Test func githubReviewAskedAndApproved() throws {
    let items = try fixture().items
    func at(_ time: String) -> Date? { ISO8601DateFormatter().date(from: "2026-11-04T\(time):00Z") }
    // The user's own request, not another user's made later.
    let cdn = try #require(items.first { $0.number == 512 })
    #expect(cdn.reviewRequestedAt == at("13:58") && cdn.myReview == .none && !cdn.approved)
    // A team's request when none is the user's.
    let tokio = try #require(items.first { $0.number == 430 })
    #expect(tokio.reviewRequestedAt == at("15:32"))
    // Approved by the user: approved, though GitHub still requires a review.
    let cache = try #require(items.first { $0.number == 433 })
    #expect(cache.reviewedByMe && cache.review == .required && cache.myReview == .approved && cache.approved)
    #expect(cache.reviewAskedAt == at("09:00"))
    let shard = try #require(items.first { $0.number == 233 })
    #expect(shard.myReview == .none && !shard.approved)
}

@Test func githubOwnPullRequests() throws {
    let items = try fixture().items
    let approved = try #require(items.first { $0.number == 418 })
    #expect(approved.mine && approved.review == .approved && approved.reviewers == ["noor"] && approved.headBranch == "retry-budget")
    #expect(approved.checkRuns.map(\.name) == ["ci / test", "ci / clippy", "canary / registry-staging"])
    let changes = try #require(items.first { $0.number == 80 })
    #expect(changes.review == .changesRequested && changes.reviewers == ["theo"])
    let draft = try #require(items.first { $0.number == 44 })
    #expect(draft.state == .draft && draft.checks == .running)
    let failing = try #require(items.first { $0.number == 520 })
    #expect(failing.checks == .failed && failing.review == .required)
    let merged = try #require(items.first { $0.number == 405 })
    #expect(merged.state == .merged)
    let issue = try #require(items.first { $0.number == 77 })
    #expect(issue.kind == .issue && issue.state == .open && issue.author == "theo" && issue.body?.contains("99%") == true)
}

/// A PR whose rollup GitHub answers with `runs` and `statuses` counted by state, its first 30 contexts as nodes, and
/// the review status asked by name when it has one.
private func checkedPR(_ rollup: String, runs: [String: Int], statuses: [String: Int] = [:], review: String? = nil,
                       named name: String = "workloads-review") throws -> GitHubItem {
    func counts(_ states: [String: Int]) -> [[String: Any]] { states.map { ["state": $0.key, "count": $0.value] } }
    var nodes: [[String: Any]] = runs.flatMap { state, count in
        let done = ["SUCCESS", "SKIPPED", "FAILURE"].contains(state)
        return (0..<count).map { ["__typename": "CheckRun", "name": "ci / \(state.lowercased()) \($0)", "status": done ? "COMPLETED" : state,
                                  "conclusion": done ? state : NSNull()] as [String: Any] }
    }
    if let review { nodes.append(["__typename": "StatusContext", "context": name, "state": review]) }
    var commit: [String: Any] = ["statusCheckRollup": ["state": rollup, "contexts": [
        "checkRunCountsByState": counts(runs), "statusContextCountsByState": counts(statuses), "nodes": Array(nodes.prefix(30))]]]
    if let review { commit["status"] = ["review\(GitHubQuery.reviewChecks.firstIndex(of: name) ?? GitHubQuery.reviewChecks.count)": ["state": review]] }
    let node: [String: Any] = ["__typename": "PullRequest", "url": "https://github.com/a/workloads/pull/1", "number": 1, "title": "T",
                               "author": ["login": "alex"], "repository": ["nameWithOwner": "a/workloads"],
                               "commits": ["nodes": [["commit": commit]]]]
    return try #require(GitHubQuery.item(node, viewer: "alex"))
}

@Test func githubReviewCheckLeftOut() throws {
    // Pending only for its review: passed, and the review isn't one of its checks (T-822).
    let waits = try checkedPR("PENDING", runs: ["SUCCESS": 1], statuses: ["PENDING": 1], review: "PENDING")
    #expect(waits.checks == .passed && waits.checkRuns.map(\.name) == ["ci / success 0"])
    #expect(waits.checkCount == .init(passed: 1))
    #expect(try checkedPR("PENDING", runs: ["SUCCESS": 1, "QUEUED": 1], statuses: ["PENDING": 1], review: "PENDING").checks == .running)
    #expect(try checkedPR("FAILURE", runs: [:], statuses: ["FAILURE": 1], review: "FAILURE").checks == GitHubItem.Checks.none)
    #expect(try checkedPR("PENDING", runs: [:], statuses: ["PENDING": 1], review: "PENDING").checks == GitHubItem.Checks.none)
    // No review check: GitHub's rollup stands.
    #expect(try checkedPR("PENDING", runs: ["SUCCESS": 1], statuses: ["PENDING": 1]).checks == .running)
}

@Test func githubMoonLandingReviewLeftOut() throws {
    // Failing until someone reviews, it stands for the review as workloads-review does (T-944).
    let waits = try checkedPR("FAILURE", runs: ["SUCCESS": 3], statuses: ["FAILURE": 1], review: "FAILURE", named: "require-moon-landing-review")
    #expect(waits.checks == .passed && waits.checkCount == .init(passed: 3))
    #expect(!waits.checkRuns.contains { $0.name == "require-moon-landing-review" })
    #expect(try checkedPR("FAILURE", runs: ["SUCCESS": 2, "FAILURE": 1], statuses: ["FAILURE": 1], review: "FAILURE",
                          named: "require-moon-landing-review").checks == .failed)
}

@Test func githubReviewCheckPastThirtyChecks() throws {
    // 92 checks: the review status is past the first 30 contexts, and every check is counted (T-871).
    let many = try checkedPR("PENDING", runs: ["SUCCESS": 89, "SKIPPED": 3], statuses: ["PENDING": 1], review: "PENDING")
    #expect(many.checks == .passed && many.checkCount == .init(passed: 92))
    #expect(!many.checkRuns.contains { $0.name == "workloads-review" })
    let failing = try checkedPR("FAILURE", runs: ["SUCCESS": 40, "FAILURE": 2], statuses: ["PENDING": 1], review: "PENDING")
    #expect(failing.checks == .failed && failing.checkCount == .init(passed: 40, failed: 2))
}

@Test func githubAsksReviewChecksByName() {
    let query = GitHubQuery.queries(linked: []).joined()
    #expect(query.contains(#"review0: context(name: "workloads-review") { state }"#)
            && query.contains(#"review1: context(name: "require-moon-landing-review") { state }"#) && query.contains("checkRunCountsByState"))
}

@Test func githubErrorsAndQuery() {
    #expect(throws: GitHubQuery.ParseError.github("Bad credentials")) {
        try GitHubQuery.parse([Data(#"{"errors":[{"message":"Bad credentials"}]}"#.utf8)], linked: [])
    }
    // A timed out query answers `"data": null`: GitHub's message, not "not JSON".
    #expect(throws: GitHubQuery.ParseError.github("Timeout")) {
        try GitHubQuery.parse([Data(#"{"data":null,"errors":[{"message":"Timeout"}]}"#.utf8)], linked: [])
    }
    let queries = GitHubQuery.queries(linked: ["https://github.com/a/b/pull/1"])
    #expect(queries.contains { $0.contains(#"r0: resource(url: "https://github.com/a/b/pull/1")"#) })
    #expect(queries.contains { $0.contains("user-review-requested:@me") })
    // GitHub refuses a fragment the query doesn't use.
    for query in queries {
        #expect(query.contains("...issue") == query.contains("fragment issue"))
        #expect(query.contains("...pr") == query.contains("fragment pr"))
    }
}

@Test func githubPollSplitsItsRequests() {
    let urls = (1...70).map { "https://github.com/a/b/pull/\($0)" }
    let queries = GitHubQuery.queries(linked: urls)
    #expect(queries.count == 3 + 3)
    for query in queries {
        let searches = query.components(separatedBy: "search(").count - 1
        let resources = query.components(separatedBy: "resource(").count - 1
        #expect(searches + resources > 0 && (searches == 0 || resources == 0))
        #expect(searches <= 1 && resources <= GitHubQuery.linkedPerRequest)
    }
    // Every linked URL once, up to the limit, under the alias `parse` reads.
    let all = queries.joined()
    for (index, url) in urls.enumerated() {
        #expect(all.contains("r\(index): resource(url: \"\(url)\")") == (index < GitHubQuery.linkedLimit))
    }
    #expect(GitHubQuery.queries(linked: []).count == 3)
}

@Test func githubSplitAnswersReadAsOne() throws {
    let root = try #require(try JSONSerialization.jsonObject(with: GitHubFixture.poll) as? [String: Any])
    let data = try #require(root["data"] as? [String: Any])
    let pieces = [["viewer", "rateLimit", "review"], ["reviewed"], ["mine"], ["r1"], ["r0"]]
    #expect(Set(pieces.joined()) == Set(data.keys))
    let answers = try pieces.map { keys in
        try JSONSerialization.data(withJSONObject: ["data": data.filter { keys.contains($0.key) }])
    }
    let split = try GitHubQuery.parse(answers, linked: GitHubFixture.linked, now: GitHubFixture.reference)
    let whole = try fixture()
    #expect(split.viewer == whole.viewer && split.items == whole.items && !split.items.isEmpty)
}

@Test func githubItemsUpdatedTogetherKeepOneOrder() throws {
    let nodes = (1...6).map { n in
        #"{"__typename":"PullRequest","url":"https://github.com/o/r/pull/\#(n)","number":\#(n),"title":"PR \#(n)","updatedAt":"2027-01-15T08:00:00Z"}"#
    }
    let json = #"{"data":{"viewer":{"login":"alex"},"mine":{"nodes":["# + nodes.joined(separator: ",") + "]}}}"
    let snapshot = try GitHubQuery.parse([Data(json.utf8)], linked: [])
    #expect(snapshot.items.map(\.number) == [6, 5, 4, 3, 2, 1])
}

@Test func githubLinkRules() throws {
    let output = "Creating pull request for retry-budget into main\n\nhttps://github.com/acme/registry/pull/418\nsee https://github.com/acme/registry/pull/418 and https://github.com/acme/image-sync/issues/77."
    #expect(GitHubLinks.urls(in: output) == ["https://github.com/acme/registry/pull/418", "https://github.com/acme/image-sync/issues/77"])
    let approved = try #require(try fixture().items.first { $0.number == 418 })
    #expect(GitHubLinks.matches(approved, branch: "retry-budget", origin: "acme/registry"))
    #expect(GitHubLinks.matches(approved, branch: "retry-budget", origin: "Acme/registry"))
    #expect(!GitHubLinks.matches(approved, branch: "main", origin: "acme/registry"))
    #expect(!GitHubLinks.matches(approved, branch: "retry-budget", origin: "acme/image-sync"))
    #expect(GitInfo.remote(in: "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = git@github.com:acme/registry.git\n") == "acme/registry")
    #expect(GitInfo.remote(in: "[remote \"origin\"]\n\turl = https://github.com/acme/storage-core\n") == "acme/storage-core")
    let event = HookEvent(json: Data(#"{"hook_event_name":"PostToolUse","session_id":"s","tool_name":"Bash","tool_input":{"command":"gh pr create --fill"},"tool_response":{"stdout":"https:\/\/github.com\/acme\/registry\/pull\/418\n"}}"#.utf8))
    #expect(event?.pullRequests == ["https://github.com/acme/registry/pull/418"])
    let list = HookEvent(json: Data(#"{"hook_event_name":"PostToolUse","session_id":"s","tool_name":"Bash","tool_input":{"command":"gh pr list"},"tool_response":"https://github.com/a/b/pull/1"}"#.utf8))
    #expect(list?.pullRequests == [])
}
