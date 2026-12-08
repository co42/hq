import SwiftUI

/// A group's label line in a card (DESIGN.md §6): its color, its name in capitals and its count, a hairline to the card's edge.
struct GroupLabel: View {
    let title: String
    let count: Int
    let color: Color
    /// Names its anchor for the UI test: `group:<name>`.
    let name: String

    var body: some View {
        HStack(spacing: Space.sm) {
            Circle().fill(color).frame(width: Metric.labelDot, height: Metric.labelDot)
            Text(title.uppercased()).kitType(.groupLabel).foregroundStyle(.secondary)
            Text(verbatim: "\(count)").kitType(.meta).foregroundStyle(.secondary)
            Ink.rowRule.color.frame(height: Metric.tableRule)
        }
        .frame(height: Metric.prGroupLabel)
        .padding(.horizontal, Space.md)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.xs)
        .uiTestAnchor("group:\(name)")
    }
}

/// A card's foot line (T-961): what isn't for now folds into it, side by side, after a hairline under the rows.
struct FootLine<Content: View>: View {
    /// A hairline above it, under the rows.
    let rule: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            if rule { Ink.rowRule.color.frame(height: Metric.tableRule).padding(.horizontal, Space.md).padding(.top, Space.xs) }
            HStack(spacing: Space.lg) {
                content
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.md)
            .frame(minHeight: Metric.boxRow)
        }
    }
}

/// One fold of a card's foot line (T-961): "2 drafts · Show", its group shown above the line once open, then Hide.
struct FootFold: View {
    let words: String
    let open: Bool
    /// Names its anchors for the UI test: `fold:<name>`, `card:<name>-line`.
    let name: String
    let help: String
    let hide: String
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(words).kitType(.callout).foregroundStyle(.secondary).lineLimit(1)
            Button(open ? "Hide" : "Show", action: toggle)
                .buttonStyle(PlateButtonStyle(shape: .capsule, outset: CGSize(width: Space.sm, height: Metric.lineGap)))
                .kitType(.callout)
                .help(open ? hide : help)
                .uiTestAnchor("fold:\(name)")
        }
        .uiTestAnchor("card:\(name)-line")
    }
}
