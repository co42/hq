import Foundation
import Testing
@testable import HQKit

private func request(_ tool: String, _ input: [String: Any], suggestions: [[String: Any]]? = nil, agent: String? = nil, mode: String? = nil) throws -> Data {
    var extra: [String: Any] = [:]
    if let mode { extra["permission_mode"] = mode }
    if let suggestions { extra["permission_suggestions"] = suggestions }
    if let agent { extra["agent_id"] = agent }
    return try HookFixture.json("PermissionRequest", tool: tool, input: input, extra: extra)
}

private func decision(_ data: Data?) throws -> [String: Any] {
    let bytes = try #require(data)
    let object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    let output = try #require(object["hookSpecificOutput"] as? [String: Any])
    #expect(output["hookEventName"] as? String == "PermissionRequest")
    return try #require(output["decision"] as? [String: Any])
}

private var colors: [String: Any] { ["question": "Which color?", "header": "Color", "multiSelect": false, "options": [
    ["label": "Red", "description": "Warm", "preview": "```css\n.swatch { background: red; }\n```"],
    ["label": "Blue", "description": "Cool", "preview": "```css\n.swatch { background: blue; }\n```"],
]] }
private var sizes: [String: Any] { ["question": "Which sizes?", "header": "Size", "multiSelect": true, "options": [
    ["label": "S", "description": "Small"], ["label": "M", "description": "Medium"], ["label": "L", "description": "Large"],
]] }

@Test func questionsParseWithOptionsAndPreviews() throws {
    let prompt = try #require(PendingPrompt(event: try request("AskUserQuestion", ["questions": [colors, sizes]], agent: "a1")))
    #expect(prompt.kind == .question && prompt.agentID == "a1" && prompt.questions.count == 2)
    #expect(prompt.questions[0].options[1].preview?.contains("blue") == true && prompt.questions[1].multiSelect)
    #expect(PendingPrompt(event: try request("AskUserQuestion", ["questions": [colors]]), kinds: [.plan]) == nil)
    #expect(PendingPrompt(event: Data(#"{"hook_event_name":"PreToolUse","session_id":"s1","tool_name":"Bash"}"#.utf8)) == nil)
}

/// A question event with no question to ask is no prompt: the terminal asks it.
@Test func questionsWithNothingToAskAreNoPrompt() throws {
    #expect(PendingPrompt(event: try request("AskUserQuestion", ["questions": []])) == nil)
    #expect(PendingPrompt(event: try request("AskUserQuestion", [:])) == nil)
    #expect(PendingPrompt(event: try request("AskUserQuestion", ["questions": [["header": "Store", "options": [["label": "Redis"]]]]])) == nil)
}

@Test func answersEchoTheQuestionsWithLabelsNotesAndPreview() throws {
    let prompt = try #require(PendingPrompt(event: try request("AskUserQuestion", ["questions": [colors, sizes]])))
    let out = try decision(prompt.output(.answers([
        "Which color?": .init(labels: ["Blue"], note: "  a darker blue "),
        "Which sizes?": .init(labels: ["S", "L"]),
    ])))
    #expect(out["behavior"] as? String == "allow")
    let input = try #require(out["updatedInput"] as? [String: Any])
    #expect((input["questions"] as? [[String: Any]])?.count == 2)
    #expect(input["answers"] as? [String: String] == ["Which color?": "Blue", "Which sizes?": "S, L"])
    let notes = try #require(input["annotations"] as? [String: [String: String]])
    #expect(notes["Which color?"]?["notes"] == "a darker blue" && notes["Which color?"]?["preview"]?.contains("blue") == true)
    #expect(notes["Which sizes?"] == nil)
}

@Test func ownTextIsTheAnswerAndJoinsPickedLabels() throws {
    let prompt = try #require(PendingPrompt(event: try request("AskUserQuestion", ["questions": [colors, sizes]])))
    let input = try #require(try decision(prompt.output(.answers([
        "Which color?": .init(other: "A mango orange"), "Which sizes?": .init(labels: ["M"], other: "XL"),
    ])))["updatedInput"] as? [String: Any])
    #expect(input["answers"] as? [String: String] == ["Which color?": "A mango orange", "Which sizes?": "M, XL"])
    #expect(input["annotations"] == nil)
    #expect(prompt.output(.answers([:])) == nil && prompt.output(.allow) == nil)
    #expect(try decision(prompt.output(.decline))["behavior"] as? String == "deny")
    #expect(try decision(prompt.output(.decline))["message"] as? String == "The user declined to answer.")
}

@Test func planApprovesWithItsModeOrGoesBackWithFeedback() throws {
    let plan = "# Plan\n\n```mermaid\nflowchart LR\n  A --> B\n```\n"
    let prompt = try #require(PendingPrompt(event: try request("ExitPlanMode", ["plan": plan, "planFilePath": "/tmp/p.md"])))
    #expect(prompt.kind == .plan && prompt.plan == plan)
    let approve = try decision(prompt.output(.approve(.auto)))
    #expect(approve["behavior"] as? String == "allow" && (approve["updatedInput"] as? [String: Any])?["plan"] as? String == plan)
    let mode = try #require((approve["updatedPermissions"] as? [[String: Any]])?.first)
    #expect(mode["type"] as? String == "setMode" && mode["mode"] as? String == "auto" && mode["destination"] as? String == "session")
    #expect(((try decision(prompt.output(.approve(.default))))["updatedPermissions"] as? [[String: Any]])?.first?["mode"] as? String == "default")
    let back = try decision(prompt.output(.feedback(" name it greeting.txt ")))
    #expect(back["behavior"] as? String == "deny" && back["message"] as? String == "name it greeting.txt")
    #expect(prompt.output(.feedback("  ")) == nil)
}

@Test func permissionAllowsAlwaysAllowsOrDeniesWithAReason() throws {
    let rules: [[String: Any]] = [["type": "addRules", "behavior": "allow", "destination": "localSettings",
                                   "rules": [["toolName": "Bash", "ruleContent": "mkdir -p out"], ["toolName": "Bash", "ruleContent": "date"]]]]
    let prompt = try #require(PendingPrompt(event: try request("Bash", ["command": "mkdir -p out && date > out/now.txt", "description": "Write the date"],
                                                           suggestions: rules)))
    #expect(prompt.kind == .permission && prompt.summary == "mkdir -p out && date > out/now.txt" && prompt.detail == "Write the date")
    #expect(prompt.allows == "mkdir -p out and date commands" && prompt.canAlwaysAllow)
    let allow = try decision(prompt.output(.allow))
    #expect(allow["behavior"] as? String == "allow" && allow["updatedPermissions"] == nil && allow["updatedInput"] == nil)
    let always = try decision(prompt.output(.alwaysAllow))
    #expect((always["updatedPermissions"] as? [[String: Any]])?.first?["destination"] as? String == "localSettings")
    #expect(try decision(prompt.output(.deny("keep out/")))["message"] as? String == "keep out/")
    #expect(try decision(prompt.output(.deny(nil)))["message"] as? String == "The user denied this.")
    let bare = try #require(PendingPrompt(event: try request("Bash", ["command": "ls"])))
    #expect(!bare.canAlwaysAllow && bare.output(.alwaysAllow) == nil)
}

/// A folder outside the project alone still offers Always Allow, as the terminal's "Yes, and allow access to" (T-990).
@Test func alwaysAllowSaysWhatItAllowsAsTheTerminalDoes() throws {
    let folders: [[String: Any]] = [["type": "addDirectories", "directories": ["/Users/me"], "destination": "session"]]
    let loop = try #require(PendingPrompt(event: try request("Bash", ["command": "for f in ~/a ~/b; do [ -e \"$f\" ]; done"], suggestions: folders)))
    #expect(loop.canAlwaysAllow && loop.allows == "access to /Users/me" && loop.suggested == ["addDirectories"])
    let sent = try decision(loop.output(.alwaysAllow))["updatedPermissions"] as? [[String: Any]]
    #expect(sent?.count == 1 && sent?.first?["type"] as? String == "addDirectories")

    let both: [[String: Any]] = folders + [
        ["type": "addRules", "behavior": "allow", "destination": "localSettings", "rules": [["toolName": "Bash", "ruleContent": "rm -f:*"]]],
        ["type": "addRules", "behavior": "allow", "destination": "localSettings", "rules": [["toolName": "Read", "ruleContent": "//tmp/logs/**"],
                                                                                            ["toolName": "WebFetch", "ruleContent": "domain:example.com"]]],
        ["type": "setMode", "mode": "acceptEdits", "destination": "session"],
    ]
    let mixed = try #require(PendingPrompt(event: try request("Bash", ["command": "rm -f ~/a"], suggestions: both)))
    #expect(mixed.allows == "access to /Users/me and /tmp/logs and rm -f commands and WebFetch(domain:example.com)")
    // The mode is the terminal's own choice: Always Allow never sends it.
    let types = (try decision(mixed.output(.alwaysAllow))["updatedPermissions"] as? [[String: Any]])?.compactMap { $0["type"] as? String }
    #expect(types == ["addDirectories", "addRules", "addRules"] && mixed.suggested.last == "setMode")

    let modeOnly = try #require(PendingPrompt(event: try request("Edit", ["file_path": "/tmp/x"], suggestions: [["type": "setMode", "mode": "acceptEdits", "destination": "session"]])))
    #expect(!modeOnly.canAlwaysAllow && modeOnly.allows == nil)
}

/// Allow, Switch to Auto Mode: allow, and the session goes on in auto mode; not offered once it is in auto mode (T-990).
@Test func allowSwitchesToAutoModeOutsideAutoMode() throws {
    let asked = try #require(PendingPrompt(event: try request("Bash", ["command": "make"], mode: "default")))
    #expect(asked.mode == "default" && asked.canSwitchToAuto)
    let allow = try decision(asked.output(.allowAuto))
    let mode = (allow["updatedPermissions"] as? [[String: Any]])?.first
    #expect(allow["behavior"] as? String == "allow" && mode?["type"] as? String == "setMode" && mode?["mode"] as? String == "auto"
            && mode?["destination"] as? String == "session")
    for already in ["auto", "bypassPermissions"] {
        #expect(try #require(PendingPrompt(event: try request("Bash", ["command": "make"], mode: already))).canSwitchToAuto == false)
    }
    let question = try #require(PendingPrompt(event: try request("AskUserQuestion", ["questions": [["question": "Which?", "options": [["label": "A"]]]]])))
    #expect(!question.canSwitchToAuto && question.output(.allowAuto) == nil)
}
