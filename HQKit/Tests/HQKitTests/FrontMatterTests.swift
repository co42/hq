import Testing
@testable import HQKit

/// A note as Obsidian, the user or HQ writes it: what it reads, its body; it comes back as it was.
struct FrontMatterCase: Sendable, CustomTestStringConvertible {
    var text: String
    var strings: [String: String] = [:]
    var lists: [String: [String]] = [:]
    var body: String

    var testDescription: String { String(text.prefix(48)).debugDescription }
}

@Test(arguments: [
    FrontMatterCase(text: "---\ntitle: Dedup layers\nstatus: todo\ntags: [registry, perf]\n---\n\n# Dedup layers\n\nText.\n",
                    strings: ["title": "Dedup layers", "status": "todo"], lists: ["tags": ["registry", "perf"]],
                    body: "\n# Dedup layers\n\nText.\n"),
    // Obsidian's forms: quotes, a comment, a block list, an inline list with a quoted comma.
    FrontMatterCase(text: "---\ntitle: \"Dedup layers: on push\"\nstatus: todo # comment\ntags:\n  - registry\n  - \"chunks\"\nlinks: [https://github.com/a/b/pull/1, 'x, y']\naliases: keep me\n---\n# Body\n\nText.",
                    strings: ["title": "Dedup layers: on push", "status": "todo", "aliases": "keep me"],
                    lists: ["tags": ["registry", "chunks"], "links": ["https://github.com/a/b/pull/1", "x, y"]], body: "# Body\n\nText."),
    FrontMatterCase(text: "---\ntitle: \"Dedup: on push\" # renamed\naliases:\n  - one\n\n  - two\ncreated: 2026-11-03\n---\nBody\n",
                    strings: ["title": "Dedup: on push", "created": "2026-11-03"], lists: ["aliases": ["one", "two"]], body: "Body\n"),
    // A quoted value with a comment after it, a quoted list item with one, a quote in single quotes.
    FrontMatterCase(text: "---\ntitle: \"Dedup: on push\" # renamed\nwho: 'it''s me'\naliases:\n  - \"a: b\" # note\n---\n",
                    strings: ["title": "Dedup: on push", "who": "it's me"], lists: ["aliases": ["a: b"]], body: ""),
    // ` #` inside a quoted item of an inline list.
    FrontMatterCase(text: "---\ntags: [\"a #b\", c] # a comment\n---\n", lists: ["tags": ["a #b", "c"]], body: ""),
    // Blocks of text.
    FrontMatterCase(text: "---\nsummary: |\n  First line\n\n  Third line\nstatus: doing\n---\n\n\nTwo blank lines above.\n",
                    strings: ["summary": "First line\n\nThird line\n", "status": "doing"], body: "\n\nTwo blank lines above.\n"),
    FrontMatterCase(text: "---\nkeep: |\n  one\n  two\nstrip: |-\n  one\n\n  three\nfold: >-\n  one\n  two\n\n  three\nnext: x\n---\n",
                    strings: ["keep": "one\ntwo\n", "strip": "one\n\nthree", "fold": "one two\nthree", "next": "x"], body: ""),
    // A fence with a byte order mark or a trailing space.
    FrontMatterCase(text: "\u{FEFF}---\ntitle: T\n--- \nBody", strings: ["title": "T"], body: "Body"),
    FrontMatterCase(text: "--- \ntitle: T\n---\nBody", strings: ["title": "T"], body: "Body"),
    // YAML's other closing fence, and Windows line ends.
    FrontMatterCase(text: "---\ntitle: T\n...\nBody", strings: ["title": "T"], body: "Body"),
    FrontMatterCase(text: "---\r\ntitle: T\r\ntags: [a]\r\n---\r\nBody\r\n", strings: ["title": "T"], lists: ["tags": ["a"]], body: "Body\n"),
    // Obsidian's old comma form.
    FrontMatterCase(text: "---\ntags: a, \"b c\" # two\n---\nBody", lists: ["tags": ["a", "b c"]], body: "Body"),
    // No front matter: all body, a key in it read as nothing.
    FrontMatterCase(text: "No front matter", body: "No front matter"),
    FrontMatterCase(text: "\u{FEFF}No front matter\r\n", body: "No front matter\n"),
    FrontMatterCase(text: "tags: a, b", lists: ["tags": []], body: "tags: a, b"),
])
func frontMatterReads(_ note: FrontMatterCase) {
    let read = FrontMatter(note.text)
    let strings = note.strings.filter { read.string($0.key) != $0.value }.map { "\($0.key): \(read.string($0.key) ?? "nil")" }
    #expect(strings.isEmpty, "\(strings)")
    let lists = note.lists.filter { read.list($0.key) != $0.value }.map { "\($0.key): \(read.list($0.key))" }
    #expect(lists.isEmpty, "\(lists)")
    #expect(read.body == note.body)
    #expect(read.text == note.text)
}

@Test func frontMatterWritesOnlyItsKeys() {
    var note = FrontMatter("---\ntitle: Old\ntags:\n  - a\n  - b\naliases: keep me\n---\nBody\n")
    note.set("tags", list: ["registry", "two words"])
    note.set("title", "New: title")
    note.set("status", "doing")
    note.set("order", nil)
    #expect(note.text == "---\ntitle: \"New: title\"\ntags: [registry, two words]\naliases: keep me\nstatus: doing\n---\nBody\n")
    let again = FrontMatter(note.text)
    #expect(again.list("tags") == ["registry", "two words"])
    #expect(again.string("title") == "New: title")
    var bare = FrontMatter(lines: [], body: "Hello")
    bare.set("title", "T")
    #expect(bare.text == "---\ntitle: T\n---\nHello")
}

/// A key HQ writes changes that key alone: the note's byte order mark, fences and line ends stay its own (T-1093).
@Test func frontMatterWritesAKeyInTheNotesOwnForm() {
    var note = FrontMatter("\u{FEFF}--- \r\ntitle: T\r\n...\r\nBody\r\n\r\nMore\r\n")
    note.set("status", "doing")
    #expect(note.text == "\u{FEFF}--- \r\ntitle: T\r\nstatus: doing\r\n...\r\nBody\r\n\r\nMore\r\n")
    note.body = "New body\nTwo lines\n"
    #expect(note.text == "\u{FEFF}--- \r\ntitle: T\r\nstatus: doing\r\n...\r\nNew body\r\nTwo lines\r\n")
    var bare = FrontMatter("\u{FEFF}Hello\r\n")
    bare.set("title", "T")
    #expect(bare.text == "\u{FEFF}---\r\ntitle: T\r\n---\r\nHello\r\n")
}

@Test func frontMatterKeepsANewlineOnItsKeysLine() {
    var note = FrontMatter("---\ntitle: T\n---\nBody\n")
    note.set("blocked_reason", "Waiting on X\nsee Slack\tnow \\ \"quoted\"")
    #expect(note.lines.count == 2)
    #expect(note.lines.last == #"blocked_reason: "Waiting on X\nsee Slack\tnow \\ \"quoted\"""#)
    let again = FrontMatter(note.text)
    #expect(again.string("blocked_reason") == "Waiting on X\nsee Slack\tnow \\ \"quoted\"")
    #expect(again.string("title") == "T" && again.body == "Body\n")
}

@Test func frontMatterReplacesABlockOfTextWhole() {
    var note = FrontMatter("---\nreason: |\n  one\n\n  two\nstatus: todo\n---\n")
    note.set("reason", "new")
    #expect(note.lines == ["reason: new", "status: todo"])
}

@Test func frontMatterSetsAFlagAndSaysWhatItHas() {
    var note = FrontMatter("---\ntitle: T\naliases:\n  - pinned: no\n---\nBody\n")
    #expect(note.has("title") && note.has("aliases") && !note.has("pinned") && !note.has("tit"))
    note.set("pinned", flag: true)
    #expect(note.lines.last == "pinned: true" && note.has("pinned"))
    #expect(FrontMatter(note.text).string("pinned") == "true")
    note.set("pinned", flag: false)
    #expect(note.text == "---\ntitle: T\naliases:\n  - pinned: no\n---\nBody\n" && !note.has("pinned"))
    #expect(!FrontMatter("title: T").has("title"))
}
