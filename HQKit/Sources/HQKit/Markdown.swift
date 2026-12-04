import Foundation

/// A markdown block, from Foundation's parser (CommonMark with GitHub tables). Inline styles,
/// links and code spans stay in each block's AttributedString, which SwiftUI's Text draws.
public indirect enum MarkdownBlock: Sendable, Equatable {
    case heading(level: Int, text: AttributedString)
    case paragraph(AttributedString)
    case list(ordered: Bool, start: Int, items: [MarkdownListItem])
    case quote([MarkdownBlock])
    /// A fenced or indented block; `mermaid` is a diagram.
    case code(language: String?, text: String)
    /// The first row is the header.
    case table(alignments: [MarkdownAlignment], rows: [[AttributedString]])
    case rule
    /// A paragraph that is only an image, `![alt](url)` or `![[picture.png]]`.
    case image(url: URL, alt: String)
    /// A paragraph that is only `![[Note]]`: the note, to open.
    case embed(note: String)
    /// An Obsidian callout, `> [!note] Title`: its kind's name, its title, `-` folded or `+` foldable, its blocks.
    case callout(kind: String, title: String, fold: String, blocks: [MarkdownBlock])
}

public struct MarkdownListItem: Sendable, Equatable {
    /// A task list item: `- [ ]` is false, `- [x]` true.
    public var checked: Bool?
    public var blocks: [MarkdownBlock]
    /// Which checkbox it is, in document order: `Markdown.toggleTask(_:at:)` takes it.
    public var taskIndex: Int?
}

public enum MarkdownAlignment: Sendable, Equatable {
    case leading, center, trailing
}

public enum Markdown {
    /// The scheme of an Obsidian `[[link]]`; the rest of the URL is the note's name.
    public static let noteScheme = "hq-note"

    public static func blocks(_ text: String) -> [MarkdownBlock] {
        let source = linkNotes(text)
        guard let parsed = try? AttributedString(markdown: source, options: .init(
            allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)) else {
            return [.paragraph(AttributedString(text))]
        }
        let root = Node(kind: nil, identity: -1)
        for run in parsed.runs {
            var slice = AttributedString(parsed[run.range])
            // Obsidian shows a single line break as one, as the user writes it.
            if let inline = run.inlinePresentationIntent, inline.contains(.softBreak) || inline.contains(.lineBreak) {
                slice = AttributedString("\n")
            }
            slice.presentationIntent = nil
            var node = root
            for component in (run.presentationIntent?.components ?? []).reversed() {
                node = node.child(component)
            }
            node.text.append(slice)
        }
        var counter = 0
        return number(root.blocks, &counter)
    }

    /// Numbers the checkboxes in document order.
    private static func number(_ blocks: [MarkdownBlock], _ counter: inout Int) -> [MarkdownBlock] {
        blocks.map { block in
            switch block {
            case .list(let ordered, let start, let items):
                return .list(ordered: ordered, start: start, items: items.map { item in
                    var item = item
                    if item.checked != nil {
                        item.taskIndex = counter
                        counter += 1
                    }
                    item.blocks = number(item.blocks, &counter)
                    return item
                })
            case .quote(let inner): return .quote(number(inner, &counter))
            case .callout(let kind, let title, let fold, let inner): return .callout(kind: kind, title: title, fold: fold, blocks: number(inner, &counter))
            default: return block
            }
        }
    }

    /// A paragraph that is one image alone, or `![[Note]]`.
    static func picture(_ text: AttributedString) -> MarkdownBlock? {
        let runs = text.runs.filter { !String(text[$0.range].characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard runs.count == 1, let url = runs[0].imageURL else { return nil }
        if let name = noteName(url), !imageExtensions.contains((name as NSString).pathExtension.lowercased()) { return .embed(note: name) }
        return .image(url: url, alt: String(text[runs[0].range].characters))
    }

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "bmp"]

    /// A quote whose first line is `[!kind] Title`: a callout, the rest of its text and blocks inside.
    static func callout(_ blocks: [MarkdownBlock]) -> MarkdownBlock? {
        guard case .paragraph(let text)? = blocks.first else { return nil }
        let plain = String(text.characters)
        let first = plain.prefix { $0 != "\n" }
        guard let match = first.wholeMatch(of: /\[!(\w+)\]([+-]?)[ \t]*(.*)/) else { return nil }
        var inside: [MarkdownBlock] = []
        if first.count < plain.count {
            let rest = AttributedString(text[text.characters.index(text.startIndex, offsetBy: first.count + 1)...])
            if !String(rest.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { inside.append(picture(rest) ?? .paragraph(rest)) }
        }
        inside += blocks.dropFirst()
        return .callout(kind: String(match.1), title: String(match.3), fold: String(match.2), blocks: inside)
    }

    /// The name of the note a `hq-note:` URL points to.
    public static func noteName(_ url: URL) -> String? {
        guard url.scheme == noteScheme else { return nil }
        return String(url.absoluteString.dropFirst(noteScheme.count + 1)).removingPercentEncoding
    }

    /// The scheme of a task key in text, `T-12`; the rest of the URL is its number (T-368).
    public static let taskScheme = "hq-task"

    /// The task a `hq-task:` URL points to.
    public static func taskID(_ url: URL) -> Int? {
        guard url.scheme == taskScheme else { return nil }
        return Int(url.absoluteString.dropFirst(taskScheme.count + 1))
    }

    /// `[[Note]]` and `[[Note|label]]` become links, and so do a task key, `T-12`, and a GitHub reference, `owner/repo#43`,
    /// outside code, addresses and links.
    public static func linkNotes(_ text: String) -> String {
        guard text.contains("[[") || text.contains("T-") || text.contains(/\/[\w.-]+#\d/) else { return text }
        var fences = MarkdownSyntax.Fences()
        return text.components(separatedBy: "\n").map { line in
            if fences.isCode(line) { return line }
            // Between backticks is code: only the even parts are text.
            return line.components(separatedBy: "`").enumerated().map { index, part in
                guard index.isMultiple(of: 2) else { return part }
                let notes = part.replacing(notePattern) { match in
                    let name = String(match.1)
                    let label = match.2.map(String.init) ?? name
                    let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-._~"))) ?? name
                    return "[\(label)](\(noteScheme):\(encoded))"
                }
                // Only between links: a key in a link's words stays its words (T-520).
                let text = notes as NSString
                var linked = ""
                var from = 0
                func keys(_ range: NSRange) -> String {
                    let words = text.substring(with: range)
                    let tasks = MarkdownSyntax.taskKey.stringByReplacingMatches(in: words, range: NSRange(location: 0, length: range.length),
                                                                 withTemplate: "[T-$1](\(taskScheme):$1)")
                    return MarkdownSyntax.gitHubReference.stringByReplacingMatches(in: tasks, range: NSRange(location: 0, length: (tasks as NSString).length),
                                                                    withTemplate: "[$1/$2#$3](https://github.com/$1/$2/issues/$3)")
                }
                for link in markdownLink.matches(in: notes, range: NSRange(location: 0, length: text.length)) {
                    linked += keys(NSRange(location: from, length: link.range.location - from)) + text.substring(with: link.range)
                    from = NSMaxRange(link.range)
                }
                return linked + keys(NSRange(location: from, length: text.length - from))
            }.joined(separator: "`")
        }.joined(separator: "\n")
    }

    nonisolated(unsafe) private static let notePattern = /\[\[([^\[\]|\n]+)(?:\|([^\[\]\n]+))?\]\]/

    /// A markdown link, `[words](address)`.
    private static let markdownLink = try! NSRegularExpression(pattern: #"!?\[[^\]\n]*\]\([^)\n]*\)"#)

    /// A pattern's match in one line.
    private static func match(_ pattern: NSRegularExpression, _ line: String) -> NSTextCheckingResult? {
        pattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
    }

    // MARK: Task lists

    /// The first line with words, without its markdown marks: a heading's `#`, a list's marker, a checkbox, emphasis.
    public static func firstLine(_ source: String) -> String {
        for raw in source.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") || line.hasPrefix("---") { continue }
            line = line.replacing(/^(#{1,6}\s+|>\s*|[-*+]\s+(\[[ xX]\]\s+)?|\d+[.)]\s+(\[[ xX]\]\s+)?)/, with: "")
            line = line.replacing(/\*\*|__|`/, with: "")
            line = line.replacing(/\[([^\]]+)\]\([^)]*\)/) { String($0.1) }
            line = line.replacing(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/) { String($0.2 ?? $0.1) }
            if !line.isEmpty { return line.trimmingCharacters(in: .whitespaces) }
        }
        return ""
    }

    /// Lines of the source that are task list items, outside code, in document order: the n-th is
    /// the n-th checkbox the viewer draws.
    public static func taskLines(_ source: String) -> [Int] {
        var result: [Int] = []
        var fences = MarkdownSyntax.Fences()
        for (index, line) in source.components(separatedBy: "\n").enumerated() where !fences.isCode(line) {
            if match(MarkdownSyntax.task, line) != nil { result.append(index) }
        }
        return result
    }

    /// The source with the n-th checkbox ticked or cleared; every other byte stays. Nil when there's no such box.
    public static func toggleTask(_ source: String, at index: Int) -> String? {
        let tasks = taskLines(source)
        guard tasks.indices.contains(index) else { return nil }
        var lines = source.components(separatedBy: "\n")
        let line = lines[tasks[index]]
        guard let found = match(MarkdownSyntax.task, line), let box = Range(found.range(at: 2), in: line) else { return nil }
        lines[tasks[index]] = line.replacingCharacters(in: box, with: line[box] == " " ? "x" : " ")
        return lines.joined(separator: "\n")
    }

    /// A long description's start for the outline (T-368 item 7): its first blocks whole, up to `limit` lines; the block
    /// that crosses it is left out. When that's the first block, it's cut where it reads: a table after its first rows, code
    /// after its first lines, a list after its first whole items; a diagram stays whole. Only the end is cut, so the
    /// checkboxes keep their numbers. Also how many lines it leaves out.
    public static func preview(_ source: String, lines limit: Int) -> (text: String, hidden: Int) {
        let all = source.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        guard all.count > limit else { return (source, 0) }
        // Each block's last line: a run of lines up to a blank one, a fence whole.
        var ends: [Int] = []
        var fences = MarkdownSyntax.Fences()
        var open = false
        for (index, line) in all.enumerated() {
            if fences.isCode(line) {
                open = true
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if open { ends.append(index - 1) }
                open = false
                continue
            } else {
                open = true
            }
            if index == all.count - 1, open { ends.append(index) }
        }
        let kept: [String]
        // A cut code block gets its fence closed: a line the source doesn't count.
        var closed = 0
        if let last = ends.last(where: { $0 < limit }) {
            kept = Array(all[...last])
        } else {
            let first = all[0].trimmingCharacters(in: .whitespaces)
            if let mark = MarkdownSyntax.Fences.fence(first) {
                var fences = MarkdownSyntax.Fences()
                let close = all.indices.first { fences.line(all[$0]) == .close } ?? all.count - 1
                if first.dropFirst(mark.count).trimmingCharacters(in: .whitespaces) == "mermaid" {
                    kept = Array(all[...close])
                } else {
                    kept = Array(all[..<(limit - 1)]) + [mark]
                    closed = 1
                }
            } else if let item = all[1...limit].lastIndex(where: { match(MarkdownSyntax.listItem, $0) != nil }), match(MarkdownSyntax.listItem, all[0]) != nil {
                kept = Array(all[..<item])
            } else {
                kept = Array(all[..<limit])
            }
        }
        return (kept.joined(separator: "\n"), max(all.count - (kept.count - closed), 0))
    }
}

/// One block while the runs are gathered: its kind, identity and children, or its text.
private final class Node {
    let kind: PresentationIntent.Kind?
    let identity: Int
    var children: [Node] = []
    var text = AttributedString()

    init(kind: PresentationIntent.Kind?, identity: Int) {
        self.kind = kind
        self.identity = identity
    }

    /// Runs come in document order: a block already met is the last child.
    func child(_ intent: PresentationIntent.IntentType) -> Node {
        if let last = children.last, last.identity == intent.identity { return last }
        let node = Node(kind: intent.kind, identity: intent.identity)
        children.append(node)
        return node
    }

    var blocks: [MarkdownBlock] { children.compactMap(\.block) }

    var block: MarkdownBlock? {
        switch kind {
        case .header(let level): return .heading(level: level, text: text)
        case .orderedList, .unorderedList:
            var start = 1
            if case .listItem(let ordinal) = children.first?.kind { start = ordinal }
            return .list(ordered: kind == .orderedList, start: start, items: children.map(\.item))
        case .blockQuote: return Markdown.callout(blocks) ?? .quote(blocks)
        case .codeBlock(let language):
            var code = String(text.characters)
            if code.hasSuffix("\n") { code.removeLast() }
            return .code(language: language?.lowercased(), text: code)
        case .thematicBreak: return .rule
        case .table(let columns):
            let alignments: [MarkdownAlignment] = columns.map {
                switch $0.alignment {
                case .center: .center
                case .right: .trailing
                default: .leading
                }
            }
            let rows = children.map { row in
                var cells = Array(repeating: AttributedString(), count: alignments.count)
                for cell in row.children {
                    if case .tableCell(let column) = cell.kind, cells.indices.contains(column) { cells[column] = cell.text }
                }
                return cells
            }
            return .table(alignments: alignments, rows: rows)
        case .listItem: return item.blocks.first
        default:
            // A paragraph, or a block Foundation adds later: its text, or its children.
            return children.isEmpty ? Markdown.picture(text) ?? .paragraph(text) : blocks.first
        }
    }

    /// A list item; a leading `[ ]` or `[x]` and a space or tab makes it a task.
    var item: MarkdownListItem {
        var blocks = blocks
        var checked: Bool?
        if case .paragraph(var first) = blocks.first {
            let head = String(first.characters.prefix(4))
            if head.count == 4, ["[ ]", "[x]", "[X]"].contains(head.prefix(3)), head.last == " " || head.last == "\t" {
                checked = head.prefix(3) != "[ ]"
                first.removeSubrange(first.startIndex..<first.index(first.startIndex, offsetByCharacters: 4))
                blocks[0] = .paragraph(first)
            }
        }
        return MarkdownListItem(checked: checked, blocks: blocks)
    }
}
