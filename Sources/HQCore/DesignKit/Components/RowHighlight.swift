import AppKit
import HQKit
import SwiftUI

/// A row's hover and selection in a card, as the outline draws them: `Radius.row`, concentric with the card's corners
/// when the row sits `Space.sm` in. The accent selection while its list has the keyboard, the quiet one otherwise.
struct RowHighlight: ViewModifier {
    let selected: Bool
    let hovering: Bool
    let active: Bool

    func body(content: Content) -> some View {
        content.background(fill, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    }

    private var fill: Color {
        if selected { return active ? Ink.rowSelection.color : Ink.selectionInactive.color }
        return hovering ? Ink.hover.color : .clear
    }
}

extension View {
    func rowHighlight(selected: Bool, hovering: Bool = false, active: Bool = true) -> some View {
        modifier(RowHighlight(selected: selected, hovering: hovering, active: active))
    }
}
