import AppKit
import SwiftUI

/// Find in a note's rendered text (T-922): its headings, paragraphs, list items, quotes, code and table cells, every match
/// marked as a web page's are, the one shown apart and scrolled to.
@MainActor @Observable
final class MarkdownFind: PageSearcher {
    /// The words marked; empty while the bar is closed.
    private(set) var marked = ""
    /// The match shown.
    private(set) var current: Match?
    /// Bumped each time a match is shown: the page scrolls to it.
    private(set) var moves = 0
    @ObservationIgnored var changed: () -> Void = {}
    /// The note's blocks as they show, and the title shown above them when the text has none.
    @ObservationIgnored var blocks: () -> [ViewerBlock] = { [] }
    @ObservationIgnored var title: () -> String? = { nil }
    @ObservationIgnored private var matches: [Match] = []
    @ObservationIgnored private var position = -1

    /// A match: the text it's in (`unit`), which one there, the view that scrolls to it and how far down that view.
    struct Match: Equatable {
        let unit: String
        let occurrence: Int
        let target: String
        let fraction: CGFloat
    }

    /// The text that shows above a note's blocks when it has no `# Title`.
    static let titleUnit = "title"

    func run(_ op: FindOp, query: String) async -> (index: Int, count: Int) {
        switch op {
        case .clear:
            marked = ""
            matches = []
            position = -1
        case .search:
            matches = Self.matches(of: query, in: Self.units(blocks(), title: title()))
            marked = query
            position = matches.isEmpty ? -1 : 0
        case .move(let step):
            guard !matches.isEmpty else { return (0, 0) }
            position = (position + step + matches.count) % matches.count
        }
        current = position >= 0 ? matches[position] : nil
        moves += 1
        return (position + 1, matches.count)
    }

    func focusPage() {}

    func marks() async -> (all: Int, current: Int) {
        (marked.isEmpty ? 0 : matches.count, current == nil ? 0 : 1)
    }

    /// `text` with this find's matches in `unit` marked, the one shown apart.
    func mark(_ text: AttributedString, unit: String) -> AttributedString {
        guard !marked.isEmpty else { return text }
        let plain = String(text.characters)
        var result = text
        for (range, shown) in found(in: plain, unit: unit) {
            let start = result.characters.index(result.startIndex, offsetBy: plain.distance(from: plain.startIndex, to: range.lowerBound))
            let end = result.characters.index(start, offsetBy: plain.distance(from: range.lowerBound, to: range.upperBound))
            result[start..<end].backgroundColor = shown ? Ink.findCurrent.color : Ink.findMatch.color
            if shown {
                result[start..<end].foregroundColor = Ink.findCurrentText.color
            } else {
                result[start..<end].swiftUI.underlineStyle = Text.LineStyle(pattern: .solid, color: Ink.findEdge.color)
            }
        }
        return result
    }

    /// The same for a table cell's text.
    func mark(_ text: NSAttributedString, unit: String) -> NSAttributedString {
        guard !marked.isEmpty else { return text }
        let plain = text.string
        let spans = found(in: plain, unit: unit)
        guard !spans.isEmpty else { return text }
        let result = NSMutableAttributedString(attributedString: text)
        for (range, shown) in spans {
            let span = NSRange(range, in: plain)
            result.addAttribute(.backgroundColor, value: shown ? Ink.findCurrent.ns : Ink.findMatch.ns, range: span)
            if shown {
                result.addAttribute(.foregroundColor, value: Ink.findCurrentText.ns, range: span)
            } else {
                result.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Ink.findEdge.ns], range: span)
            }
        }
        return result
    }

    /// This find's matches in `plain`, a text of `unit`, each with whether it's the one shown apart.
    private func found(in plain: String, unit: String) -> [(range: Range<String.Index>, shown: Bool)] {
        FindMatches.ranges(of: marked, in: plain).enumerated().map { occurrence, range in
            (range, current?.unit == unit && current?.occurrence == occurrence)
        }
    }

    /// A text the note shows: where it is (as `MarkdownBlockView` names it), the view that scrolls to it, and where in
    /// that view it starts and how much of it it takes, from 0 to 1.
    struct Unit {
        let id: String
        let text: String
        var target: String
        var start: CGFloat = 0
        var span: CGFloat = 1
    }

    /// The note's texts in the order they show: the walk `MarkdownBlocks` draws them in.
    static func units(_ blocks: [ViewerBlock], title: String?) -> [Unit] {
        var units: [Unit] = []
        if let title { units.append(Unit(id: titleUnit, text: title, target: titleUnit)) }
        collect(blocks, path: "", into: &units)
        return units
    }

    /// The path of a block in a list of blocks at `path`.
    nonisolated static func path(_ path: String, _ index: Int) -> String { path.isEmpty ? "\(index)" : "\(path).\(index)" }

    private static func collect(_ blocks: [ViewerBlock], path: String, into units: inout [Unit]) {
        for (index, block) in blocks.enumerated() {
            let id = Self.path(path, index)
            switch block {
            case .block(.heading(_, let text)), .block(.paragraph(let text)):
                units.append(Unit(id: id, text: String(text.characters), target: id))
            case .block(.code(let language, let text)) where language != "mermaid":
                units.append(Unit(id: id, text: text, target: id))
            case .list(_, _, let items):
                for (item, entry) in items.enumerated() { collect(entry.blocks, path: Self.path(id, item), into: &units) }
            case .quote(let inside), .callout(_, _, _, let inside):
                collect(inside, path: id, into: &units)
            case .table(let layout):
                var top: CGFloat = 0
                let height = max(layout.height, 1)
                for (row, cells) in layout.cells.enumerated() {
                    let rowHeight = layout.rowHeight(row)
                    for (column, cell) in cells.enumerated() {
                        units.append(Unit(id: "\(id).\(row).\(column)", text: cell.string, target: id, start: top / height, span: rowHeight / height))
                    }
                    top += rowHeight
                }
            default:
                break
            }
        }
    }

    private static func matches(of query: String, in units: [Unit]) -> [Match] {
        var found: [Match] = []
        for unit in units where found.count < PageFind.limit {
            let length = max(unit.text.count, 1)
            for (occurrence, range) in FindMatches.ranges(of: query, in: unit.text).enumerated() where found.count < PageFind.limit {
                let along = CGFloat(unit.text.distance(from: unit.text.startIndex, to: range.lowerBound)) / CGFloat(length)
                found.append(Match(unit: unit.id, occurrence: occurrence, target: unit.target, fraction: unit.start + unit.span * along))
            }
        }
        return found
    }
}

/// Scrolls the page to a rect of its content; the one a page makes stays the same for its views.
struct PageReveal: Equatable {
    let scroll: (CGRect) -> Void

    static func == (_: PageReveal, _: PageReveal) -> Bool { true }
}

extension EnvironmentValues {
    /// The find in the note a markdown view draws, to mark its matches.
    @Entry var markdownFind: MarkdownFind?
    /// Scrolls the page to a rect of its content (`.modalPage`) when it isn't in view.
    @Entry var revealInPage: PageReveal?
}

extension View {
    /// The view that holds the text `target` names: when the match shown is in it, the page scrolls to the match.
    func findTarget(_ target: String) -> some View {
        modifier(FindTarget(target: target))
    }
}

private struct FindTarget: ViewModifier {
    let target: String
    @Environment(\.markdownFind) private var find

    func body(content: Content) -> some View {
        content.background {
            if let find, let match = find.current, match.target == target { Reveal(find: find, match: match) }
        }
    }
}

/// Behind the view that holds the match shown: scrolls the page to it each time it is shown.
private struct Reveal: View {
    let find: MarkdownFind
    let match: MarkdownFind.Match
    @Environment(\.revealInPage) private var reveal
    @State private var frame: CGRect = .zero

    var body: some View {
        Color.clear
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .modalPage) } action: { frame = $0 }
            .onChange(of: find.moves, initial: true) {
                // After the layout that marked it.
                Task { @MainActor in
                    let line = MarkdownStyle.lineHeight(.body)
                    let y = frame.minY + match.fraction * frame.height
                    reveal?.scroll(CGRect(x: frame.minX, y: y - line / 2, width: frame.width, height: line * 2))
                }
            }
            .uiTestAnchor("find-current")
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// A modal page's scrolled content, from its top.
    nonisolated static var modalPage: NamedCoordinateSpace { .named("modal-page") }
}
