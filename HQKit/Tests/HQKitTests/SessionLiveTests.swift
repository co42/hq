import Foundation
import Testing
@testable import HQKit

/// Each event the plugin's hooks send has its name in HQ, and no name HQ knows is one the plugin never sends.
@Test func hookNamesAreThePluginsEvents() throws {
    let hooks = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../plugin/hooks/hooks.json")
    let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: hooks)) as? [String: Any])
    let sent = try #require(object["hooks"] as? [String: Any]).keys.sorted()
    #expect(HookEvent.Name.all.map(\.rawValue).sorted() == sent)
    #expect(HookEvent(json: Data(#"{"hook_event_name":"Stop","session_id":"a"}"#.utf8))?.name == .stop)
    #expect(HookEvent(json: Data(#"{"hook_event_name":"Later","session_id":"a"}"#.utf8))?.name.rawValue == "Later")
}

@Test func sessionAttention() {
    let now = Date.now
    #expect(SessionStatus(state: .waiting(.plan), since: now).needsYou)
    #expect(SessionStatus(state: .failed, since: now).needsYou)
    #expect(!SessionStatus(state: .done, unread: true, since: now).needsYou)
    #expect(SessionStatus(state: .done, unread: true, since: now).isNew)
    #expect(!SessionStatus(state: .done, unread: false, since: now).isNew)
    #expect(!SessionStatus(state: .working, since: now).needsYou)
}

@Test("Elapsed times stay short", arguments: [
    (20, "<1m"), (240, "4m"), (7_200, "2h"), (3 * 86_400, "3d"), (13 * 86_400, "13d"), (21 * 86_400, "3w"),
    (59 * 86_400, "8w"), (60 * 86_400, "2mo"), (364 * 86_400, "12mo"), (365 * 86_400, "1y"), (800 * 86_400, "2y"),
] as [(TimeInterval, String)])
func elapsed(_ seconds: TimeInterval, expected: String) {
    let now = Date.now
    #expect(Elapsed.short(from: now.addingTimeInterval(-seconds), to: now) == expected)
}

// MARK: Hook events

@Test func hookEventParsing() throws {
    let ask = try HookFixture.event(named: "PreToolUse", tool: "AskUserQuestion", input: [
        "questions": [["question": "Redis or Postgres?", "options": [["label": "Redis"], ["label": "Postgres"]]]],
    ])
    #expect(ask.question == "Redis or Postgres?")
    #expect(ask.options == ["Redis", "Postgres"])
    #expect(ask.toolSummary == nil)
    let bash = try HookFixture.event(named: "PermissionRequest", tool: "Bash",
                                     input: ["command": "kubectl rollout restart deploy/api", "description": "Restart"])
    #expect(bash.toolSummary == "kubectl rollout restart deploy/api")
    #expect(try HookFixture.event(named: "SessionStart", extra: ["session_title": "", "source": "clear"]).title == nil)
    #expect(HookEvent(json: Data(#"{"hook_event_name":"Stop"}"#.utf8)) == nil)
    #expect(SessionState(key: SessionState.waiting(.plan).key) == .waiting(.plan))
}

@Test func hookEventSummaries() throws {
    // A tool with none of the known keys: its input as JSON, cut at 500.
    let long = try HookFixture.event(named: "PreToolUse", tool: "mcp__linear__save", input: ["team": "infra", "body": String(repeating: "x", count: 600)])
    #expect(long.toolSummary?.count == 500 && long.toolSummary?.hasPrefix(#"{"body":"xxx"#) == true)
    #expect(try HookFixture.event(HookFixture.elicitation).toolSummary == "Pick a team")
    // A description that only repeats the summary is left out.
    let described = try HookFixture.event(named: "PreToolUse", tool: "Task", input: ["description": "Explore the repo"])
    #expect(described.toolSummary == "Explore the repo" && described.toolDetail == nil)
    #expect(try HookFixture.event(HookFixture.permission()).toolDetail == "Restart the API")
    let two = try HookFixture.event(named: "PreToolUse", tool: "AskUserQuestion", input: ["questions": [["question": "A?"], ["question": "B?"]]])
    #expect(two.questionCount == 2 && two.question == "A?")
}

@Test func everyFixtureParsesAndSaysItsThread() throws {
    let all = [HookFixture.sessionStart(source: "startup"), HookFixture.prompt, HookFixture.question, HookFixture.questionAnswered,
               HookFixture.plan, HookFixture.permission(), HookFixture.permissionPrompt, HookFixture.elicitation, HookFixture.toolDone(),
               HookFixture.toolFailed(), HookFixture.stop, HookFixture.stopFailure, HookFixture.preCompact, HookFixture.postCompact,
               HookFixture.sessionEnd(reason: "clear")]
    for json in all {
        let event = try #require(HookEvent(json: Data(json.utf8)), "\(json.prefix(80))")
        #expect(event.sessionID == HookFixture.session && event.agentID == nil)
    }
    #expect(try HookFixture.event(HookFixture.toolDone(agent: HookFixture.agent)).agentID == HookFixture.agent)
    #expect(try HookFixture.event(HookFixture.permission(agent: HookFixture.agent)).agentID == HookFixture.agent)
    #expect(try HookFixture.event(HookFixture.plan).planPath == "/Users/me/.claude/plans/retry.md")
}

// MARK: The state machine

@Test func sessionStateMachine() throws {
    let start = Date(timeIntervalSince1970: 0)
    var live = SessionLive(status: SessionStatus(state: .idle, since: start))
    func send(_ name: String, tool: String? = nil, input: [String: Any]? = nil, extra: [String: Any] = [:], at seconds: Double = 1) throws {
        live.apply(try HookFixture.event(named: name, tool: tool, input: input, extra: extra), now: start.addingTimeInterval(seconds))
    }
    try send("UserPromptSubmit")
    #expect(live.status.state == .working)
    try send("PreToolUse", tool: "AskUserQuestion", input: ["questions": [["question": "Which?"]]], at: 2)
    try send("PermissionRequest", tool: "AskUserQuestion", at: 3)
    try send("Notification", extra: ["notification_type": "permission_prompt"], at: 9)
    #expect(live.status.state == .waiting(.question))
    #expect(live.status.since == start.addingTimeInterval(2))
    try send("PostToolUse", tool: "AskUserQuestion", at: 20)
    #expect(live.status.state == .working)
    try send("PermissionRequest", tool: "Bash", input: ["command": "rm -rf build"], at: 21)
    #expect(live.status.state == .waiting(.permission) && live.toolInput == "rm -rf build")
    try send("PostToolUse", at: 22)
    // With no PreToolUse before (lost while HQ restarted): still a question, or a plan.
    try send("PermissionRequest", tool: "AskUserQuestion",
             input: ["questions": [["question": "Which cache?", "options": [["label": "LRU"], ["label": "LFU"]]]]], at: 22)
    #expect(live.status.state == .waiting(.question) && live.question == "Which cache?" && live.options == ["LRU", "LFU"] && live.questionCount == 1)
    try send("PostToolUse", tool: "AskUserQuestion", at: 22)
    try send("PermissionRequest", tool: "ExitPlanMode", input: ["plan": "# P", "planFilePath": "/tmp/p.md"], at: 22)
    #expect(live.status.state == .waiting(.plan) && live.planPath == "/tmp/p.md")
    try send("PostToolUse", tool: "ExitPlanMode", at: 22)
    try send("PreCompact", at: 23)
    #expect(live.status.state == .compacting)
    try send("PostCompact", at: 24)
    try send("SessionStart", extra: ["source": "compact"], at: 24)
    #expect(live.status.state == .working)
    try send("Stop", extra: ["last_assistant_message": "Done."], at: 30)
    #expect(live.status.state == .done && live.status.isNew && !live.status.needsYou && live.lastMessage == "Done.")
    try send("UserPromptSubmit", at: 40)
    #expect(!live.status.unread)
    try send("StopFailure", extra: ["error": "model_not_found"], at: 41)
    #expect(live.status.state == .failed && live.error == "model_not_found")
    try send("SessionEnd", extra: ["reason": "prompt_input_exit"], at: 50)
    #expect(live.status.state == .ended && live.status.lastActivity == start.addingTimeInterval(50))
}

/// A session walked through events, each a second after the last.
private struct Walk {
    var live = SessionLive(status: SessionStatus(state: .idle, since: Date(timeIntervalSince1970: 0)))
    var clock = 0.0

    mutating func send(_ json: String) throws {
        send(try HookFixture.event(json))
    }

    mutating func send(_ event: HookEvent) {
        clock += 1
        live.apply(event, now: Date(timeIntervalSince1970: clock))
    }

    var state: SessionState { live.status.state }
}

@Test func aSubagentsToolCallsLeaveTheMainThreadsWait() throws {
    for (ask, answer) in [(HookFixture.question, HookFixture.questionAnswered), (HookFixture.plan, HookFixture.toolDone("ExitPlanMode")),
                          (HookFixture.permission(), HookFixture.toolDone("Bash"))] {
        var walk = Walk()
        try walk.send(HookFixture.prompt)
        try walk.send(ask)
        let waiting = walk.state
        let since = walk.live.status.since
        #expect(walk.live.status.needsYou)
        try walk.send(HookFixture.toolDone(agent: HookFixture.agent))
        try walk.send(HookFixture.toolFailed(agent: HookFixture.otherAgent))
        #expect(walk.state == waiting && walk.live.status.since == since, "a background agent's tool call ended \(waiting)")
        #expect(walk.live.status.lastActivity == Date(timeIntervalSince1970: walk.clock))
        try walk.send(answer)
        #expect(walk.state == .working)
    }
}

@Test func aSubagentsPermissionEndsWithItsOwnToolCall() throws {
    var walk = Walk()
    try walk.send(HookFixture.prompt)
    try walk.send(HookFixture.permission(agent: HookFixture.agent))
    #expect(walk.state == .waiting(.permission) && walk.live.waiter == HookFixture.agent)
    try walk.send(HookFixture.permissionPrompt)
    try walk.send(HookFixture.toolDone())
    try walk.send(HookFixture.toolDone(agent: HookFixture.otherAgent))
    #expect(walk.state == .waiting(.permission), "another thread's tool call answered the subagent's permission")
    try walk.send(HookFixture.toolDone("Bash", agent: HookFixture.agent))
    #expect(walk.state == .working && walk.live.waiter == nil)
    // A main-thread permission still ends with any main-thread tool event: a rejection sends nothing.
    try walk.send(HookFixture.permission())
    try walk.send(HookFixture.toolFailed())
    #expect(walk.state == .working)
}

@Test func aSubagentNeitherClearsAFailureNorEndsACompaction() throws {
    var walk = Walk()
    try walk.send(HookFixture.prompt)
    try walk.send(HookFixture.stopFailure)
    try walk.send(HookFixture.toolDone(agent: HookFixture.agent))
    #expect(walk.state == .failed)
    try walk.send(HookFixture.prompt)
    try walk.send(HookFixture.preCompact)
    try walk.send(HookFixture.toolDone(agent: HookFixture.agent))
    #expect(walk.state == .compacting)
    try walk.send(HookFixture.postCompact)
    #expect(walk.state == .working)
    // Done while background agents still work: their tool calls show it working again.
    try walk.send(HookFixture.stop)
    try walk.send(HookFixture.toolDone(agent: HookFixture.agent))
    #expect(walk.state == .working)
}

@Test func aReplayedEventOlderThanTheStateChangesNothing() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    var live = SessionLive(status: SessionStatus(state: .idle, since: start))
    live.apply(try HookFixture.event(HookFixture.prompt), now: start.addingTimeInterval(5))
    live.apply(try HookFixture.event(HookFixture.stop), now: start.addingTimeInterval(10))
    let done = live.status
    // Kept by `hq hook` while HQ launched, replayed after the live Stop.
    let late = start.addingTimeInterval(4)
    live.apply(try HookFixture.event(HookFixture.prompt, at: late), now: late)
    live.apply(try HookFixture.event(HookFixture.permission(), at: late), now: late)
    #expect(live.status == done, "\(live.status)")
    #expect(live.status.isNew)
    // A replayed event from after the state applies.
    let after = start.addingTimeInterval(12)
    live.apply(try HookFixture.event(HookFixture.prompt, at: after), now: after)
    #expect(live.status.state == .working && live.status.lastActivity == after)
}

/// The interrupt the transcript says, from before the state began, changes nothing.
@Test func anInterruptOlderThanTheStateChangesNothing() {
    let stopped = Date(timeIntervalSince1970: 1_800_000_002.5)
    var later = SessionLive(status: SessionStatus(state: .working, since: stopped.addingTimeInterval(10)))
    let unchanged = later.interrupt(at: stopped, now: .now)
    #expect(!unchanged && later.status.state == .working)
}

// MARK: Waits and starts

@Test func anElicitationWaitsOnAnMCPTool() throws {
    var walk = Walk()
    try walk.send(HookFixture.prompt)
    try walk.send(HookFixture.elicitation)
    #expect(walk.state == .waiting(.permission) && walk.live.tool == "an MCP tool" && walk.live.toolInput == "Pick a team")
}

/// A permission prompt that comes only as a Notification waits on the tool before it.
@Test func aPermissionPromptAloneWaitsOnTheToolBefore() throws {
    var walk = Walk()
    try walk.send(HookFixture.prompt)
    walk.send(try HookFixture.event(named: "PreToolUse", tool: "Bash", input: ["command": "go test ./...", "description": "Run tests"]))
    #expect(walk.state == .working)
    try walk.send(HookFixture.permissionPrompt)
    #expect(walk.state == .waiting(.permission) && walk.live.tool == "Bash" && walk.live.toolInput == "go test ./...")
    #expect(walk.live.toolDetail == "Run tests")
}

@Test func aCompactionDuringAWaitReturnsToIt() throws {
    var walk = Walk()
    try walk.send(HookFixture.prompt)
    try walk.send(HookFixture.question)
    try walk.send(HookFixture.preCompact)
    #expect(walk.state == .compacting)
    try walk.send(HookFixture.postCompact)
    #expect(walk.state == .waiting(.question))
}

/// A new, resumed or cleared session waits for a prompt; a compaction's start goes on with the turn.
@Test(arguments: [("startup", SessionState.idle), ("resume", .idle), ("clear", .idle), ("compact", .working)])
func aSessionStartIsIdleButAfterACompaction(_ source: String, _ state: SessionState) throws {
    var walk = Walk()
    try walk.send(HookFixture.prompt)
    try walk.send(HookFixture.sessionStart(source: source))
    #expect(walk.state == state)
}

@Test func liveStateRoundTrips() throws {
    let since = Date(timeIntervalSinceReferenceDate: 1000.25)
    let live = SessionLive(status: SessionStatus(state: .waiting(.plan), unread: true, since: since), beforeCompact: .working,
                           tool: "Bash", options: ["Yes", "No"], questionCount: 2, lastMessage: "Done.")
    let back = try JSONDecoder().decode(SessionLive.self, from: JSONEncoder().encode(live))
    #expect(back == live)
    #expect(String(decoding: try JSONEncoder().encode(SessionState.waiting(.plan)), as: UTF8.self) == "\"waiting:plan\"")
}
