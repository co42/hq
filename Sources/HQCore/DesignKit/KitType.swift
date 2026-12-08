import AppKit
import SwiftUI

/// Type roles (DESIGN.md §12). The system font with macOS text styles.
enum KitType: CaseIterable {
    /// Rows, cards, subtasks: Body 13.
    case title
    /// Top-level tasks, card names: Body 13 semibold.
    case titleStrong
    /// Second lines, chips, tags: Subheadline 11.
    case secondary
    /// A number alone: a duration, a count, a date ("3d", "12", "+2"): Subheadline 11 monospaced.
    case meta
    /// Keys (T-12), branches, paths: Subheadline 11 monospaced.
    case key
    /// Tool input and code: Callout 12 monospaced.
    case code
    /// Body text.
    case body
    case callout
    /// Section headers on the page: Title 3 15 semibold.
    case section
    /// A section's title beside its tile: Title 2 17 bold.
    case sectionTitle
    /// A count of what waits on the user, on the section bar: Subheadline 11 bold monospaced.
    case count
    /// A count on a tile's corner, how many PRs are stacked on one: Caption 2 10 bold monospaced.
    case badge
    /// The modal's header title: Headline 13.
    case header
    /// Labels in the modal (On it, Subtasks): Subheadline 11 semibold.
    case groupLabel
    /// Inline code in the markdown editor: Body 13 monospaced.
    case editor
    /// Quick Open's field, Title 2 17.
    case field
    /// The modal's item title, Title 1 22 semibold.
    case pageTitle
    /// Markdown headings: Title 2, Title 3, Headline; H4 Body semibold, H5 and H6 Callout semibold (T-368).
    case heading1, heading2, heading3, heading4, heading5
    /// A markdown table's header row: Callout 12 semibold.
    case tableHeader
    /// Inline code in a markdown table's header row: Callout 12 semibold monospaced.
    case tableHeaderCode
    /// A top-level task's title, on its header's first line: Title 3 15 semibold.
    case rootTitle

    /// The role's text style, weight and design; its size is the style's times View › Zoom.
    private var parts: (style: NSFont.TextStyle, weight: Font.Weight, design: Font.Design) {
        switch self {
        case .title, .body: (.body, .regular, .default)
        case .titleStrong: (.body, .semibold, .default)
        case .header, .heading3: (.body, .bold, .default)
        case .heading4: (.body, .semibold, .default)
        case .heading5: (.callout, .semibold, .default)
        case .secondary: (.subheadline, .regular, .default)
        case .key, .meta: (.subheadline, .regular, .monospaced)
        case .code: (.callout, .regular, .monospaced)
        case .editor: (.body, .regular, .monospaced)
        case .callout: (.callout, .regular, .default)
        case .section, .heading2: (.title3, .semibold, .default)
        case .sectionTitle: (.title2, .bold, .default)
        case .count: (.subheadline, .bold, .monospaced)
        case .badge: (.caption2, .bold, .monospaced)
        case .groupLabel: (.subheadline, .semibold, .default)
        case .field: (.title2, .regular, .default)
        case .pageTitle: (.title1, .semibold, .default)
        case .heading1: (.title2, .semibold, .default)
        case .tableHeader: (.callout, .semibold, .default)
        case .tableHeaderCode: (.callout, .semibold, .monospaced)
        case .rootTitle: (.title3, .semibold, .default)
        }
    }

    /// The size a text style has at 100%, times the zoom.
    static func size(_ style: NSFont.TextStyle) -> CGFloat {
        if let size = sizes[style] { return size }
        let size = NSFont.preferredFont(forTextStyle: style).pointSize * Zoom.factor
        sizes[style] = size
        return size
    }

    /// The theme's face for the role's design: nil for SF.
    private var face: TypeFaces.Face? { parts.design == .monospaced ? TypeFaces.current.mono : TypeFaces.current.text }

    /// Made once per role: views ask on every update.
    var font: Font {
        if let font = Self.swiftFonts[self] { return font }
        let parts = parts
        let size = Self.size(parts.style)
        let font = face?.font(size: size, weight: parts.weight) ?? Font.system(size: size, weight: parts.weight, design: parts.design)
        Self.swiftFonts[self] = font
        return font
    }

    /// SF's line at the role's size, which a theme's faces keep: rows, chips and headers keep their heights and baselines.
    /// Nil while every face is SF, which has it already.
    var heldLine: CGFloat? {
        guard TypeFaces.current.text != nil || TypeFaces.current.mono != nil else { return nil }
        let size = Self.size(parts.style)
        if let line = Self.lines[size] { return line }
        // SwiftUI's own line for SF at that size, measured once: no formula on its metrics matches it at every zoom.
        let probe = NSHostingView(rootView: Text("Ag").font(.system(size: size)).fixedSize()) // lint: ok measured once, never shown
        let line = probe.fittingSize.height
        Self.lines[size] = line
        return line
    }

    /// How far the face's baseline sits above SF's on the held line: its text is drawn that much lower, onto SF's. Nil for SF.
    var heldShift: CGFloat? {
        guard face != nil, let line = heldLine else { return nil }
        if let shift = Self.shifts[self] { return shift }
        let shift = Self.descent(Text("Ag").font(font).lineHeight(.exact(points: line)))
            - Self.descent(Text("Ag").font(.system(size: Self.size(parts.style), weight: parts.weight, design: parts.design)))
        Self.shifts[self] = shift
        return shift
    }

    /// How far a text's line reaches below its first baseline, as SwiftUI lays it out, unrounded.
    static func descent(_ text: some View) -> CGFloat {
        let box = BaselineBox()
        _ = NSHostingView(rootView: BaselineReader(box: box) { text }.fixedSize()).fittingSize // lint: ok measured once, never shown
        return box.descent
    }

    /// For AppKit views (the outline, Quick Open's field, the editor): made once per role, since rows ask on every draw.
    var nsFont: NSFont {
        if let font = Self.fonts[self] { return font }
        let font = makeFont()
        Self.fonts[self] = font
        return font
    }

    private static var fonts: [KitType: NSFont] = [:]
    private static var swiftFonts: [KitType: Font] = [:]
    private static var lines: [CGFloat: CGFloat] = [:]
    private static var shifts: [KitType: CGFloat] = [:]
    private static var sizes: [NSFont.TextStyle: CGFloat] = [:]

    /// The zoom or the theme changed: fonts are made again at the new size, in the new faces.
    static func resetFonts() {
        fonts = [:]
        swiftFonts = [:]
        monoFonts = [:]
        numberedTexts = [:]
        lines = [:]
        shifts = [:]
        sizes = [:]
    }

    /// The role in the mono face, for the numbers in its lines: its size and weight, so they sit on its baseline.
    var monoFont: Font {
        if let font = Self.monoFonts[self] { return font }
        let parts = parts
        let size = Self.size(parts.style)
        let font = TypeFaces.current.mono?.font(size: size, weight: parts.weight)
            ?? Font.system(size: size, weight: parts.weight, design: .monospaced)
        Self.monoFonts[self] = font
        return font
    }

    private static var monoFonts: [KitType: Font] = [:]

    /// The same style, weight and face as the role's SwiftUI font, so AppKit text draws as SwiftUI's.
    private func makeFont() -> NSFont {
        let parts = parts
        let size = Self.size(parts.style)
        if let face, let font = face.nsFont(size: size, weight: parts.weight) { return font }
        let weight: NSFont.Weight = switch parts.weight {
        case .semibold: .semibold
        case .bold: .bold
        default: .regular
        }
        return parts.design == .monospaced ? Self.mono(size, weight) : .systemFont(ofSize: size, weight: weight)
    }

    /// The mono face (DESIGN.md §12): numbers, keys and code; the theme's, or SF Mono.
    static func mono(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let swift: Font.Weight = weight == .bold ? .bold : weight == .semibold ? .semibold : .regular
        return TypeFaces.current.mono?.nsFont(size: size, weight: swift) ?? .monospacedSystemFont(ofSize: size, weight: weight)
    }

    /// The menu bar's count beside HQ's mark: the menu bar's size, which doesn't zoom.
    static var menuBarCount: NSFont { mono(NSFont.systemFontSize, .semibold) }

    /// A number in a line: a key or a PR's number (T-12, #418), a count (+3, 12), a time (44m, <1m, 12mo, 9:00), a size
    /// (442k, 60%). One that's part of a word (co42, v23-mono, 2fa) isn't.
    static let number = try! NSRegularExpression(pattern: #"(?:(?<![\p{L}\p{N}_])(?:T-|[+<])|#|(?<![\p{L}\p{N}_.\-]))\d+(?:[.,:]\d+)*(?:mo|[mhdwyk%])?(?![\p{L}\p{N}_\-])"#)

    /// The numbers in `string`, as `number` finds them.
    static func numbers(in string: String) -> [Range<String.Index>] {
        number.matches(in: string, range: NSRange(string.startIndex..., in: string)).compactMap { Range($0.range, in: string) }
    }

    /// `string` in this role, its numbers in the mono face; made once per text, since rows ask on every update.
    func numbered(_ string: String) -> AttributedString {
        let key = "\(self) \(string)"
        if let text = Self.numberedTexts[key] { return text }
        var text = AttributedString(string)
        if let line = heldLine { text.lineHeight = .exact(points: line) }
        if parts.design != .monospaced {
            for range in Self.numbers(in: string) {
                guard let lower = AttributedString.Index(range.lowerBound, within: text),
                      let upper = AttributedString.Index(range.upperBound, within: text) else { continue }
                text[lower..<upper].font = monoFont
            }
        }
        if Self.numberedTexts.count >= 2000 { Self.numberedTexts.removeAll() }
        Self.numberedTexts[key] = text
        return text
    }

    private static var numberedTexts: [String: AttributedString] = [:]
}

extension View {
    /// The role's font, on SF's line and baseline in a theme's faces.
    func kitType(_ type: KitType) -> some View {
        font(type.font).lineHeight(type.heldLine.map { .exact(points: $0) }).heldBaseline(type.heldShift)
    }

    /// Text in a face whose baseline sits `shift` above SF's on the same line: drawn that much lower, onto SF's, and its
    /// baseline guides where SF's are, so what aligns on it lands as with SF.
    @ViewBuilder func heldBaseline(_ shift: CGFloat?) -> some View {
        if let shift, shift != 0 {
            offset(y: shift) // grid: ok onto SF's baseline, a fraction of a line
                .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + shift }
                .alignmentGuide(.lastTextBaseline) { $0[.lastTextBaseline] + shift }
        } else {
            self
        }
    }
}

extension Text {
    /// Text HQ writes, in `type`, its numbers in the mono face (DESIGN.md §12): "registry #418", "Working · 44m",
    /// "3 of 12". Never localized: a PR's number or a key keeps its digits whole in every locale.
    init(numbers string: String, in type: KitType) {
        self = Text(type.numbered(string)).font(type.font)
    }
}


/// What `BaselineReader` read.
private nonisolated final class BaselineBox: @unchecked Sendable {
    var descent: CGFloat = 0
}

/// Reads its one subview's first baseline as SwiftUI places it.
private struct BaselineReader: Layout {
    let box: BaselineBox

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let dimensions = text.dimensions(in: .unspecified)
        box.descent = dimensions.height - dimensions[VerticalAlignment.firstTextBaseline]
        return CGSize(width: dimensions.width, height: dimensions.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .unspecified)
    }
}
