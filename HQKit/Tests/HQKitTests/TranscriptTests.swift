import Foundation
import Testing
@testable import HQFiles
@testable import HQKit

/// One transcript with every fact HQ reads: titles, replies, background tasks and their ends, an interrupt, a line that
/// isn't JSON.
enum TranscriptFixture {
    static let lines = [
        #"{"type":"ai-title","aiTitle":"Registry push"}"#,
        #"{"type":"custom-title","customTitle":"Retries"}"#,
        #"{"type":"user","message":{"role":"user","content":"test"},"timestamp":"2027-01-15T08:00:00.000Z"}"#,
        #"{"type":"assistant","effort":"high","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":10,"output_tokens":5}}}"#,
        #"{"type":"assistant","effort":"xhigh","timestamp":"2027-01-15T08:00:01.500Z","message":{"model":"claude-opus-5-5","usage":{"input_tokens":2,"cache_creation_input_tokens":1032,"cache_read_input_tokens":440864,"output_tokens":143}}}"#,
        #"{"type":"assistant","isSidechain":true,"effort":"low","message":{"model":"claude-haiku-5-5","usage":{"input_tokens":9}}}"#,
        #"{"type":"assistant","message":{"model":"<synthetic>","usage":{"input_tokens":0}}}"#,
        #"{"type":"user","toolUseResult":{"stdout":"","backgroundTaskId":"bkokex8jp"}}"#,
        #"{"type":"user","toolUseResult":{"stdout":"","backgroundTaskId":"bd6kqf7fg","timedOutAfterMs":120000}}"#,
        #"{"type":"user","toolUseResult":{"taskId":"b6emd4t3y","timeoutMs":300000,"persistent":false}}"#,
        #"{"type":"user","toolUseResult":{"isAsync":true,"status":"async_launched","agentId":"ae810fd68b52dc819"}}"#,
        #"{"type":"user","toolUseResult":{"status":"completed","agentId":"a71395aa9b92fd750"}}"#,
        // Claude's own words never end a task: only the notifications it receives.
        #"{"type":"assistant","message":{"content":[{"type":"text","text":"<task-notification><task-id>bd6kqf7fg</task-id>"}]}}"#,
        #"{"type":"ai-title","aiTitle":"Registry push path"}"#,
        #"{"type":"custom-title"}"#,
        #"{"type":"note","kind":"custom-title"}"#,
        #"{"type":"queue-operation","operation":"enqueue","content":"<task-notification>\n<task-id>bkokex8jp</task-id>\n<status>completed</status>"}"#,
        #"{"type":"user","toolUseResult":{"message":"Successfully stopped task: b6emd4t3y (sleep 9)","task_id":"b6emd4t3y","task_type":"local_bash"}}"#,
        #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]},"timestamp":"2027-01-15T08:00:02.500Z"}"#,
        #"{"type":"system","subtype":"meta"}"#,
        #"not JSON, though it says "type":"user""#,
    ]
    static let text = lines.joined(separator: "\n") + "\n"

    static func date(_ text: String) -> Date? { Date(iso: text) }

    static var facts: TranscriptFacts {
        var facts = TranscriptFacts()
        facts.renamed = "Retries"
        facts.title = "Registry push path"
        facts.usage = ClaudeModel.Usage(model: "claude-opus-5-5", effort: "xhigh", contextTokens: 442_041, at: date("2027-01-15T08:00:01.500Z"))
        facts.interrupt = date("2027-01-15T08:00:02.500Z")
        return facts
    }

    /// The reader fed the transcript in pieces cut at `cuts`, as a file read while Claude writes it: each read starts at
    /// the reader's offset.
    static func read(cuts: [Int]) -> TranscriptReader {
        let bytes = Data(text.utf8)
        var reader = TranscriptReader()
        for cut in cuts + [bytes.count] where cut > Int(reader.offset) {
            reader.take(bytes.subdata(in: Int(reader.offset)..<cut))
        }
        return reader
    }
}

@Test func theSameLinesGiveTheSameFacts() {
    let bytes = TranscriptFixture.text.utf8.count
    var lineEnds: [Int] = []
    var end = 0
    for line in TranscriptFixture.lines {
        end += line.utf8.count + 1
        lineEnds.append(end)
    }
    let readings = [("whole", TranscriptFixture.read(cuts: [])), ("line by line", TranscriptFixture.read(cuts: lineEnds)),
                    ("every 7 bytes", TranscriptFixture.read(cuts: Array(stride(from: 7, to: bytes, by: 7))))]
    for (name, reader) in readings {
        let facts = reader.facts
        let expected = TranscriptFixture.facts
        #expect((facts.renamed, facts.title) == (expected.renamed, expected.title), "\(name)")
        #expect(facts.usage == expected.usage, "\(name)")
        #expect(facts.interrupt == expected.interrupt, "\(name)")
        #expect(facts.tasks.launched == ["bkokex8jp", "bd6kqf7fg", "b6emd4t3y", "ae810fd68b52dc819"], "\(name)")
        #expect(facts.tasks.running == 2, "\(name)")
        #expect(reader.offset == UInt64(bytes), "\(name)")
    }
    #expect(BackgroundTasks.phrase(1) == "1 background task")
    #expect(BackgroundTasks.phrase(2) == "2 background tasks")
}

@Test func whatALaterLineSaysReplacesWhatAnEarlierOneSaid() {
    var reader = TranscriptFixture.read(cuts: [])
    // A prompt after the interrupt: the last turn wasn't stopped.
    reader.take(Data((#"{"type":"user","message":{"role":"user","content":"Go on"},"timestamp":"2027-01-15T08:00:09.000Z"}"# + "\n").utf8))
    #expect(reader.facts.interrupt == nil)
    // Lines with nothing HQ reads keep every fact.
    let before = reader.facts
    reader.take(Data((#"{"type":"progress"}"# + "\n" + #"{"type":"assistant","message":{"content":[]}}"# + "\n").utf8))
    #expect(reader.facts == before)
    // An interrupt with no time says nothing about when (T-1087).
    reader.take(Data((#"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}"# + "\n").utf8))
    #expect(reader.facts.interrupt == nil)
}

@Test func anEffortShowsAsSoonAsTheCommandAnswers() {
    func line(_ text: String) -> Data { Data((text + "\n").utf8) }
    func answer(_ effort: String, at time: String) -> Data {
        line(#"{"type":"user","message":{"role":"user","content":"<local-command-stdout>Set effort level to \#(effort) (saved as your default for new sessions): Fast</local-command-stdout>"},"timestamp":"\#(time)"}"#)
    }
    var reader = TranscriptFixture.read(cuts: [])
    // A tool's result that quotes the answer, then the command itself and its answer, read in one piece.
    reader.take(line(#"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"<local-command-stdout>Set effort level to max</local-command-stdout>"}]}}"#)
                + line(#"{"type":"user","message":{"role":"user","content":"<command-name>/effort</command-name>"}}"#)
                + answer("medium", at: "2027-01-15T08:00:10.000Z"))
    #expect(reader.facts.usage == ClaudeModel.Usage(model: "claude-opus-5-5", effort: "medium", contextTokens: 442_041,
                                                    at: TranscriptFixture.date("2027-01-15T08:00:10.000Z")))
    // An effort Claude Code names that HQ doesn't know changes nothing.
    reader.take(answer("auto", at: "2027-01-15T08:00:11.000Z"))
    #expect(reader.facts.usage?.effort == "medium")
    // A later reply wins, in the same piece as the answer too.
    reader.take(answer("low", at: "2027-01-15T08:00:12.000Z") + line(TranscriptFixture.lines[4]))
    #expect(reader.facts.usage?.effort == "xhigh")
    // Before any reply, the answer alone.
    var fresh = TranscriptReader()
    fresh.take(answer("high", at: "2027-01-15T08:00:13.000Z"))
    #expect(fresh.facts.usage == ClaudeModel.Usage(effort: "high", at: TranscriptFixture.date("2027-01-15T08:00:13.000Z")))
}

@Test func aLineWrittenInTwoPiecesIsReadOnceWhole() throws {
    try Scratch.with { scratch in
        let first = TranscriptFixture.lines[0], second = TranscriptFixture.lines[4]
        let half = second.utf8.count / 2
        let path = try scratch.file(first + "\n" + String(second.prefix(half)), ext: "jsonl")
        var reader = TranscriptReader()
        reader.read(path: path)
        #expect(reader.facts.title == "Registry push" && reader.facts.usage == nil)
        #expect(reader.offset == UInt64(first.utf8.count + 1))
        // The rest of the line, appended: the reader reads it from its start, whole, once.
        let handle = try #require(FileHandle(forWritingAtPath: path))
        handle.seekToEndOfFile()
        handle.write(Data((String(second.dropFirst(half)) + "\n").utf8))
        try handle.close()
        reader.read(path: path)
        #expect(reader.facts.usage?.contextTokens == 442_041)
        let size = UInt64(first.utf8.count + second.utf8.count + 2)
        #expect(reader.offset == size)
        #expect(reader.next(size: size) == nil)
        // Rewritten shorter: read again from its start.
        try (TranscriptFixture.lines[9] + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        reader.read(path: path)
        #expect(reader.facts.tasks.launched == ["b6emd4t3y"] && reader.facts.title == nil)
        // A transcript that's gone changes nothing.
        reader.read(path: path + ".none")
        #expect(reader.facts.tasks.running == 1)
    }
}

@Test func itsClaudeQuittingEndsEveryBackgroundTask() {
    var reader = TranscriptFixture.read(cuts: [])
    reader.ended()
    #expect(reader.facts.tasks.running == 0)
    // A resume reads on: a task launched before the quit stays ended, a new one runs.
    reader.take(Data((TranscriptFixture.lines[7] + "\n" + #"{"type":"user","toolUseResult":{"backgroundTaskId":"bnew"}}"# + "\n").utf8))
    #expect(reader.facts.tasks.running == 1)
}
