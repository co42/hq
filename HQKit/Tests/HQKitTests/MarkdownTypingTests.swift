import Foundation
import Testing
@testable import HQKit

// The editor's typing rules: each case is the text before and after, `|` the caret and `‹…›` the selection.

/// The text and selection a marked string stands for.
private func parse(_ marked: String) -> (text: NSString, selection: NSRange) {
    let text = NSMutableString(string: marked)
    let caret = text.range(of: "|")
    if caret.location != NSNotFound {
        text.deleteCharacters(in: caret)
        return (text, NSRange(location: caret.location, length: 0))
    }
    let start = text.range(of: "‹").location
    text.deleteCharacters(in: NSRange(location: start, length: 1))
    let end = text.range(of: "›").location
    text.deleteCharacters(in: NSRange(location: end, length: 1))
    return (text, NSRange(location: start, length: end - start))
}

/// A text with its selection marked.
private func mark(_ text: String, _ selection: NSRange) -> String {
    let result = NSMutableString(string: text)
    if selection.length == 0 { result.insert("|", at: selection.location); return result as String }
    result.insert("›", at: NSMaxRange(selection))
    result.insert("‹", at: selection.location)
    return result as String
}

/// What an edit makes of a marked text; nil when there's none, the text unchanged when it's empty.
private func typed(_ marked: String, _ edit: (NSString, NSRange) -> MarkdownTyping.Edit?) -> String? {
    let (text, selection) = parse(marked)
    guard let edit = edit(text, selection) else { return nil }
    return edit.isEmpty ? mark(text as String, selection) : mark(edit.applied(to: text as String), edit.selection)
}

@Test(arguments: [
    ("- one|", "- one\n- |"),
    ("* one|", "* one\n* |"),
    ("  - nested|", "  - nested\n  - |"),
    ("1. one|", "1. one\n2. |"),
    ("9) nine|", "9) nine\n10) |"),
    ("- [x] done|", "- [x] done\n- [ ] |"),
    ("- [ ] half|way", "- [ ] half\n- [ ] |way"),
    ("> quoted|", "> quoted\n> |"),
    ("- one\n- |", "- one\n|"),
    ("- [ ] |", "|"),
    ("> |", "|"),
] as [(String, String)])
func returnContinuesAList(_ before: String, _ after: String) {
    #expect(typed(before) { MarkdownTyping.newline($0, selection: $1) } == after)
}

@Test(arguments: ["plain|", "-|", "- o‹n›e", "```\n- in code|", "~~~\n```\n- still code|"])
func returnElsewhereTypesALineBreak(_ before: String) {
    #expect(typed(before) { MarkdownTyping.newline($0, selection: $1) } == nil)
}

@Test(arguments: [
    ("- a\n- b|", false, "- a\n  - b|"),
    ("1. a\n2. b|", false, "1. a\n   2. b|"),
    ("- ‹a›", false, "  - ‹a›"),
    ("  - b|", true, "- b|"),
    ("\t- b|", true, "- b|"),
    ("    1. b|", true, " 1. b|"),
    ("- b|", true, "- b|"),
] as [(String, Bool, String)])
func tabNestsAListItem(_ before: String, _ out: Bool, _ after: String) {
    #expect(typed(before) { MarkdownTyping.indent($0, selection: $1, out: out) } == after)
}

@Test(arguments: ["plain|", "```\n- code|"])
func tabOffAListDoesWhatItDid(_ before: String) {
    #expect(typed(before) { MarkdownTyping.indent($0, selection: $1, out: false) } == nil)
}

@Test(arguments: [
    ("*", "A ‹word› here", "A *‹word›* here"),
    ("*", "A *‹word›* here", "A **‹word›** here"),
    ("[", "See ‹plan›", "See [‹plan›]"),
    ("[", "See [‹plan›]", "See [[‹plan›]]"),
    ("`", "Run ‹hq›", "Run `‹hq›`"),
] as [(String, String, String)])
func aMarkWrapsTheSelection(_ mark: String, _ before: String, _ after: String) {
    #expect(typed(before) { MarkdownTyping.pair(mark, $0, selection: $1) } == after)
}

@Test(arguments: [("*", "A |word"), ("a", "A ‹word›"), ("**", "A ‹word›")])
func otherTypingIsWhatYouGet(_ mark: String, _ before: String) {
    #expect(typed(before) { MarkdownTyping.pair(mark, $0, selection: $1) } == nil)
}

@Test(arguments: [
    ("**", "‹Second› line.", "**‹Second›** line."),
    ("**", "**‹Second›** line.", "‹Second› line."),
    ("_", "‹Second› line.", "_‹Second›_ line."),
    ("_", "_‹Second›_ line.", "‹Second› line."),
    ("**", "a|b", "a**|**b"),
] as [(String, String, String)])
func boldAndItalicMarkAndUnmark(_ mark: String, _ before: String, _ after: String) {
    #expect(typed(before) { MarkdownTyping.wrap(mark, $0, selection: $1) } == after)
}

@Test(arguments: [
    ("‹Second› line.", "https://example.com/plan", "[Second](https://example.com/plan)| line."),
    ("‹Second› line.", nil, "[Second](|) line."),
    ("a | b", "https://example.com/plan", "a [|](https://example.com/plan) b"),
] as [(String, String?, String)])
func commandKLinks(_ before: String, _ url: String?, _ after: String) {
    #expect(typed(before) { MarkdownTyping.link($0, selection: $1, url: url) } == after)
}

@Test func anAddressPastedOverWordsLinksThem() {
    let url = "https://example.com/plan"
    #expect(typed("See ‹the plan›.") { MarkdownTyping.pasteLink(url, $0, selection: $1) } == "See [the plan](https://example.com/plan)|.")
    #expect(typed("See ‹the\nplan›.") { MarkdownTyping.pasteLink(url, $0, selection: $1) } == nil)
    #expect(typed("See |.") { MarkdownTyping.pasteLink(url, $0, selection: $1) } == nil)
    #expect(typed("See ‹it›.") { MarkdownTyping.pasteLink(nil, $0, selection: $1) } == nil)
}

@Test(arguments: [
    ("https://example.com/plan", "https://example.com/plan"),
    ("  http://x.y/a\n", "http://x.y/a"),
    ("ftp://x.y", nil), ("two words", nil), ("plan", nil), ("", nil),
] as [(String, String?)])
func aWebAddressIsOneHttpAddress(_ copied: String, _ address: String?) {
    #expect(MarkdownTyping.webAddress(copied) == address)
}

@Test(arguments: [
    ("See [[comp|", "note comp"),
    ("See [[|", "note "),
    ("See [[a]] and T-|", "task T-"),
    ("Split (T-4|", "task T-4"),
    ("T-12|", "task T-12"),
    ("See [[a]] b|", nil),
    ("AT-1|", nil),
    ("‹T-1›", nil),
] as [(String, String?)])
func whatTheCaretCompletes(_ before: String, _ expected: String?) {
    let (text, selection) = parse(before)
    let found = MarkdownTyping.completion(text, selection: selection).map { kind, range in "\(kind) \(text.substring(with: range))" }
    #expect(found == expected)
}
