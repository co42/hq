import Testing
@testable import HQKit

private let add = CommandSpec(name: "task add", summary: "", params: [
    .init(name: "title", required: true, positional: true, help: ""),
    .init(name: "project", help: ""),
    .init(name: "backlog", kind: .boolean, help: ""),
    .init(name: "link", list: true, help: ""),
    .init(name: "tag", list: true, help: ""),
], example: "hq task add \"Title\"")

private let show = CommandSpec(name: "task show", summary: "", params: [
    .init(name: "task", required: true, positional: true, list: true, help: ""),
], example: "hq task show T-12")

private let delete = CommandSpec(name: "task delete", summary: "", params: [.init(name: "task", required: true, positional: true, help: "")],
                                 example: "hq task delete T-12 --yes", destructive: true)

// MARK: Values

@Test(arguments: [
    (["Title", "--project=HQ"], ["title": "Title", "project": "HQ"]),
    (["Title", "--project", "HQ"], ["title": "Title", "project": "HQ"]),
    (["Title", "--backlog"], ["title": "Title", "backlog": "true"]),
    (["Title", "--backlog", "no"], ["title": "Title", "backlog": "no"]),
    (["Title", "--backlog", "--project", "HQ"], ["title": "Title", "backlog": "true", "project": "HQ"]),
    (["Title", "--link", "T-1", "--link", "T-2"], ["title": "Title", "link": "T-1,T-2"]),
    (["Title", "--project", "HQ", "--project", "HQ"], ["title": "Title", "project": "HQ"]),
    (["--not-mine: a title"], ["title": "--not-mine: a title"]),
    (["--", "-q"], ["title": "-q"]),
    (["--project", "HQ", "--", "--backlog"], ["title": "--backlog", "project": "HQ"]),
    (["Title", "--project", "--json"], ["title": "Title", "project": "--json"]),
])
func parseReadsValues(words: [String], values: [String: String]) throws {
    #expect(try add.parse(words).values == values)
}

@Test func aListPositionalTakesEveryWordLeft() throws {
    #expect(try show.parse(["T-12", "T-13"]).values == ["task": "T-12,T-13"])
}

@Test func aRetiredFlagIsAcceptedAndDropped() throws {
    #expect(try add.parse(["Title", "--not-mine", "--project", "HQ"]).values == ["title": "Title", "project": "HQ"])
    #expect(try show.parse(["T-12", "--not-mine"]).values == ["task": "T-12"])
}

@Test func yesGoesOnlyWithADestructiveCommand() throws {
    #expect(try delete.parse(["T-12", "--yes"]).values == ["task": "T-12", "yes": "true"])
    #expect(throws: AgentError.self) { try add.parse(["Title", "--yes"]) }
}

// MARK: Global flags

@Test func globalsAreReadWhereAnOptionStands() throws {
    let parsed = try add.parse(["Title", "-q", "--json"])
    #expect(parsed.values == ["title": "Title"] && parsed.globals == [.quiet, .json] && parsed.quiet && !parsed.help)
    #expect(try add.parse(["Title", "--quiet"]).quiet)
    #expect(try add.parse(["--", "--json"]).globals.isEmpty)
}

@Test func helpNeedsNothingRequired() throws {
    #expect(try show.parse(["--help"]).help && show.parse(["-h"]).values.isEmpty)
}

// MARK: Refusals

@Test(arguments: [
    (["Title", "--type", "bug"], "task add has no option --type"),
    (["Title", "--add-tag", "x"], "task add has no option --add-tag (did you mean --tag?)"),
    (["Title", "--project", "A", "--project", "B"], "--project is given twice"),
    (["Title", "Other"], "unexpected \"Other\""),
    (["Title", "--project"], "--project needs a value"),
    ([], "missing <title>. Example: hq task add"),
    (["  "], "<title> is empty: check the variable you passed"),
])
func parseRefuses(words: [String], refusal: String) {
    let error = #expect(throws: AgentError.self) { try add.parse(words) }
    #expect(error?.code == "usage" && error?.message.hasPrefix(refusal) == true, "\(error?.message ?? "taken")")
}

// MARK: What a request may carry

@Test func takesItsParamsYesWhenDestructiveAndWhatTheCLIAdds() {
    #expect(add.takes("project") && add.takes(CommandSpec.sessionArg) && add.takes(CommandSpec.cwdArg))
    #expect(!add.takes("yes") && delete.takes("yes") && !add.takes("fresh"))
}

@Test func nearNamesShareAWord() {
    #expect(CommandSpec.near("tag", ["add-tag", "remove-tag", "title"]) == ["add-tag", "remove-tag"])
    #expect(CommandSpec.near("add-tag", ["tag", "project"]) == ["tag"])
    #expect(CommandSpec.near("type", ["tag", "project"]).isEmpty)
}
