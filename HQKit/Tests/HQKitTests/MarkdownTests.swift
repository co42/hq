import Foundation
import Testing
@testable import HQKit

// MARK: Checkboxes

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
            case .quote(let inner), .callout(_, _, _, let inner): walk(inner)
            default: break
            }
        }
    }
    walk(Markdown.blocks(source))
    #expect(checks == [false, true, false, true])
    #expect(Markdown.taskLines(source).count == checks.count)
}

// MARK: Preview

// The outline's start of a long description (T-368 item 7): whole blocks up to the limit, the crossing one left out.
@Test func previewKeepsShortTextWhole() {
    let text = "One.\n\nTwo."
    #expect(Markdown.preview(text, lines: 20) == (text, 0))
}

@Test func previewCutsBetweenBlocks() {
    let text = "Intro.\n\n- a\n- b\n\n| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n\nEnd."
    let (shown, hidden) = Markdown.preview(text, lines: 6)
    #expect(shown == "Intro.\n\n- a\n- b")
    #expect(hidden == 7)
}

@Test func previewKeepsALongFirstTablesFirstRows() {
    let rows = (1...30).map { "| \($0) | x |" }.joined(separator: "\n")
    let (shown, hidden) = Markdown.preview("| N | X |\n|---|---|\n" + rows, lines: 5)
    #expect(shown == "| N | X |\n|---|---|\n| 1 | x |\n| 2 | x |\n| 3 | x |")
    #expect(hidden == 27)
}

@Test func previewClosesALongFirstCodeBlock() {
    let code = "```swift\n" + (1...30).map { "let a\($0) = \($0)" }.joined(separator: "\n") + "\n```"
    let (shown, hidden) = Markdown.preview(code, lines: 4)
    #expect(shown == "```swift\nlet a1 = 1\nlet a2 = 2\n```")
    #expect(hidden == 29)
}

@Test func previewKeepsWholeListItems() {
    let list = (1...10).map { "- item \($0)\n  more about \($0)" }.joined(separator: "\n")
    let (shown, _) = Markdown.preview(list, lines: 5)
    #expect(shown == "- item 1\n  more about 1\n- item 2\n  more about 2")
}

@Test func previewKeepsADiagramWhole() {
    let diagram = "```mermaid\ngraph LR\n" + (1...30).map { "  a\($0) --> b\($0)" }.joined(separator: "\n") + "\n```\n\nAfter."
    let (shown, hidden) = Markdown.preview(diagram, lines: 10)
    #expect(shown.hasPrefix("```mermaid") && shown.hasSuffix("  a30 --> b30\n```"))
    #expect(hidden == 2)
}

@Test func previewKeepsCheckboxNumbers() {
    let text = (1...30).map { "- [ ] step \($0)" }.joined(separator: "\n")
    let (shown, _) = Markdown.preview(text, lines: 10)
    #expect(Markdown.taskLines(shown) == Array(Markdown.taskLines(text).prefix(Markdown.taskLines(shown).count)))
}

// MARK: Blocks

/// Each block as a line, its kind then its plain text; what it holds indented under it.
private func outline(_ blocks: [MarkdownBlock]) -> [String] {
    blocks.flatMap { block -> [String] in
        switch block {
        case .heading(let level, let text): ["h\(level) \(String(text.characters))"]
        case .paragraph(let text): ["p \(String(text.characters))"]
        case .list(let ordered, let start, let items):
            [ordered ? "ol \(start)" : "ul"] + items.flatMap { item in outline(item.blocks).map { "  " + $0 } }
        case .quote(let inner): ["quote"] + outline(inner).map { "  " + $0 }
        case .code(let language, let text): ["code \(language ?? "-") \(text)"]
        case .table(let alignments, let rows):
            ["table \(alignments.map { "\($0)" }.joined(separator: " "))"] + rows.map { "  " + $0.map { String($0.characters) }.joined(separator: " | ") }
        case .rule: ["rule"]
        case .image(let url, let alt): ["image \(url.absoluteString) \(alt)"]
        case .embed(let note): ["embed \(note)"]
        case .callout(let kind, let title, let fold, let inner): ["callout \(kind) \(fold.isEmpty ? "=" : fold) \(title)"] + outline(inner).map { "  " + $0 }
        }
    }
}

@Test(arguments: [
    ("# Title\n\n## Sub", ["h1 Title", "h2 Sub"]),
    ("one\ntwo", ["p one\ntwo"]),
    ("a\n\n---\n\nb", ["p a", "rule", "p b"]),
    ("```Swift\nlet a = 1\n```", ["code swift let a = 1"]),
    ("```\nplain\n```", ["code - plain"]),
    ("- a\n- b", ["ul", "  p a", "  p b"]),
    ("3. three\n4. four", ["ol 3", "  p three", "  p four"]),
    ("- a\n  1. b", ["ul", "  p a", "  ol 1", "    p b"]),
    ("> one\n>\n> > two", ["quote", "  p one", "  quote", "    p two"]),
    ("| A | B | C |\n|:--|:-:|--:|\n| 1 | 2 | 3 |\n| 4 |", ["table leading center trailing", "  A | B | C", "  1 | 2 | 3", "  4 |  | "]),
    // Obsidian's callouts, an image alone and an embedded note (T-368 item 7).
    ("> [!warning]- Before the release\n> Ship after the canary.\n>\n> - one", ["callout warning - Before the release", "  p Ship after the canary.", "  ul", "    p one"]),
    ("> [!tip]\n> ![A chart](https://example.com/chart.png)", ["callout tip = ", "  image https://example.com/chart.png A chart"]),
    ("> [!note]+ Nested\n> > [!info] Inside", ["callout note + Nested", "  callout info = Inside"]),
    ("> [!not a kind] words", ["quote", "  p [!not a kind] words"]),
    ("![A chart](https://example.com/chart.png)", ["image https://example.com/chart.png A chart"]),
    ("![[diagram.png]]", ["image hq-note:diagram.png diagram.png"]),
    ("![[Retry budget plan]]", ["embed Retry budget plan"]),
    ("See ![[Retry budget plan]]", ["p See Retry budget plan"]),
    ("- ![A chart](https://example.com/chart.png)", ["ul", "  image https://example.com/chart.png A chart"]),
] as [(String, [String])])
func markdownBlocks(_ text: String, _ expected: [String]) {
    #expect(outline(Markdown.blocks(text)) == expected)
}

@Test(arguments: [
    ("\n# Retry **budget**\nMore", "Retry budget"),
    ("```\ncode\n```", "code"),
    ("- [ ] Ship [it](https://x.y) in `cli`", "Ship it in cli"),
    ("2) [x] Done", "Done"),
    ("> __Note__: see [[Plan]]", "Note: see Plan"),
    // A labeled wiki link reads as its label, as Obsidian shows it (T-1094).
    ("Next: [[T-12|the story]] and [[Plan]]", "Next: the story and Plan"),
    ("---\ntitle: T\n---", "title: T"),
    ("  \n\n", ""),
] as [(String, String)])
func markdownFirstLine(_ text: String, _ expected: String) {
    #expect(Markdown.firstLine(text) == expected)
}
