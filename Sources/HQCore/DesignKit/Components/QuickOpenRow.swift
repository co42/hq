import SwiftUI

/// A row in Quick Open: an icon, the title with matched characters in the accent, and a detail.
struct QuickOpenRow<Icon: View>: View {
    let title: String
    var matched: [Int] = []
    var detail: String?
    /// A task's key, on its pill (T-874).
    var detailIsKey = false
    var selected = false
    @ViewBuilder let icon: Icon
    @Environment(\.forcedPartState) private var forced

    private var isSelected: Bool { forced.map { $0 == .selected } ?? selected }

    var body: some View {
        HStack(spacing: Space.sm) {
            icon.frame(width: Metric.glyphSlot)
            highlighted
                .kitType(.title)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Space.sm)
            if let detail, detailIsKey {
                KeyLabel(key: detail)
            } else if let detail {
                Text(detail)
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, Space.sm)
        .frame(height: Metric.quickOpenRow)
        .foregroundStyle(isSelected ? AnyShapeStyle(Ink.onAccent.color) : AnyShapeStyle(.primary))
        .environment(\.backgroundProminence, isSelected ? .increased : .standard)
        .background(SelectionFill(state: isSelected ? .selected : forced ?? .rest, radius: Radius.row))
        .contentShape(.rect)
    }

    private var highlighted: Text {
        var text = AttributedString(title)
        let marks = Set(matched)
        var index = text.startIndex
        var offset = 0
        while index < text.endIndex {
            let next = text.characters.index(after: index)
            if marks.contains(offset) {
                text[index..<next].foregroundColor = isSelected ? Ink.onAccent.color : Ink.accentRole.text.color
                text[index..<next].inlinePresentationIntent = .stronglyEmphasized
            }
            index = next
            offset += 1
        }
        return Text(text)
    }
}
