import Foundation
import Testing
@testable import HQKit

// The editor styles and ticks what the viewer draws: both read fences and task boxes through MarkdownSyntax.

/// The viewer's code blocks, and its checkboxes in order.
private func viewer(_ source: String) -> (code: [String], checks: Int) {
    var code: [String] = []
    var checks = 0
    func walk(_ blocks: [MarkdownBlock]) {
        for block in blocks {
            switch block {
            case .code(_, let text): code.append(text)
            case .list(_, _, let items):
                for item in items {
                    if item.checked != nil { checks += 1 }
                    walk(item.blocks)
                }
            case .quote(let inner), .callout(_, _, _, let inner): walk(inner)
            default: break
            }
        }
    }
    walk(Markdown.blocks(source))
    return (code, checks)
}

/// The lines the editor reads as a code block's insides, one block per string.
private func editorCode(_ source: String) -> [String] {
    var blocks: [[String]] = []
    let text = source as NSString
    for (contents, _, part) in MarkdownSyntax.fenceLines(text) {
        switch part {
        case .open: blocks.append([])
        case .code: blocks[blocks.count - 1].append(text.substring(with: contents))
        default: break
        }
    }
    return blocks.map { $0.joined(separator: "\n") }
}

/// The lines where the editor finds a task box to tick.
private func editorTasks(_ source: String) -> [Int] {
    let text = source as NSString
    return MarkdownSyntax.fenceLines(text).enumerated().compactMap { index, line in
        MarkdownSyntax.taskBox(text, line: line.enclosing) == nil ? nil : index
    }
}

private let sources = [
    // A `~~~` line in a ``` block is code: only a ``` line closes it.
    "```\n~~~\n- [ ] in code\n```\n- [ ] after",
    "~~~\n```\n- [ ] in code\n~~~\n- [ ] after",
    // A shorter fence, or one with words after it, doesn't close.
    "````\n```\n- [ ] in code\n````\n- [ ] after",
    "```\n``` swift\n- [ ] in code\n```\n- [ ] after",
    // A quoted task is a task.
    "> - [ ] quoted\n> 1. [x] numbered",
    // A box with no words is no task.
    "- [ ]\n- [x]\n- [ ] words",
    // A tab after the box, as a space.
    "- [ ]\twords\n> - [x]\tquoted",
    "> [!todo] Next\n> - [ ] in a callout",
    "Intro\n\n- [ ] one\n  - [x] nested\n\n```swift\nlet a = 1\n- [ ] in code\n```\n\n> - [ ] quoted\n1. [X] numbered\n- [ ]\n- [] not a box",
]

@Test(arguments: sources)
func editorFencesMatchTheViewer(_ source: String) {
    #expect(editorCode(source) == viewer(source).code)
}

@Test(arguments: sources)
func editorTaskBoxesMatchTheViewer(_ source: String) {
    let tasks = editorTasks(source)
    #expect(tasks == Markdown.taskLines(source))
    #expect(tasks.count == viewer(source).checks)
}

@Test func tildesInsideBackticksStayCode() {
    let text = "```\n~~~\n- [ ] x\n```\nafter" as NSString
    #expect(MarkdownSyntax.fenceLines(text).map(\.line) == [.open, .code, .code, .close, nil])
    #expect(MarkdownSyntax.inFence(text, at: text.range(of: "- [ ] x").location))
    #expect(!MarkdownSyntax.inFence(text, at: text.range(of: "after").location))
    #expect(MarkdownSyntax.inFence("```\ncode\n" as NSString, at: 9))
}

@Test func quotedTaskHasABox() throws {
    let text = "> - [ ] x" as NSString
    let box = try #require(MarkdownSyntax.taskBox(text, line: NSRange(location: 0, length: text.length)))
    #expect(text.substring(with: box) == "[ ]")
}

@Test func bareBoxHasNone() {
    for line in ["- [ ]", "- [ ]  ", "```\n- [ ] x\n```"] {
        let text = line as NSString
        #expect(MarkdownSyntax.taskBox(text, line: text.lineRange(for: NSRange(location: text.length - 1, length: 0))) == nil)
    }
}

@Test func inlineBackticksOpenNoFence() {
    #expect(MarkdownSyntax.fenceLines("```a``` b\n- [ ] x" as NSString).map(\.line) == [nil, nil])
}

@Test func listItemGroups() throws {
    let line = "  12) [x] text"
    let match = try #require(MarkdownSyntax.listItem.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)))
    let groups = (1...6).map { match.range(at: $0).location == NSNotFound ? nil : (line as NSString).substring(with: match.range(at: $0)) }
    #expect(groups == ["  ", nil, "12", ")", " ", "[x] "])
}

@Test(arguments: [
    ("T-12 and T-3", 2), ("[T-12](x)", 0), ("/T-12", 0), ("XT-12", 0), ("T-12-a", 0),
] as [(String, Int)])
func taskKeys(_ text: String, _ count: Int) {
    #expect(MarkdownSyntax.taskKey.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) == count)
}

@Test(arguments: [("==a b==", 1), ("== a==", 0), ("==a ==", 0), ("==a== ==b==", 2), ("==a\nb==", 0)] as [(String, Int)])
func highlights(_ text: String, _ count: Int) {
    #expect(MarkdownSyntax.highlight.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) == count)
}
