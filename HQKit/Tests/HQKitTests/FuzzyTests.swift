import Testing
@testable import HQKit

@Test func fuzzyMatchesInOrder() throws {
    let match = try #require(Fuzzy.match("rph", in: "registry: push hardening"))
    #expect(match.offsets == [0, 10, 15])
    #expect(Fuzzy.match("xyz", in: "registry") == nil)
    // A word start further on must not hide a match: "a" at "a" would leave no "b".
    #expect(Fuzzy.match("ab", in: "xab a")?.offsets == [1, 2])
    let start = try #require(Fuzzy.match("reg", in: "registry"))
    let middle = try #require(Fuzzy.match("reg", in: "the cdn origin aggregate"))
    #expect(start.score > middle.score)
}

@Test func quickOpenFindsTheWordBeforeScatteredLetters() {
    let word = Fuzzy.match("retry", in: "registry: retry budget")
    #expect(word?.tier == .words)
    #expect(word?.offsets == Array(10..<15))
    let scattered = Fuzzy.match("retry", in: "registry rollout")
    #expect(scattered?.tier == .scattered)
    // A long title with the word far in still beats a short one with scattered letters.
    let far = Fuzzy.match("retry", in: "Investigate why blob uploads retry on 503 from the S3 multipart complete endpoint under load")
    #expect((far?.rank ?? 0) > (Fuzzy.match("retry", in: "re·gis·try")?.rank ?? 0))
    #expect((word?.rank ?? 0) > (scattered?.rank ?? 0))
    #expect(Fuzzy.match("rb", in: "retry budget")?.offsets == [0, 6])
}

@Test func quickOpenRanksWholeWordsThenPrefixesThenInsideAWord() {
    let whole = Fuzzy.match("retry", in: "Retry budget for blob uploads")
    let prefix = Fuzzy.match("ret", in: "Retry budget for blob uploads")
    #expect(whole?.tier == .words && prefix?.tier == .words)
    #expect((Fuzzy.match("retry", in: "retry budget")?.rank ?? 0) > (Fuzzy.match("retry", in: "retrying uploads")?.rank ?? 0))
    let inside = Fuzzy.match("try", in: "registry rollout")
    #expect(inside?.tier == .inside && inside?.offsets == [5, 6, 7])
    #expect((inside?.rank ?? 0) > (Fuzzy.match("rrt", in: "registry rollout")?.rank ?? 0))
    #expect((Fuzzy.match("try", in: "try again")?.rank ?? 0) > (inside?.rank ?? 0))
}

@Test func quickOpenMatchesEveryWordInAnyOrder() {
    let match = Fuzzy.match("budget retry", in: "registry: retry budget")
    #expect(match?.tier == .words)
    #expect(match?.offsets == Array(10..<15) + Array(16..<22))
    #expect(Fuzzy.match("T-13", in: "T-13 Retry budget for blob uploads")?.tier == .words)
    #expect(Fuzzy.match("13 blob", in: "T-13 Retry budget for blob uploads")?.tier == .words)
    #expect(Fuzzy.match("Évic", in: "chunk cache eviction")?.tier == .words)
    #expect(Fuzzy.match("zzz", in: "chunk cache eviction") == nil)
}

@Test func quickOpenShowsATopHitThenThreePerKind() {
    struct Item { var kind: String, name: String }
    let items = ["registry: retry budget", "Secrets identity rotation", "retry budget: load test", "registry: dedup layers",
                 "registry: ready for more customers", "registry: retry metrics"].map { Item(kind: "sessions", name: $0) }
        + ["Retry budget for blob uploads", "Registry mirrors", "Budget per upload in upload::retry"].map { Item(kind: "tasks", name: $0) }
        + ["Chunk cache notes"].map { Item(kind: "files", name: $0) }
    let found = items.compactMap { item in Fuzzy.match("retry", in: item.name).map { (item, $0.rank) } }
    let kinds = ["sessions", "tasks", "files"]
    let list = QuickRank.arrange(found, kinds: kinds, kind: \.0.kind, rank: \.1, perKind: 3, topHit: true)
    // The word at the start of the shortest title.
    #expect(list.top?.0.name == "retry budget: load test")
    #expect(list.groups.map(\.kind) == ["tasks", "sessions"])
    // The words first; scattered letters ("re·gis·try") only fill what's left.
    let sessions = list.groups.first { $0.kind == "sessions" }
    #expect(sessions?.items.map(\.0.name) == ["registry: retry budget", "registry: retry metrics", "registry: dedup layers"])
    #expect(sessions?.more == 1)
    #expect(list.groups.first { $0.kind == "tasks" }?.items.map(\.0.name)
        == ["Retry budget for blob uploads", "Budget per upload in upload::retry", "Registry mirrors"])
    let open = QuickRank.arrange(found, kinds: kinds, kind: \.0.kind, rank: \.1, perKind: 3, topHit: true, expanded: "sessions")
    #expect(open.groups.first { $0.kind == "sessions" }?.items.count == 4 && open.groups.first { $0.kind == "sessions" }?.more == 0)
    let rest = QuickRank.arrange(items, kinds: kinds, kind: \.kind, rank: { _ in 0 }, perKind: 3, topHit: false)
    #expect(rest.top == nil && rest.groups.map(\.kind) == kinds && rest.groups[0].items.map(\.name).first == "registry: retry budget")
    #expect(rest.groups[0].more == 3)
}
