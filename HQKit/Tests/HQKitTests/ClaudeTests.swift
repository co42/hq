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
