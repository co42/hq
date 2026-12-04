import AppKit
import HQKit
import SwiftUI

/// An empty state where the content would be, at the content's width.
struct EmptySection<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: Metric.lineGap) {
                Text(title).kitType(.titleStrong)
                Text(message).kitType(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.sm)
            actions
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .gridProbe("empty-\(title)", area: "page")
    }
}
