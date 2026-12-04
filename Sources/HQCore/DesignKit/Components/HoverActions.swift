import SwiftUI

/// The actions a row shows under the pointer or while selected, on a raised plate at its top right; each an icon `.rowAction()`.
struct HoverActions<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Space.xs)
            .surface(radius: Radius.control, lifted: true, solid: true)
    }
}

extension View {
    /// A row's icon action: its square, and the plate under the pointer.
    func rowAction() -> some View {
        frame(width: Metric.rowAction, height: Metric.rowAction).hoverPlate(.chip)
    }
}
