import SwiftUI

extension View {
    /// A push button in a window (Cancel, Start Review Session…, Settings' buttons): the text color on the system's plate,
    /// as macOS draws one, never in the theme's accent, which the window gives SwiftUI's other controls (`Ink.tint`).
    func pushButton() -> some View {
        buttonStyle(.bordered).tint(Color?.none)
    }

    /// A group's action at the end of its label line (Link…, Edit, After…, Block…, a file's Pin): secondary text in the
    /// callout size, the plate chips and header controls show under the pointer; `on` in primary (a pin that is on).
    func groupAction(on: Bool = false) -> some View {
        buttonStyle(GroupActionStyle(on: on))
    }
}

private struct GroupActionStyle: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kitType(.callout)
            .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .lineLimit(1)
            .contentShape(Rectangle())
            .hoverPlate(.chip, outset: Metric.keyPlate, pressed: configuration.isPressed)
    }
}
