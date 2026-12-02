import SwiftUI

/// Find in what the window shows (T-876, T-922): the words, "2 of 14", previous and next, Done. Return goes to the next
/// match, Shift-Return to the one before, Escape closes it.
struct FindBar: View {
    @Bindable var find: PageFind
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                KitIcon.search.image(Metric.iconRow)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Find in Page", text: $find.query)
                    .textFieldStyle(.plain)
                    .kitType(.callout)
                    .focused($typing)
                    .onSubmit { find.next() }
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        find.previous()
                        return .handled
                    }
                    .uiTestAnchor("find-field")
                Text(find.status)
                    .kitType(.meta)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .uiTestAnchor("find-status")
            }
            .padding(.horizontal, Space.sm + 2)
            .frame(height: Metric.headerControl)
            .frame(width: Metric.findField)
            .glassEffect(.regular.interactive(), in: Capsule())
            HStack(spacing: 0) {
                Button("Previous", icon: .findPrevious, size: Metric.iconRow) { find.previous() }
                    .frame(width: Metric.rowAction, height: Metric.rowAction)
                    .hoverPlate(.chip)
                    .help("Previous match (⇧⌘G)")
                Button("Next", icon: .findNext, size: Metric.iconRow) { find.next() }
                    .frame(width: Metric.rowAction, height: Metric.rowAction)
                    .hoverPlate(.chip)
                    .help("Next match (⌘G)")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .disabled(find.count == 0)
            Spacer(minLength: Space.md)
            Button("Done") { find.close() }
                .keyboardShortcut(.cancelAction)
                .help("Close the find bar (Escape)")
                .uiTestAnchor("find-done")
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.xs)
        .onChange(of: find.query) { find.search() }
        .onChange(of: find.focusAsked) { typing = true }
        .onInWindow { typing = true }
        .preference(key: OwnsEscape.self, value: true)
        .uiTestAnchor("find-bar")
    }
}

extension View {
    /// What the window shows takes Find (⌘F, ⌘G): its find bar while it shows, the model's Find routed to it. The one place
    /// the bar is placed (T-876, T-922).
    func findsInPage(_ find: PageFind) -> some View {
        modifier(FindsInPage(find: find))
    }
}

private struct FindsInPage: ViewModifier {
    let find: PageFind
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if find.shown { FindBar(find: find) }
            content
        }
        .background(WindowAccessor { [weak find] in find?.window = $0 })
        .onAppear {
            find.onShown = { [weak model = model] in model?.syncMenu() }
            model.pageFind = find
        }
        .onDisappear { if model.pageFind === find { model.pageFind = nil } }
    }
}
