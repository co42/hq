import Foundation
import Testing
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
