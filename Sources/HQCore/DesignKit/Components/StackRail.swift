import SwiftUI

/// The line that joins a stack's kind tiles (DESIGN.md §6): a link in each gap between two tiles, clear of both, centered
/// on its leading edge. A stack cut short runs on to its last row's bottom edge.
struct StackRail: View {
    let rows: Int
    let rowHeight: CGFloat
    var continues = false

    var body: some View {
        let gap = Metric.stackRailGap, clear = Metric.kindTile + 2 * gap
        VStack(spacing: clear) {
            ForEach(1..<max(rows, 1), id: \.self) { _ in link(rowHeight - clear) }
            if continues { link((rowHeight - clear) / 2) }
        }
        .padding(.top, (rowHeight + clear) / 2)
        .padding(.leading, -Metric.stackRail / 2)
        .allowsHitTesting(false)
    }

    private func link(_ height: CGFloat) -> some View {
        Capsule().fill(Ink.stackRail.color).frame(width: Metric.stackRail, height: height)
    }
}

/// A stack's base's kind tile, its toggle (DESIGN.md §6): how many PRs are stacked on it on its corner, ringed as a face's
/// badge. Folded, the quiet tile and a sheet's edge under it; open, the tile and its count on the gray of a control that
/// is on. A click opens the stack in place or folds it.
struct StackTile: View {
    let icon: KitIcon
    /// A merged base keeps its violet.
    let tint: Color?
    let stacked: Int
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            KindTile(icon: icon, tint: tint, on: open)
                .background(alignment: .bottom) { if !open { sheet } }
                .overlay(alignment: .topTrailing) { count }
        }
        .buttonStyle(PlateButtonStyle(shape: .rounded(Radius.chip + Metric.plateOutset), outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset)))
        .help(open ? "Fold the stack into its base's row (←)" : "Show the \(stacked) pull request\(stacked == 1 ? "" : "s") stacked on it (→)")
    }

    /// The edge of the next sheet down, under the folded tile.
    private var sheet: some View {
        UnevenRoundedRectangle(bottomLeadingRadius: Metric.stackRail, bottomTrailingRadius: Metric.stackRail, style: .continuous)
            .fill(Ink.sectionTile)
            .frame(width: Metric.kindTile - 2 * Metric.stackRailGap, height: Metric.stackRail)
            .alignmentGuide(.bottom) { $0[.bottom] - Metric.stackRail }
    }

    private var count: some View {
        Text(verbatim: "\(stacked)")
            .kitType(.badge)
            .foregroundStyle(open ? AnyShapeStyle(Ink.onText) : AnyShapeStyle(.primary))
            .padding(.horizontal, Space.xs / 2)
            .frame(minWidth: Metric.stackCount, minHeight: Metric.stackCount)
            .background(Capsule().fill(open ? Ink.on : Ink.stackCount))
            .padding(Metric.badgeRing * 0.75)
            .background(Ink.card, in: Capsule())
            // Its middle inside the tile's corner, clear of the title beside.
            .alignmentGuide(.trailing) { $0.width / 2 + Space.xs }
            .alignmentGuide(.top) { $0.height / 2 - Space.xs }
    }
}
