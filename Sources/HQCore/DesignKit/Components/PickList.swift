import SwiftUI

/// A search field over its matches: ↑ ↓ or the pointer move the highlight, kept in view; Return or a click picks.
struct PickList<Item: Hashable, Row: View>: View {
    let prompt: String
    @Binding var query: String
    let items: [Item]
    /// What shows with no match.
    let empty: String
    /// The field's anchor; each row's is `rowAnchor(item)`.
    let anchor: String
    let rowAnchor: (Item) -> String
    let pick: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row
    @State private var index = 0
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $query)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onChange(of: query) { index = 0 }
            .onKeyPress(.downArrow) { index = min(index + 1, max(items.count - 1, 0)); return .handled }
            .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
            .onSubmit { if items.indices.contains(index) { pick(items[index]) } }
            .uiTestAnchor(anchor)
            .onInWindow { focused = true }
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element) { position, item in
                        Button { pick(item) } label: {
                            row(item).pickerLine(highlighted: position == index)
                        }
                        .buttonStyle(.plain)
                        .onHover { if $0 { index = position } }
                        .id(position)
                        .uiTestAnchor(rowAnchor(item))
                    }
                    if items.isEmpty { SearchEmpty(text: empty) }
                }
                .uiTestAnchors()
            }
            .onChange(of: index) { scroller.scrollTo(index) }
        }
        .frame(height: Metric.linkPicker)
    }
}

/// The line a search shows when nothing matches.
struct SearchEmpty: View {
    let text: String

    var body: some View {
        Text(text).kitType(.callout).foregroundStyle(.secondary).padding(Space.xs)
    }
}
