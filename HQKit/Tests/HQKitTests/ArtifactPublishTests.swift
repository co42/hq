import Foundation
import Testing
@testable import HQFiles
@testable import HQKit

private func artifact(_ name: String = "PostToolUse", input: [String: Any]? = nil, response: Any? = nil) throws -> PublishedArtifact? {
    try HookFixture.event(named: name, tool: "Artifact", input: input, response: response).artifact
}

@Test func artifactPublishParsing() throws {
    #expect(try artifact(input: ["file_path": "/tmp/p.html"], response: "Published https://claude.ai/code/artifact/3f2a-91 (private)")
            == PublishedArtifact(url: "https://claude.ai/code/artifact/3f2a-91", file: "/tmp/p.html"))
    let object = try artifact(input: ["title": "Plan"], response: ["result": ["url": "https://claude.ai/artifact/abc"]])
    #expect(object?.url == "https://claude.ai/artifact/abc")
    #expect(object?.title == "Plan")
    let update = try artifact(input: ["url": "https://claude.ai/artifact/abc", "file_path": "p.html"], response: [String: Any]())
    #expect(update?.url == "https://claude.ai/artifact/abc")
    #expect(try artifact(input: ["action": "list"], response: "https://claude.ai/artifact/abc") == nil)
    #expect(try artifact(input: ["asset": true, "url": "https://claude.ai/artifact/abc"]) == nil)
    #expect(try artifact("PreToolUse", input: ["url": "https://claude.ai/artifact/abc"]) == nil)
    // A page that copies a file from another artifact is the one published, not the source, wherever the source shows.
    let copied = try artifact(
        input: ["file_path": "/tmp/pitch.html", "files": ["logo.png": ["artifact": "https://claude.ai/artifact/SOURCE1", "path": "logo.png"]]],
        response: ["copied": "logo.png ← https://claude.ai/artifact/SOURCE1",
                   "text": "Published /tmp/pitch.html at https://claude.ai/artifact/MADE2 (Version 1)"])
    #expect(copied?.url == "https://claude.ai/artifact/MADE2")
    let noSentence = try artifact(input: ["from_url": "https://claude.ai/artifact/SOURCE1", "file_path": "p.html"],
                                  response: "https://claude.ai/artifact/SOURCE1 https://claude.ai/artifact/MADE3")
    #expect(noSentence?.url == "https://claude.ai/artifact/MADE3")
    #expect(try HookFixture.event(named: "PostToolUse", tool: "Read", response: "https://claude.ai/artifact/abc").artifact == nil)
    try Scratch.with { scratch in
        let page = try scratch.file("<html><head><title>\n  Push plan </title></head></html>", ext: "html")
        #expect(PublishedArtifact.title(ofPage: page) == "Push plan")
    }
}

/// A PostToolUse of the artifacts connector, its response as Claude Code 2.1 records it: content blocks, the first one's text JSON.
private func connector(_ tool: String, input: [String: Any] = [:], answer: String, server: String = "claude-artifacts") throws -> HookEvent {
    let blocks = [["type": "text", "text": answer],
                  ["type": "text", "text": "Once this session's watch on this artifact connects, a comment sent to Claude wakes it."]]
    return try HookFixture.event(named: "PostToolUse", tool: "mcp__\(server)__\(tool)", input: input, response: blocks)
}

@Test func connectorPublishParsing() throws {
    let answer = #"{"contract":"0.0.0","favicon":"","history":["1796246992-1b96"],"icon":"Chat","read":"owner","seq":1,"slug":"ab022f4a-0000-4c45-ba21-8a9973cc5b29","title":"Answers Mockup","updated_at":"2026-12-02T21:29:52Z","url":"https://claude.ai/artifact/MADE1","version":"1796246992-1b96","wake":{"reason":"no_address","state":"not_armed"}}"#
    let made = try connector("publish_files", input: ["files": [["as": "index.html", "path": "/tmp/mockup.html"]], "title": "Answers Mockup", "icon": "chat"],
                             answer: answer)
    #expect(made.artifact == PublishedArtifact(url: "https://claude.ai/artifact/MADE1", title: "Answers Mockup"))
    // A republish names the artifact by slug and leaves the title out: the answer carries the current one.
    let republished = try connector("publish_files", input: ["slug": "ab022f4a-0000-4c45-ba21-8a9973cc5b29", "base_version": "1", "files": []],
                                    answer: answer)
    #expect(republished.artifact?.url == "https://claude.ai/artifact/MADE1")
    #expect(republished.artifact?.title == "Answers Mockup")
    #expect(try connector("edit_version", input: ["slug": "x", "base_version": "1", "title": "Renamed"],
                          answer: #"{"title":"Renamed","url":"https://claude.ai/artifact/MADE1"}"#).artifact?.title == "Renamed")
    #expect(try connector("publish_version", answer: answer).artifact?.url == "https://claude.ai/artifact/MADE1")
    // A new artifact from a type: the type's slug is in the input, the new page's link in the answer.
    #expect(try connector("create_from_type", input: ["slug": "type-slides", "title": "Deck"],
                          answer: #"{"slug":"new","url":"https://claude.ai/artifact/MADE2"}"#).artifact
            == PublishedArtifact(url: "https://claude.ai/artifact/MADE2", title: "Deck"))
    #expect(try connector("publish_files", answer: answer, server: "plugin_kit_claude-artifacts").artifact?.url == "https://claude.ai/artifact/MADE1")
    // The answer as one JSON string, or as the object itself.
    let string = try HookFixture.event(named: "PostToolUse", tool: "mcp__claude-artifacts__publish_version",
                                       response: #"{"title":"T","url":"https://claude.ai/artifact/MADE3"}"#)
    #expect(string.artifact?.url == "https://claude.ai/artifact/MADE3")
    let object = try HookFixture.event(named: "PostToolUse", tool: "mcp__claude-artifacts__publish_version",
                                       response: ["content": [["type": "text", "text": #"{"url":"https://claude.ai/artifact/MADE4"}"#]]])
    #expect(object.artifact?.url == "https://claude.ai/artifact/MADE4")
    // Reads answer with the same url and title; they, and every other tool of the connector, publish nothing.
    let quiet = try ["get_artifact", "read_artifact", "list_artifacts", "list_files", "read_file", "copy_file", "upload_asset", "delete_artifact",
                     "db_write"].filter { try connector($0, answer: answer).artifact != nil }
    #expect(quiet.isEmpty, "\(quiet)")
    #expect(try connector("publish_files", answer: "Conflict: version 2 is live, not 1. Read https://claude.ai/artifact/MADE1 again.").artifact == nil)
    #expect(try connector("publish_files", answer: answer, server: "github").artifact == nil)
    #expect(try HookFixture.event(named: "PreToolUse", tool: "mcp__claude-artifacts__publish_files", input: ["title": "T"]).artifact == nil)
}
