import SwiftUI

/// A window's big search field, the keyboard in it (the Archive, Closed Sessions): what it searches, or how many it found;
/// Escape clears, then closes the window.
struct ModalSearchField: View {
    @Binding var text: String
    let prompt: String
    /// What it searches, while nothing is typed.
    let hint: String
    let found: Int
    let total: Int
    let anchor: String
    /// ↑ ↓, Return and Tab; Escape is the field's.
    var command: (QuickOpenField.Command) -> Void = { _ in }
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.sm) {
            KitIcon.search.image.foregroundStyle(.secondary)
            QuickOpenField(text: $text, prompt: prompt) { next in
                if next == .cancel { if text.isEmpty { model.closeModal() } else { text = "" } } else { command(next) }
            }
            .uiTestAnchor(anchor)
            Text(text.isEmpty ? hint : "\(found) of \(total)")
                .kitType(.meta)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, Space.md)
        .frame(height: Metric.archiveField)
        .surface(radius: Radius.row)
    }
}

/// What a search shows when nothing matches: the Archive, Closed Sessions and Quick Open.
struct SearchEmpty: View {
    /// What it looked for, "No archived task".
    let what: String
    let query: String

    var body: some View {
        AllClear(title: "\(what) has “\(query.trimmingCharacters(in: .whitespaces))”", icon: .search)
    }
}
