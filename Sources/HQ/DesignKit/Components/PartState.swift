import SwiftUI

/// The states every part draws. The gallery forces one, so each shows in a snapshot.
enum PartState: String, CaseIterable, Identifiable {
    case rest, hover, pressed, selected

    var id: String { rawValue }
}

extension EnvironmentValues {
    @Entry var forcedPartState: PartState?
}

/// Selection drawn by a part itself (the board isn't a List), matching a List's.
struct SelectionFill: View {
    let state: PartState
    var radius: CGFloat = Radius.card

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch state {
        case .selected: shape.fill(Ink.accent)
        case .hover, .pressed: shape.fill(Ink.hoverFill)
        case .rest: shape.fill(.clear)
        }
    }
}
