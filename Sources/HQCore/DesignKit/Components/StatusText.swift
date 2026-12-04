import SwiftUI

/// A status word with a symbol, so color never carries it alone. The word stays primary.
struct StatusText: View {
    let ok: Bool
    let yes: String
    let no: String

    var body: some View {
        HStack(spacing: Space.xs) {
            (ok ? KitIcon.checkPassed : KitIcon.pending).image
                .foregroundStyle(ok ? AnyShapeStyle(Ink.success.mark.color) : AnyShapeStyle(.secondary))
            Text(ok ? yes : no)
                .foregroundStyle(ok ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
