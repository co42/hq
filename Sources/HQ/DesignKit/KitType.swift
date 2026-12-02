import AppKit
import SwiftUI

/// Type roles (DESIGN.md §12). The system font with macOS text styles.
enum KitType {
    /// Rows, cards, subtasks: Body 13.
    case title
    /// Top-level tasks, card names: Body 13 semibold.
    case titleStrong
    /// Unread card names: Body 13 bold.
    case titleBold
    /// Second lines, chips, tags: Subheadline 11.
    case secondary
    /// Durations, counts, dates: Subheadline 11 with monospaced digits.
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
    /// The page's title, the day: Title 1 22 bold, and its date beside it, regular (T-963).
    case day, dayLight
    /// A count of what waits on the user, on the section bar: Subheadline 11 bold with monospaced digits.
    case count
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
    /// A top-level task, heading its story: Title 3 15 bold.
    case storyTitle

    /// The role's text style, weight and design; its size is the style's times View › Zoom.
    private var parts: (style: NSFont.TextStyle, weight: Font.Weight, design: Font.Design) {
        switch self {
        case .title, .body: (.body, .regular, .default)
        case .titleStrong: (.body, .semibold, .default)
        case .titleBold, .header, .heading3: (.body, .bold, .default)
        case .heading4: (.body, .semibold, .default)
        case .heading5: (.callout, .semibold, .default)
        case .secondary, .meta: (.subheadline, .regular, .default)
        case .key: (.subheadline, .regular, .monospaced)
        case .code: (.callout, .regular, .monospaced)
        case .editor: (.body, .regular, .monospaced)
        case .callout: (.callout, .regular, .default)
        case .section, .heading2: (.title3, .semibold, .default)
        case .sectionTitle: (.title2, .bold, .default)
        case .day: (.title1, .bold, .default)
        case .dayLight: (.title1, .regular, .default)
        case .count: (.subheadline, .bold, .default)
        case .groupLabel: (.subheadline, .semibold, .default)
        case .field: (.title2, .regular, .default)
        case .pageTitle: (.title1, .semibold, .default)
        case .heading1: (.title2, .semibold, .default)
        case .tableHeader: (.callout, .semibold, .default)
        case .tableHeaderCode: (.callout, .semibold, .monospaced)
        case .storyTitle: (.title3, .bold, .default)
        }
    }

    /// The size a text style has at 100%, times the zoom.
    static func size(_ style: NSFont.TextStyle) -> CGFloat {
        if let size = sizes[style] { return size }
        let size = NSFont.preferredFont(forTextStyle: style).pointSize * Zoom.factor
        sizes[style] = size
        return size
    }

    /// Made once per role: views ask on every update.
    var font: Font {
        if let font = Self.swiftFonts[self] { return font }
        let parts = parts
        let plain = Font.system(size: Self.size(parts.style), weight: parts.weight, design: parts.design)
        let font = self == .meta || self == .count ? plain.monospacedDigit() : plain
        Self.swiftFonts[self] = font
        return font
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
    private static var sizes: [NSFont.TextStyle: CGFloat] = [:]

    /// The zoom changed: fonts are made again at the new size.
    static func resetFonts() {
        fonts = [:]
        swiftFonts = [:]
        sizes = [:]
    }

    /// The same style, weight and design as the role's SwiftUI font, so AppKit text draws as SwiftUI's.
    private func makeFont() -> NSFont {
        let parts = parts
        let size = Self.size(parts.style)
        let weight: NSFont.Weight = switch parts.weight {
        case .semibold: .semibold
        case .bold: .bold
        default: .regular
        }
        if self == .meta || self == .count { return .monospacedDigitSystemFont(ofSize: size, weight: weight) }
        return parts.design == .monospaced ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    }
}

extension View {
    func kitType(_ type: KitType) -> some View { font(type.font) }
}

extension Text {
    func kitType(_ type: KitType) -> Text { font(type.font) }
}
