import Foundation
import Testing
@testable import HQFiles
@testable import HQKit

/// Every way a turn ends without a Stop: what the transcript's end says, and what Claude Code's own session record says.
enum TurnEndFixture {
    static let session = "8c1e4f2a-5b7d-4e19-9a3c-2f6b8d0e1a47"
    static let prompt = #"{"type":"user","message":{"role":"user","content":"test"},"timestamp":"2027-01-15T08:00:00.000Z","isSidechain":false}"#
    static let request = #"{"type":"api-request","timestamp":"2027-01-15T08:00:00.050Z"}"#
    static let meta = [#"{"type":"last-prompt"}"#, #"{"type":"permission-mode"}"#, #"{"type":"frame-link","timestamp":"2027-01-15T08:00:00.100Z"}"#]
    static let answer = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"On it"}]},"timestamp":"2027-01-15T08:00:01.000Z"}"#
    static let toolUse = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_01","name":"Bash","input":{}}]},"timestamp":"2027-01-15T08:00:01.000Z"}"#
    static let refused = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_01","content":"The user doesn't want to proceed with this tool use.","is_error":true}]},"timestamp":"2027-01-15T08:00:02.400Z"}"#
    static func interrupted(_ text: String) -> String {
        #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"\#(text)"}]},"timestamp":"2027-01-15T08:00:02.500Z"}"#
    }
    static let queued = [#"{"type":"queue-operation","operation":"enqueue","timestamp":"2027-01-15T08:00:01.500Z","content":"and the docs"}"#,
                         #"{"type":"queue-operation","operation":"remove","timestamp":"2027-01-15T08:00:02.000Z","content":"and the docs"}"#]
    static let system = #"{"type":"system","subtype":"meta"}"#
    static let followUp = #"{"type":"user","message":{"role":"user","content":"Go on"},"timestamp":"2027-01-15T08:00:09.000Z"}"#

    /// Each ending, with the time the transcript says the turn stopped, or nil when it can't tell.
    static let endings: [(name: String, lines: [String], stopped: TimeInterval?)] = [
        ("Esc before any answer", [prompt, request] + meta, nil),
        ("Esc while Claude thinks", [prompt, request, answer, request] + meta, nil),
        ("Esc mid-answer", [prompt, request, answer, interrupted("[Request interrupted by user]")], 2.5),
        ("Ctrl+C mid-answer", [prompt, request, answer, interrupted("[Request interrupted by user]")] + meta, 2.5),
        ("Esc on a tool use", [prompt, toolUse, refused, interrupted("[Request interrupted by user for tool use]")], 2.5),
        ("a cancelled queued prompt", [prompt, request, toolUse] + queued + meta, nil),
        ("Esc, then a system line", [prompt, answer, interrupted("[Request interrupted by user for tool use]"), system], 2.5),
        ("a prompt after the interrupt", [prompt, answer, interrupted("[Request interrupted by user for tool use]"), system, followUp], nil),
    ]

    static func record(_ status: String, at time: Date, session: String = session, in scratch: Scratch) throws -> String {
        let millis = Int(time.timeIntervalSince1970 * 1000)
        return try scratch.file(#"{"pid":4242,"sessionId":"\#(session)","status":"\#(status)","statusUpdatedAt":\#(millis),"updatedAt":\#(millis)}"#, ext: "json")
    }
}

@Test(arguments: TurnEndFixture.endings.indices)
func turnEndingWithoutStopGoesIdle(_ index: Int) throws {
    let ending = TurnEndFixture.endings[index]
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let idle = base.addingTimeInterval(2.5)
    let (stopped, read) = try Scratch.with { scratch in
        (TranscriptInterrupt.read(try scratch.file(ending.lines.joined(separator: "\n"), ext: "jsonl")),
         ClaudeSessionFile.status(try TurnEndFixture.record("idle", at: idle, in: scratch), sessionID: TurnEndFixture.session))
    }
    #expect(stopped?.timeIntervalSince1970 == ending.stopped.map { 1_800_000_000 + $0 }, "\(ending.name): the transcript says \(String(describing: stopped))")
    if let stopped {
        var interrupted = SessionLive(status: SessionStatus(state: .working, since: base))
        let changed = interrupted.interrupt(at: stopped, now: stopped)
        #expect(changed && interrupted.status.state == .idle, "\(ending.name)")
    }
    // Whatever the transcript says, Claude Code's record says idle: the session leaves Working once both held a moment.
    let said = try #require(read, "\(ending.name)").since
    #expect(read?.status == "idle" && abs(said.timeIntervalSince(idle)) < 0.01)
    var live = SessionLive(status: SessionStatus(state: .working, since: base))
    let early = live.claudeIdle(since: said, now: idle.addingTimeInterval(1))
    #expect(!early, "\(ending.name): a Stop just behind still wins")
    let ended = live.claudeIdle(since: said, now: idle.addingTimeInterval(4))
    #expect(ended, "\(ending.name)")
    #expect(live.status.state == .idle)
}

@Test func claudeRecordOnlyEndsAWorkingTurn() throws {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    try Scratch.with { scratch in
        let busy = try TurnEndFixture.record("busy", at: base, in: scratch)
        let waiting = try TurnEndFixture.record("waiting", at: base, in: scratch)
        let other = try TurnEndFixture.record("idle", at: base, session: "another-session", in: scratch)
        #expect(ClaudeSessionFile.status(busy, sessionID: TurnEndFixture.session)?.status == "busy")
        #expect(ClaudeSessionFile.status(waiting, sessionID: TurnEndFixture.session)?.status == "waiting")
        #expect(ClaudeSessionFile.status(other, sessionID: TurnEndFixture.session) == nil, "a pid reused by another session")
        #expect(ClaudeSessionFile.status("/nonexistent/4242.json", sessionID: TurnEndFixture.session) == nil)
        // A prompt just sent: Claude's record may still say idle from before it. Working holds until Claude had time to say busy.
        var fresh = SessionLive(status: SessionStatus(state: .working, since: base.addingTimeInterval(100)))
        let tooSoon = fresh.claudeIdle(since: base, now: base.addingTimeInterval(101))
        #expect(!tooSoon)
        // A question, a plan or a permission waits on the user: Claude's idle doesn't end it.
        var asking = SessionLive(status: SessionStatus(state: .waiting(.plan), since: base))
        let answered = asking.claudeIdle(since: base, now: base.addingTimeInterval(60))
        #expect(!answered)
        // A Stop already came: done stays done.
        var done = SessionLive(status: SessionStatus(state: .done, since: base))
        let undone = done.claudeIdle(since: base, now: base.addingTimeInterval(60))
        #expect(!undone)
    }
}

/// T-691: an answer in the terminal sends no hook; Claude's record stops saying "waiting" once it is answered.
@Test func claudeRecordEndsAnAnsweredWait() throws {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    try Scratch.with { scratch in
        let busy = try TurnEndFixture.record("busy", at: base.addingTimeInterval(5), in: scratch)
        let other = try TurnEndFixture.record("busy", at: base.addingTimeInterval(5), session: "another-session", in: scratch)
        let said = try #require(ClaudeSessionFile.status(busy, sessionID: TurnEndFixture.session))
        #expect(said.status == "busy" && abs(said.since.timeIntervalSince(base.addingTimeInterval(5))) < 0.01)
        #expect(ClaudeSessionFile.status(other, sessionID: TurnEndFixture.session) == nil, "a pid reused by another session")
        for (wait, claude, after) in [(WaitReason.permission, "busy", SessionState.working), (.permission, "shell", .working), (.permission, "idle", .idle), (.question, "busy", .working), (.plan, "idle", .idle)] {
            var live = SessionLive(status: SessionStatus(state: .waiting(wait), since: base))
            let stale = live.claudeAnswered(claude, since: base.addingTimeInterval(-1))
            #expect(!stale, "a record from before the wait")
            let still = live.claudeAnswered("waiting", since: base.addingTimeInterval(1))
            #expect(!still, "Claude still waits")
            let ended = live.claudeAnswered(claude, since: base.addingTimeInterval(2))
            #expect(ended)
            #expect(live.status.state == after)
        }
        var working = SessionLive(status: SessionStatus(state: .working, since: base))
        let notWaiting = working.claudeAnswered("idle", since: base.addingTimeInterval(2))
        #expect(!notWaiting, "only a wait is answered")
        var failed = SessionLive(status: SessionStatus(state: .failed, since: base))
        let notFailed = failed.claudeAnswered("busy", since: base.addingTimeInterval(2))
        #expect(!notFailed, "a failure is no wait")
    }
}

@Test func claudeRecordNamesTheSessionItsPidRuns() throws {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    try Scratch.with { scratch in
        let mine = try TurnEndFixture.record("busy", at: base, in: scratch)
        let other = try TurnEndFixture.record("idle", at: base, session: "another-session", in: scratch)
        #expect(ClaudeSessionFile.sessionID(mine) == TurnEndFixture.session)
        #expect(ClaudeSessionFile.sessionID(other) == "another-session")
        #expect(ClaudeSessionFile.sessionID("/nonexistent/4242.json") == nil)
    }
}

/// T-1087: an interrupt the transcript gives no time says nothing about when: a turn begun after it goes on.
@Test func anInterruptWithoutATimeLeavesANewTurnWorking() {
    let untimed = #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#
    let text = [TurnEndFixture.prompt, TurnEndFixture.answer, untimed].joined(separator: "\n")
    #expect(TranscriptInterrupt.read(in: text) == nil)
    var live = SessionLive(status: SessionStatus(state: .working, since: .now))
    if let at = TranscriptInterrupt.read(in: text) { live.interrupt(at: at, now: .now) }
    #expect(live.status.state == .working)
}
