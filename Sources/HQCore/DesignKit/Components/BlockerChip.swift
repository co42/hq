import SwiftUI

/// A task another is blocked by, as its card's quiet capsule (DESIGN.md §7): the red mark, its key and title, a click opens it;
/// × takes the link off. Done, it holds nothing: quiet, on a label's fill.
struct BlockerChip: View {
    let key: String
    let title: String
    var done = false
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: Space.xs) {
            Button(action: open) {
                HStack(spacing: Space.xs) {
                    KitIcon.blocked.image(Metric.iconRow).foregroundStyle(done ? AnyShapeStyle(.secondary) : AnyShapeStyle(Ink.danger.mark.color))
                    Text(key).monospacedDigit()
                    Text(title).fontWeight(.regular).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .help("Open \(key) \(title)")
            Button("Remove", icon: .close, size: Metric.iconRow, action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .hoverPlate(.chip)
                .help(done ? "Take this link off: \(key) is done" : "Not blocked by \(key)")
        }
        .kitType(.secondary)
        .fontWeight(.medium)
        .foregroundStyle(Ink.secondaryText)
        .padding(.leading, Space.sm)
        .padding(.trailing, Space.xs)
        .frame(height: Metric.chipHeight)
        .background(Ink.neutralFill, in: Capsule())
    }
}
