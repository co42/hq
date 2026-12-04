import AppKit
import HQKit
import SwiftUI

/// How the editor draws markdown: the viewer's fonts and sizes, a blank line as tall as the viewer's gap between blocks,
/// the marks dimmed, mono only in code.
@MainActor
enum MarkdownStyle {
    static var body: NSFont { KitType.body.nsFont }
    /// Code blocks, as the viewer's.
    static var code: NSFont { KitType.code.nsFont }
    /// Inline code, at the text's size.
    static var inlineCode: NSFont { KitType.editor.nsFont }

    static func headingType(_ level: Int) -> KitType {
        switch level {
        case 1: .heading1
        case 2: .heading2
        case 3: .heading3
        case 4: .heading4
        default: .heading5
        }
    }
    static func heading(_ level: Int) -> NSFont { headingType(level).nsFont }

    /// The viewer's line height for a type: SwiftUI's own, measured once per size (TextKit's differs at some sizes).
    static func lineHeight(_ type: KitType) -> CGFloat {
        let key = "\(type) \(type.nsFont.pointSize)"
        if let height = lineHeights[key] { return height }
        let lines = 10
        let probe = NSHostingView(rootView: Text(Array(repeating: "Ag", count: lines).joined(separator: "\n")).kitType(type).fixedSize()) // lint: ok measured once, never shown
        let height = probe.fittingSize.height / CGFloat(lines)
        lineHeights[key] = height
        return height
    }
    private static var lineHeights: [String: CGFloat] = [:]

    /// A line exactly `height` tall, `before` below the one above; wrapped lines start at `indent`.
    /// `spacing` goes below each of its lines but the text's last, as the viewer's between a paragraph's lines.
    nonisolated static func line(_ height: CGFloat, before: CGFloat = 0, indent: CGFloat = 0, spacing: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        style.lineSpacing = spacing
        style.paragraphSpacingBefore = before
        style.headIndent = indent
        style.lineBreakStrategy = .standard
        return style
    }

    static var paragraph: NSParagraphStyle { line(lineHeight(.body)) }

    static var base: [NSAttributedString.Key: Any] { [.font: body, .foregroundColor: Ink.textNS, .paragraphStyle: paragraph] }

    /// What a source line is, for the room the viewer gives it.
    private enum Kind: Equatable {
        case blank, text, itemText, heading(Int), title, item, quote, quoteBlank, fenceOpen, fenceClose, code, rule
    }

    /// A paragraph's line, drawn with the viewer's line spacing.
    private static func spaced(_ kind: Kind?) -> Bool { [.text, .itemText, .item, .quote].contains(kind) }

    /// Each line as tall as the viewer draws it and as far below the line above: 16 pt between blocks (their first blank
    /// line; any other blank line is a whole line, T-550), 6 pt between list items, 2 pt between a paragraph's lines
    /// (T-529), a heading's room above, a code box's padding taken from the space around its fences. Only what the marks add (their own lines, longer lines) moves the text. With `title`, a first line
    /// `# Title` is the note's title, 12 pt more below it (T-470); its range comes back.
    @discardableResult
    private static func space(_ storage: NSTextStorage, title: Bool = false) -> NSRange? {
        var titleLine: NSRange?
        let text = storage.string as NSString
        let body = lineHeight(.body), code = lineHeight(.code)
        var inFence = false
        var previous: Kind?
        var blanks: [NSRange] = []
        // A list item whose marker differs from the last one at its indent (`-` then `1.`) starts a new list: a block's gap.
        var markers: [Int: String] = [:]
        var newList = false
        func gap(_ kind: Kind) -> CGFloat {
            guard let previous else {
                if case .heading(let level) = kind, level <= 2 { return Space.xs }
                return 0
            }
            var gap: CGFloat
            switch kind {
            case .code, .fenceClose, .quoteBlank: return 0
            case .heading(let level): gap = Metric.markdownBlock + (level <= 2 ? Space.xs : 0)
            case .item, .itemText: gap = [.item, .itemText].contains(previous) && !newList ? Metric.markdownItem : Metric.markdownBlock
            case .text where blanks.isEmpty && [.text, .quote].contains(previous): return 0
            case .quote where [.quote, .quoteBlank].contains(previous) && blanks.isEmpty: return 0
            default: gap = Metric.markdownBlock
            }
            if kind == .itemText && blanks.isEmpty { return 0 }
            if previous == .fenceClose { gap += Space.sm - code }
            if kind == .fenceOpen { gap += Space.sm - code }
            if previous == .title { gap += Space.md }
            // A paragraph's line spacing already sits below its last line.
            if spaced(previous) { gap -= Metric.markdownLine }
            return max(gap, 0)
        }
        func width(_ prefix: String) -> CGFloat { (prefix as NSString).size(withAttributes: [.font: MarkdownStyle.body]).width }
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byLines) { line, _, enclosing, _ in
            let line = line ?? ""
            let whole = NSRange(location: 0, length: (line as NSString).length)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            var kind: Kind
            var indent: CGFloat = 0
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                kind = inFence ? .fenceClose : .fenceOpen
                inFence.toggle()
            } else if inFence {
                kind = .code
            } else if trimmed.isEmpty {
                blanks.append(enclosing)
                return
            } else if let marks = headingLine.firstMatch(in: line, range: whole) {
                let level = (line as NSString).substring(with: marks.range(at: 1)).prefix { $0 == "#" }.count
                kind = title && previous == nil && level == 1 ? .title : .heading(level)
                if kind == .title { titleLine = enclosing }
            } else if rule.firstMatch(in: line, range: whole) != nil {
                kind = .rule
            } else if let marker = item.firstMatch(in: line, range: whole) {
                kind = .item
                indent = width((line as NSString).substring(to: NSMaxRange(marker.range)))
                let depth = marker.range(at: 1).length
                let sign = marker.range(at: 2).location != NSNotFound ? (line as NSString).substring(with: marker.range(at: 2))
                    : (line as NSString).substring(with: marker.range(at: 4))
                newList = markers[depth].map { $0 != sign } ?? false
                markers[depth] = sign
                markers = markers.filter { $0.key <= depth }
            } else if let marker = quote.firstMatch(in: line, range: whole) {
                kind = marker.range(at: 2).length == 0 ? .quoteBlank : .quote
                indent = width((line as NSString).substring(to: NSMaxRange(marker.range(at: 1))))
            } else if let previous, [.item, .itemText].contains(previous), blanks.isEmpty || line.hasPrefix("  ") {
                kind = .itemText
            } else if previous == .quote, blanks.isEmpty {
                kind = .quote
            } else {
                kind = .text
            }
            if kind != .item, kind != .itemText { markers = [:]; newList = false }
            let space = gap(kind)
            newList = false
            // The first blank line between blocks is their gap, every other one a whole line: each shows and takes the caret.
            // NSParagraphStyle reads 0 as no limit: a blank line is a point tall at least.
            for (index, blank) in blanks.enumerated() {
                let height = index == 0 && previous != nil ? max(space, 1) : body
                storage.addAttribute(.paragraphStyle, value: MarkdownStyle.line(height), range: blank)
            }
            let leading = previous == nil && !blanks.isEmpty
            let height: CGFloat = switch kind {
            case .heading(let level): lineHeight(headingType(level))
            case .title: lineHeight(.pageTitle)
            case .fenceOpen, .fenceClose, .code: code
            case .quoteBlank: Metric.markdownBlock - Metric.markdownLine
            default: body
            }
            // TextKit gives the first line no room above: it goes into the line.
            let first = previous == nil && blanks.isEmpty
            storage.addAttribute(.paragraphStyle, value: MarkdownStyle.line(height + (first ? space : 0), before: (blanks.isEmpty && !first) || leading ? space : 0,
                                                                            indent: indent, spacing: spaced(kind) ? Metric.markdownLine : 0),
                                 range: enclosing)
            blanks = []
            previous = kind
        }
        for blank in blanks { storage.addAttribute(.paragraphStyle, value: MarkdownStyle.line(body), range: blank) }
        return titleLine
    }

    private static func pattern(_ text: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: text, options: [.anchorsMatchLines])
    }

    static let headingLine = pattern(#"^(#{1,6}[ \t]+)(.*)$"#)
    /// A list item's marker, its checkbox included: indent, marker, spaces, `[ ]`.
    static let item = pattern(#"^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)
    static let checkbox = pattern(#"^[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+(\[[ xX]\])"#)
    static let doneItem = pattern(#"^[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+\[[xX]\][ \t]+(.*)$"#)
    static let quote = pattern(#"^([ \t]*>[ \t]?)(.*)$"#)
    static let rule = pattern(#"^[ \t]*(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$"#)
    static let inlineCodeSpan = pattern(#"(`)([^`\n]+)(`)"#)
    static let strong = pattern(#"(\*\*|__)(?=\S)([^\n]*?\S)\1"#)
    static let emphasis = pattern(#"(?<![*_\w])([*_])(?=[^\s*_])([^\n*_]*?[^\s*_])\1(?![*_\w])"#)
    static let link = pattern(#"(\[)([^\]\n]+)(\]\([^)\s]*\))"#)
    static let wiki = pattern(#"(\[\[)([^\]\n]+)(\]\])"#)
    static let highlight = pattern(#"(==)(?=\S)([^\n=]*?\S)(==)"#)
    static let taskKey = pattern(#"(?<![\w\[/#:.=-])T-\d+\b(?![\]\w-])"#)
    static let gitHubReference = Markdown.gitHubReference
    static let address = pattern(#"(?<![(<\w])https?://[^\s)>\]]+"#)

    /// Styles the whole text again: cheap enough on every keystroke for any note HQ keeps (a self-test times it). With
    /// `title`, a note's: a first line `# Title` in Title 1, as the viewer draws it.
    static func apply(to storage: NSTextStorage, title: Bool = false) {
        let text = storage.string as NSString
        let all = NSRange(location: 0, length: text.length)
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(base, range: all)
        guard text.length > 0 else { return }
        // Fenced code first: nothing else styles it.
        var fenced = IndexSet()
        var fence: Int?
        text.enumerateSubstrings(in: all, options: .byLines) { line, range, enclosing, _ in
            let trimmed = (line ?? "").trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                storage.addAttributes([.font: code, .foregroundColor: Ink.syntaxQuietNS], range: range)
                if let start = fence {
                    fenced.insert(integersIn: start..<NSMaxRange(enclosing))
                    fence = nil
                } else {
                    fence = enclosing.location
                }
            } else if fence != nil {
                storage.addAttributes([.font: code, .foregroundColor: Ink.syntaxCodeNS], range: range)
            }
        }
        if let start = fence { fenced.insert(integersIn: start..<text.length) }
        let titleLine = space(storage, title: title)
        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            regex.enumerateMatches(in: storage.string, range: all) { match, _, _ in
                guard let match, !fenced.intersects(integersIn: match.range.location..<max(NSMaxRange(match.range), match.range.location + 1)) else { return }
                body(match)
            }
        }
        func quiet(_ range: NSRange) { if range.location != NSNotFound { storage.addAttribute(.foregroundColor, value: Ink.syntaxQuietNS, range: range) } }
        func trait(_ trait: NSFontTraitMask, _ range: NSRange) {
            storage.enumerateAttribute(.font, in: range) { value, run, _ in
                guard let font = value as? NSFont else { return }
                storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: run)
            }
        }
        each(headingLine) { match in
            let marks = match.range(at: 1)
            let level = text.substring(with: marks).prefix { $0 == "#" }.count
            let line = text.paragraphRange(for: match.range)
            storage.addAttribute(.font, value: line == titleLine ? KitType.pageTitle.nsFont : heading(level), range: line)
            if level >= 5 { storage.addAttribute(.foregroundColor, value: Ink.secondaryTextNS, range: line) }
            quiet(marks)
        }
        each(item) { match in
            let marker = NSRange(location: match.range(at: 1).location + match.range(at: 1).length,
                                 length: NSMaxRange(match.range) - NSMaxRange(match.range(at: 1)))
            storage.addAttribute(.foregroundColor, value: Ink.secondaryTextNS, range: marker)
        }
        each(doneItem) { match in storage.addAttribute(.foregroundColor, value: Ink.secondaryTextNS, range: match.range(at: 1)) }
        each(quote) { match in
            quiet(match.range(at: 1))
            storage.addAttribute(.foregroundColor, value: Ink.secondaryTextNS, range: match.range(at: 2))
        }
        each(rule) { match in quiet(match.range) }
        each(strong) { match in
            trait(.boldFontMask, match.range(at: 2))
            quiet(NSRange(location: match.range.location, length: match.range(at: 1).length))
            quiet(NSRange(location: NSMaxRange(match.range) - match.range(at: 1).length, length: match.range(at: 1).length))
        }
        each(emphasis) { match in
            trait(.italicFontMask, match.range(at: 2))
            quiet(match.range(at: 1))
            quiet(NSRange(location: NSMaxRange(match.range) - 1, length: 1))
        }
        each(link) { match in
            storage.addAttribute(.foregroundColor, value: Ink.syntaxLinkNS, range: match.range(at: 2))
            quiet(match.range(at: 1))
            quiet(match.range(at: 3))
        }
        each(wiki) { match in
            storage.addAttribute(.foregroundColor, value: Ink.syntaxLinkNS, range: match.range(at: 2))
            quiet(match.range(at: 1))
            quiet(match.range(at: 3))
        }
        each(address) { match in storage.addAttribute(.foregroundColor, value: Ink.syntaxLinkNS, range: match.range) }
        each(taskKey) { match in storage.addAttribute(.foregroundColor, value: Ink.syntaxLinkNS, range: match.range) }
        each(gitHubReference) { match in storage.addAttribute(.foregroundColor, value: Ink.syntaxLinkNS, range: match.range) }
        each(highlight) { match in
            storage.addAttribute(.backgroundColor, value: Ink.highlightNS, range: match.range(at: 2))
            quiet(match.range(at: 1))
            quiet(match.range(at: 3))
        }
        // Inline code last: what's inside it is code, whatever it looks like.
        each(inlineCodeSpan) { match in
            storage.addAttributes([.font: inlineCode, .foregroundColor: Ink.syntaxCodeNS], range: match.range)
            quiet(match.range(at: 1))
            quiet(match.range(at: 3))
        }
    }

    /// The line at a location is inside a code fence.
    static func inFence(_ text: NSString, at location: Int) -> Bool {
        var inside = false
        text.enumerateSubstrings(in: NSRange(location: 0, length: min(location, text.length)), options: .byLines) { line, _, _, _ in
            let trimmed = (line ?? "").trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inside.toggle() }
        }
        return inside
    }
}
