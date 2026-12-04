import SwiftUI

/// The line that joins a stack's kind tiles (DESIGN.md §6), from the first row's middle to the last's, centered on
/// its leading edge: it runs behind the rows, so the tiles sit on it. A stack cut short runs on to its bottom edge (T-767).
struct StackRail: View {
    let rows: Int
    let rowHeight: CGFloat
    var continues = false

    var body: some View {
        Ink.stackRail
            .frame(width: Metric.stackRail, height: (CGFloat(rows) - (continues ? 0.5 : 1)) * rowHeight)
            .clipShape(Capsule())
            .padding(.top, rowHeight / 2)
            .padding(.leading, -Metric.stackRail / 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
            .padding(.leading, Metric.pillPadding)
            .padding(.trailing, Space.xs)
            .frame(height: Metric.chipHeight)
            .background(Ink.labelFill, in: Capsule())
        }
        .buttonStyle(PlateButtonStyle(shape: .capsule))
        .help(open ? "Fold the stack into its base's row (←)" : "Show the \(stacked) pull request\(stacked == 1 ? "" : "s") stacked on it (→)")
        .accessibilityLabel(open ? "Fold the stack" : "Show \(stacked) stacked")
    }
}
