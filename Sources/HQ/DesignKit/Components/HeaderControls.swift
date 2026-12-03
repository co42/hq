import SwiftUI

/// The controls on the right of a section's title (DESIGN.md §4): buttons, toggles, pop-ups and searches share
/// one height, one corner, one fill. SectionHeader applies the styles to everything it holds.
struct HeaderButtonStyle: ButtonStyle {
    var on = false

    func makeBody(configuration: Configuration) -> some View {
        HeaderControl(on: on, pressed: configuration.isPressed) { configuration.label }
    }
}

/// A toggle as a header button: a solid gray capsule while on (T-1005).
struct HeaderToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(HeaderButtonStyle(on: configuration.isOn))
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

private struct HeaderControl<Label: View>: View {
    let on: Bool
    let pressed: Bool
    @ViewBuilder let label: Label
    @Environment(\.headerPinned) private var pinned
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let height = pinned ? Metric.pinnedControl : Metric.headerControl
        label
            .labelStyle(.iconOnly)            .kitType(.callout)
            .fontWeight(.medium)
            .lineLimit(1)
            .foregroundStyle(on ? AnyShapeStyle(Ink.onText) : hovering && enabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, Space.sm + 2)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .contentShape(Capsule())
            .hoverPlate(.capsule, pressed: pressed)
            // Glass, over a solid gray capsule while on: its white text reads in a background window too (T-1005).
            .background { if on { Capsule().fill(Ink.on).contrastProbe("header-toggle-on") } }
            .glassEffect(.regular.interactive(), in: Capsule())
            .scaleEffect(pressed ? 0.96 : 1)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovering = $0 }
            .animation(Motion.hover, value: hovering)
            .animation(Motion.hover, value: pressed)
    }
}

extension View {
    /// A window's main button (DESIGN.md §8): the system's prominent glass, gray in a background window as macOS draws
    /// every app's (T-1032, Co).
    func mainButton() -> some View {
        buttonStyle(.glassProminent)
    }
}

/// A modal header's control (DESIGN.md §8): glass, every button, menu and icon one height; `circle` for Close.
/// ModalHeader applies it to everything it holds; its main button is `mainButton()`.
struct ModalButtonStyle: ButtonStyle {
    var circle = false

    func makeBody(configuration: Configuration) -> some View {
        ModalControl(circle: circle, pressed: configuration.isPressed) { configuration.label }
    }
}

private struct ModalControl<Label: View>: View {
    let circle: Bool
    let pressed: Bool
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: circle ? Metric.modalButton / 2 : Radius.control)
        label
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(.horizontal, circle ? 0 : Space.sm + 2)
            .frame(minWidth: Metric.modalButton, minHeight: Metric.modalButton, maxHeight: Metric.modalButton)
            .contentShape(shape)
            .hoverPlate(circle ? .circle : .rounded(Radius.control), pressed: pressed)
            .glassEffect(.regular.interactive(), in: shape)
            .scaleEffect(pressed ? 0.96 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(Motion.hover, value: pressed)
    }
}

/// A section's own search, as tall as its buttons: Escape clears it.
struct HeaderSearch: View {
    let prompt: String
    @Binding var text: String
    @Environment(\.headerPinned) private var pinned

    var body: some View {
        HStack(spacing: Space.xs) {
            KitIcon.search.image(Metric.iconRow)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .kitType(.callout)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button("Clear", icon: .close, size: Metric.iconRow) { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear the search (Escape)")
            }
        }
        .padding(.horizontal, Space.sm + 2)
        .frame(height: pinned ? Metric.pinnedControl : Metric.headerControl)
        .frame(minWidth: Metric.listSearchMin, idealWidth: Metric.listSearch, maxWidth: Metric.listSearch)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}
