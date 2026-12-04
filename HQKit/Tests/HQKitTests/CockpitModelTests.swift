import Foundation
import Testing
@testable import HQKit

// MARK: Titles

@Test("#word in a title becomes a tag", arguments: [
    ("Fix the push #perf", "Fix the push", ["perf"]),
    ("#ux Show progress #chunks #ux", "Show progress", ["ux", "chunks"]),
    ("Merge PR #418 today", "Merge PR #418 today", []),
    ("C# notes", "C# notes", []),
    ("Plain", "Plain", []),
] as [(String, String, [String])])
func titleTags(_ text: String, _ title: String, _ tags: [String]) {
    let split = TitleTags.split(text)
    #expect(split.title == title && split.tags == tags)
}

// MARK: Markdown checkboxes

@Test func checkboxesToggleInTheSource() throws {
    let source = "Intro\r\n\n- [ ] one\n  - [x] nested\n\n```\n- [ ] in code\n```\n> - [ ] quoted\n1. [X] numbered\n- [ ]\n- [] not a box\n"
    #expect(Markdown.taskLines(source) == [2, 3, 8, 9])
    let ticked = try #require(Markdown.toggleTask(source, at: 0))
    #expect(ticked == source.replacingOccurrences(of: "- [ ] one", with: "- [x] one"))
    let cleared = try #require(Markdown.toggleTask(source, at: 3))
    #expect(cleared == source.replacingOccurrences(of: "1. [X] numbered", with: "1. [ ] numbered"))
    #expect(Markdown.toggleTask(source, at: 4) == nil)
    #expect(Markdown.toggleTask(try #require(Markdown.toggleTask(source, at: 2)), at: 2) == source)
}

@Test func checkboxesMatchTheViewer() {
    let source = "- [ ] a\n  - [x] b\n- c\n\n> - [ ] d\n\n1. [x] e\n"
    var checks: [Bool] = []
    func walk(_ blocks: [MarkdownBlock]) {
        for block in blocks {
            switch block {
            case .list(_, _, let items):
                for item in items {
                    if let checked = item.checked { checks.append(checked) }
                    walk(item.blocks)
                }
            case .quote(let inner): walk(inner)
            default: break
            }
        }
    }
    walk(Markdown.blocks(source))
    #expect(checks == [false, true, false, true])
    #expect(Markdown.taskLines(source).count == checks.count)
}
