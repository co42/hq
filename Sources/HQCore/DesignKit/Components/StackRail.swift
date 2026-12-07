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

/// A stack's toggle on its base's row (DESIGN.md §6, T-961): "+3 stacked" and a chevron on a quiet capsule; open, the
/// chevron turns down. A click opens the stack in place or folds it.
struct StackToggle: View {
    let stacked: Int
    let open: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: Space.xs / 2) {
                Text("+\(stacked) stacked").monospacedDigit()
                KitIcon.disclosure.image(Metric.iconMark)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .kitType(.secondary)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .chipCapsule(trailing: Space.xs)
        }
        .buttonStyle(PlateButtonStyle(shape: .capsule))
        .help(open ? "Fold the stack into its base's row (←)" : "Show the \(stacked) pull request\(stacked == 1 ? "" : "s") stacked on it (→)")
    }
}
