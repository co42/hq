import SwiftUI

/// A count in a quiet capsule: a section's and a role's.
struct CountPill: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .kitType(.meta)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Metric.pillPadding)
            .frame(height: Metric.chipHeight)
            .background(Ink.chipFill, in: Capsule())
    }
}
