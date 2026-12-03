import SwiftUI

/// An empty list: its symbol, quiet, its title and a line under it (the Archive, T-471).
struct AllClear: View {
    let title: String
    let icon: KitIcon
    var line: String?

    var body: some View {
        VStack(spacing: Space.sm) {
            icon.image(Metric.iconLarge)
                .foregroundStyle(.secondary)
            Text(title).kitType(.titleStrong)
            if let line { Text(line).kitType(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, minHeight: Metric.allClear, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
