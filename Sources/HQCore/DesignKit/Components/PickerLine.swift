import SwiftUI

extension View {
    /// A line in a picker's popover (When, Link…, Blocked By…, Projects): a box row, highlighted under the pointer or the arrow keys.
    func pickerLine(highlighted: Bool) -> some View {
        padding(.horizontal, Space.sm)
            .frame(height: Metric.boxRow)
            .background(highlighted ? Ink.rowSelection.color : Color.clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
    }
}
