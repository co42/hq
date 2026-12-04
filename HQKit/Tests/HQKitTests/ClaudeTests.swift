import Foundation
import Testing
@testable import HQFiles
@testable import HQKit

// MARK: Model

@Test func modelFamilyAndEffortShort() {
    #expect(ClaudeModel.family("claude-opus-5-5") == "Opus")
    #expect(ClaudeModel.family("claude-opus-5-5[1m]") == "Opus")
    #expect(ClaudeModel.family("sonnet") == "Sonnet")
    #expect(ClaudeModel.family("claude-fable-5-2") == "Fable")
    #expect(ClaudeModel.family("gpt-x") == "gpt-x")
    #expect(ClaudeModel.shortEffort("xhigh") == "VH")
    #expect(ClaudeModel.shortEffort("medium") == "M")
    #expect(ClaudeModel.effortTitle("xhigh") == "Very High")
    #expect(ClaudeModel.shortTokens(441_898) == "442k")
    #expect(ClaudeModel.shortTokens(800) == "800")
}

@Test func claudeCodesOwnDefaults() throws {
    try Scratch.with { scratch in
        let path = try scratch.file(#"{"model":"opus","effortLevel":"high","theme":"dark"}"#, ext: "json")
        #expect(ClaudeModel.defaults(settings: path) == ("opus", "high"))
        try #"{"effortLevel":"huge"}"#.write(toFile: path, atomically: true, encoding: .utf8)
        #expect(ClaudeModel.defaults(settings: path) == (nil, nil))
        #expect(ClaudeModel.defaults(settings: path + ".none") == (nil, nil))
    }
}

@Test func usageFromTheLastMainReply() {
    let lines = [
        #"{"type":"assistant","effort":"high","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":10,"output_tokens":5}}}"#,
        #"{"type":"assistant","effort":"xhigh","message":{"model":"claude-opus-5-5","usage":{"input_tokens":2,"cache_creation_input_tokens":1032,"cache_read_input_tokens":440864,"output_tokens":143}}}"#,
        #"{"type":"assistant","isSidechain":true,"effort":"low","message":{"model":"claude-haiku-5-5","usage":{"input_tokens":9}}}"#,
        #"{"type":"assistant","message":{"model":"<synthetic>","usage":{"input_tokens":0}}}"#,
        #"{"type":"user","message":{"content":"hi"}}"#,
    ]
    let usage = ClaudeModel.usage(in: lines.joined(separator: "\n"))
    #expect(usage == ClaudeModel.Usage(model: "claude-opus-5-5", effort: "xhigh", contextTokens: 442_041))
    #expect(ClaudeModel.usage(in: lines[4]) == nil)
    let dated = #"{"type":"assistant","timestamp":"2026-11-13T12:34:56.789Z","message":{"model":"claude-opus-5-5"}}"#
    #expect(ClaudeModel.usage(in: dated)?.at == (try? Date("2026-11-13T12:34:56.789Z", strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))))
}

// MARK: Transcript titles

@Test func transcriptTitlesReadTheLastOfEach() throws {
    let lines = [
        #"{"type":"ai-title","aiTitle":"Registry push"}"#,
        #"{"type":"custom-title","customTitle":"Retries"}"#,
        #"{"type":"ai-title","aiTitle":"Registry push path"}"#,
        #"{"type":"custom-title"}"#,
        #"{"type":"note","kind":"custom-title"}"#,
    ].joined(separator: "\n") + "\n"
    let titles = TranscriptTitle.Titles(renamed: "Retries", claude: "Registry push path")
    #expect(TranscriptTitle.read(in: lines) == titles)
    #expect(TranscriptTitle.read(in: #"{"type":"user"}"#) == .init())
    try Scratch.with { scratch in
        let path = try scratch.file(lines, ext: "jsonl")
        #expect(TranscriptTitle.read(path) == titles)
        #expect(TranscriptTitle.lastRename(path) == "Retries")
        // A rename past the tail it reads: lastRename finds it however far back.
        let progress = String(repeating: #"{"type":"progress"}"# + "\n", count: 4_000)
        let far = try scratch.file(#"{"type":"custom-title","customTitle":"Registry retries"}"# + "\n" + progress
                                   + #"{"type":"ai-title","aiTitle":"Something else"}"# + "\n", ext: "jsonl")
        #expect(TranscriptTitle.read(far, tail: 4_096) == .init(claude: "Something else"))
        #expect(TranscriptTitle.lastRename(far) == "Registry retries")
        #expect(TranscriptTitle.lastRename(scratch.folder.appending(path: "none.jsonl").path) == nil)
        #expect(TranscriptTitle.read(scratch.folder.appending(path: "none.jsonl").path) == .init())
    }
}

// MARK: Version

@Test func claudeVersionFromPathsAndOrder() {
    #expect(ClaudeVersion.inPath("/Users/x/.local/share/claude/versions/2.1.325") == "2.1.325")
    #expect(ClaudeVersion.inPath("/Users/x/.local/share/claude/versions/2.1.325/claude") == "2.1.325")
    #expect(ClaudeVersion.inPath("/opt/homebrew/bin/claude") == nil)
    #expect(ClaudeVersion.isOlder("2.1.99", than: "2.1.325"))
    #expect(!ClaudeVersion.isOlder("2.1.325", than: "2.1.325"))
    #expect(ClaudeVersion.isOlder("2.1", than: "2.1.1"))
    #expect(!ClaudeVersion.isOlder("3.0.0", than: "2.9.9"))
}

@Test func claudeVersionInstalledFollowsTheLink() throws {
    try Scratch.with { scratch in
        let target = try scratch.write("", to: "claude/versions/2.1.330")
        let link = scratch.folder.appending(path: "claude-link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target.path)
        #expect(ClaudeVersion.installed(link: link) == "2.1.330")
    }
}

// MARK: Process

@Test func claudeProcessReadsTheKernel() {
    let me = getpid()
    #expect(ClaudeProcess.path(of: me) != nil)
    #expect(!ClaudeProcess.isClaude(me))
    #expect(ClaudeProcess.ancestors(of: me).first == getppid())
    #expect(ClaudeProcess.current(["CLAUDE_PID": "\(me)"])?.pid == me)
    #expect(!ClaudeProcess.isRunningClaude(me))
}
