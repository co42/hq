import SwiftUI

/// Find in what the window shows (T-876, T-922): a compact glass capsule floating at the page's foot, the page scrolling
/// under it, as Safari's and Preview's (T-923): the words, "2 of 14", up and down, close. Return goes to the next match,
/// Shift-Return to the one before, Escape closes it.
struct FindBar: View {
    @Bindable var find: PageFind
    @FocusState private var typing: Bool

    var body: some View {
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
                .frame(width: Metric.findField)
                .uiTestAnchor("find-field")
            Text(find.status)
                .kitType(.meta)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .uiTestAnchor("find-status")
            HStack(spacing: 0) {
                Button("Previous", icon: .findPrevious, size: Metric.iconRow) { find.previous() }
                    .frame(width: Metric.rowAction, height: Metric.rowAction)
                    .hoverPlate(.chip)
                    .help("Previous match (⇧⌘G)")
                    .disabled(find.count == 0)
                Button("Next", icon: .findNext, size: Metric.iconRow) { find.next() }
                    .frame(width: Metric.rowAction, height: Metric.rowAction)
                    .hoverPlate(.chip)
                    .help("Next match (⌘G)")
                    .disabled(find.count == 0)
                Button("Close", icon: .close, size: Metric.iconRow) { find.close() }
                    .frame(width: Metric.rowAction, height: Metric.rowAction)
                    .hoverPlate(.chip)
                    .keyboardShortcut(.cancelAction)
                    .help("Close the find bar (Escape)")
                    .uiTestAnchor("find-done")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(.leading, Space.md)
        .padding(.trailing, Space.xs)
        .frame(height: Metric.findBar)
        .glassEffect(.regular, in: Capsule())
        .onChange(of: find.query) { find.search() }
        .onChange(of: find.focusAsked) { typing = true }
        .onInWindow { typing = true }
        .preference(key: OwnsEscape.self, value: true)
        .uiTestAnchor("find-bar")
    }
}

extension View {
    /// What the window shows takes Find (⌘F, ⌘G): its find bar while it shows, the model's Find routed to it. The one place
    /// the bar is placed (T-876, T-922): centered over the page, `Metric.findBarInset` above its foot (T-923).
    func findsInPage(_ find: PageFind) -> some View {
        modifier(FindsInPage(find: find))
    }
}

private struct FindsInPage: ViewModifier {
    let find: PageFind
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if find.shown { FindBar(find: find).padding(.bottom, Metric.findBarInset) }
            }
            .background(WindowAccessor { [weak find] in find?.window = $0 })
            .onAppear {
                find.onShown = { [weak model = model] in model?.syncMenu() }
                model.pageFind = find
            }
            .onDisappear { if model.pageFind === find { model.pageFind = nil } }
    }
}
