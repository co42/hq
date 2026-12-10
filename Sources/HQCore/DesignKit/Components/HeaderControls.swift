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
            .labelStyle(.iconOnly)
            .kitType(.callout)
            .fontWeight(.medium)
            .lineLimit(1)
            .foregroundStyle(on ? AnyShapeStyle(Ink.onText.color) : hovering && enabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .modifier(GlassControl(shape: Capsule(), plate: .capsule, height: height, padding: Space.sm, pressed: pressed, on: on))
            .onHover { hovering = $0 }
            .animation(Motion.hover, value: hovering)
    }
}

/// A header's or a modal header's control (DESIGN.md §8): glass at one height, its plate under the pointer, a little
/// smaller pressed, faded while it can't act.
private struct GlassControl<S: Shape>: ViewModifier {
    let shape: S
    let plate: PlateShape
    let height: CGFloat
    let padding: CGFloat
    let pressed: Bool
    var on = false
    /// The accent under the glass: a window's main button.
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, padding)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .contentShape(shape)
            .hoverPlate(plate, pressed: pressed, over: prominent)
            // Glass over a solid fill: gray while on, its white text reading in a background window too (T-1005); the accent
            // on a main button, which only an active window lights.
            .background {
                if on { shape.fill(Ink.on).contrastProbe("header-toggle-on") }
                else if prominent { shape.fill(Ink.accent) }
            }
            .glassEffect(.regular.interactive(), in: shape)
            .scaleEffect(pressed ? Motion.pressedScale : 1)
            .opacity(enabled ? 1 : Motion.disabledOpacity)
            .animation(Motion.hover, value: pressed)
    }
}

extension View {
    /// A window's main button (DESIGN.md §8): the accent under its glass, as tall as the modal's other controls; gray
    /// glass in a background window as macOS draws every app's (T-1032, Co).
    func mainButton() -> some View {
        buttonStyle(ModalButtonStyle(prominent: true))
    }
}

/// A modal header's control (DESIGN.md §8): glass, every button, menu and icon one height; `circle` for Close,
/// `prominent` for the main button (`mainButton()`). ModalHeader applies it to everything it holds.
struct ModalButtonStyle: ButtonStyle {
    var circle = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        ModalControl(circle: circle, prominent: prominent, pressed: configuration.isPressed) { configuration.label }
    }
}

private struct ModalControl<Label: View>: View {
    let circle: Bool
    let prominent: Bool
    let pressed: Bool
    @ViewBuilder let label: Label
    @Environment(\.appearsActive) private var active

    var body: some View {
        let lit = prominent && active
        label
            .lineLimit(1)
            .foregroundStyle(lit ? AnyShapeStyle(Ink.onAccent) : prominent ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .fontWeight(prominent ? .medium : nil)
            .modifier(GlassControl(shape: RoundedRectangle(cornerRadius: circle ? Metric.modalButton / 2 : Radius.control),
                                   plate: circle ? .circle : .rounded(Radius.control), height: Metric.modalButton,
                                   padding: circle ? 0 : Space.sm, pressed: pressed, prominent: lit))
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
        .padding(.horizontal, Space.sm)
        .frame(height: pinned ? Metric.pinnedControl : Metric.headerControl)
        .frame(minWidth: Metric.listSearchMin, idealWidth: Metric.searchField, maxWidth: Metric.searchField)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}
