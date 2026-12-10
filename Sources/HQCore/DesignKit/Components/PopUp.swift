import SwiftUI

/// A pop-up button: its value and arrows in the text color, as macOS draws one, never in the theme's accent, which the
/// window gives SwiftUI's other controls (`Ink.tint`). `fills` stretches it to the width its row gives it.
struct PopUp<Value: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: Value
    let fills: Bool
    @ViewBuilder let content: () -> Content

    init(_ title: String, selection: Binding<Value>, fills: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        _selection = selection
        self.fills = fills
        self.content = content
    }

    var body: some View {
        Picker(title, selection: $selection, content: content)
            .buttonSizing(fills ? .flexible : .automatic)
            .frame(maxWidth: fills ? .infinity : nil, alignment: .leading)
            .tint(Color?.none)
    }
}

/// A segmented choice in a window (New Task's Todo, Backlog): its selected segment in the system's gray, never the accent.
struct Segments<Value: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder let content: () -> Content

    init(_ title: String, selection: Binding<Value>, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        _selection = selection
        self.content = content
    }

    var body: some View {
        Picker(title, selection: $selection, content: content)
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .tint(Color?.none)
    }
}
