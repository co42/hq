import Testing
@testable import HQKit

// MARK: Sections, exact texts and checkboxes

@Test func sectionReplacesItsTextAndKeepsTheRest() throws {
    let source = "Goal.\n\n## Status\nOld.\n\n## Decisions\n- One.\n"
    #expect(try PartialEdit.section("status", in: source, with: "New.") == "Goal.\n\n## Status\nNew.\n\n## Decisions\n- One.\n")
    #expect(try PartialEdit.section("Status", in: source, with: "## Status\nNew.") == "Goal.\n\n## Status\nNew.\n\n## Decisions\n- One.\n")
    #expect(try PartialEdit.section("Next", in: "Goal.", with: "Ship.") == "Goal.\n\n## Next\nShip.")
    #expect(throws: AgentError.self) { try PartialEdit.section("Status", in: source, with: "  \n") }
}

@Test func sectionHeadingsInCodeDontCount() throws {
    let source = "```\n## Status\n```\n\n## Status\nOld."
    #expect(try PartialEdit.section("Status", in: source, with: "New.") == "```\n## Status\n```\n\n## Status\nNew.")
}

@Test func removingTakesTheSectionAndItsHeading() throws {
    #expect(try PartialEdit.removing("Status", from: "Goal.\n\n## Status\nOld.\n\n## Decisions\n- One.\n", what: "T-1") == "Goal.\n\n## Decisions\n- One.\n")
    let missing = #expect(throws: AgentError.self) { try PartialEdit.removing("Nope", from: "## Status\nOld.", what: "T-1") }
    #expect(missing?.code == "not_found" && missing?.message.contains("Its sections: Status") == true)
}

@Test func replaceNeedsExactlyOneMatch() throws {
    #expect(try PartialEdit.replace("old", with: "new", in: "an old text", what: "T-1") == "an new text")
    #expect((#expect(throws: AgentError.self) { try PartialEdit.replace("gone", with: "x", in: "text", what: "T-1") })?.code == "not_found")
    #expect((#expect(throws: AgentError.self) { try PartialEdit.replace("a", with: "x", in: "a a", what: "T-1") })?.code == "usage")
}

@Test func tickFindsOneItemByItsStart() throws {
    let source = "- [ ] At most 3 attempts\n- [x] The canary stays green\n"
    let tick = try PartialEdit.tick("at most", in: source, checked: true, what: "T-1")
    #expect(tick.source == "- [x] At most 3 attempts\n- [x] The canary stays green\n" && tick.changed && tick.done == 2 && tick.total == 2)
    #expect(try !PartialEdit.tick("The canary", in: source, checked: true, what: "T-1").changed)
    #expect((#expect(throws: AgentError.self) { try PartialEdit.tick("Nothing", in: source, checked: true, what: "T-1") })?.code == "not_found")
}

// MARK: One rule for task edit and file write

@Test func requestAppliesEachKindOfChange() throws {
    let source = "Goal.\n\n## Status\nOld."
    #expect(try PartialEdit.Request(body: "All new.").apply(to: source, what: "T-1") == "All new.")
    #expect(try PartialEdit.Request(body: "New.", section: "Status").apply(to: source, what: "T-1") == "Goal.\n\n## Status\nNew.")
    #expect(try PartialEdit.Request(replace: "Old.", with: "Gone.").apply(to: source, what: "T-1") == "Goal.\n\n## Status\nGone.")
    #expect(try PartialEdit.Request(section: "Status", clear: true).apply(to: source, what: "T-1") == "Goal.")
    #expect(try PartialEdit.Request(clear: true).apply(to: source, what: "T-1") == "")
    #expect(try PartialEdit.Request(body: "More.", append: true).apply(to: source, what: "T-1") == "Goal.\n\n## Status\nOld.\n\nMore.\n")
    #expect(try PartialEdit.Request().apply(to: source, what: "T-1") == nil)
}

@Test func requestWholeIsTheBodyAloneOrAClear() {
    #expect(PartialEdit.Request(body: "x").isWhole && PartialEdit.Request(clear: true).isWhole)
    #expect(!PartialEdit.Request(body: "x", section: "S").isWhole && !PartialEdit.Request(replace: "a", with: "b").isWhole)
    #expect(!PartialEdit.Request(section: "S", clear: true).isWhole && !PartialEdit.Request(body: "x", append: true).isWhole)
}

@Test(arguments: [
    (PartialEdit.Request(body: "x", section: "S", replace: "a", with: "b"), "--section or --replace"),
    (PartialEdit.Request(body: "x", with: "b"), "--with goes with --replace"),
    (PartialEdit.Request(body: "x", section: "S", append: true), "--append adds --body at the end"),
    (PartialEdit.Request(body: "x", clear: true), "--clear empties"),
    (PartialEdit.Request(section: "S"), "--section S needs --body"),
    (PartialEdit.Request(body: "x", replace: "a", with: "b"), "--replace changes one text"),
    (PartialEdit.Request(replace: "a"), "--replace needs --with"),
    (PartialEdit.Request(append: true), "--append needs --body"),
    (PartialEdit.Request(body: " \n"), "--body is empty"),
])
func requestRefusesWhatDoesntGoTogether(request: PartialEdit.Request, refusal: String) {
    let error = #expect(throws: AgentError.self) { try request.apply(to: "a text", what: "T-1") }
    #expect(error?.code == "usage" && error?.message.hasPrefix(refusal) == true, "\(error?.message ?? "taken")")
}
