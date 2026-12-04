import AppKit
import HQKit
import SwiftUI

/// A task key like T-12 on its quiet pill (T-874): monospaced, secondary, on the labels' fill. `KeyField` draws the same
/// pill in AppKit rows.
struct KeyLabel: View {
    let key: String

    var body: some View {
        Text(key)
            .kitType(.key)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Metric.keyPad)
            .frame(height: Metric.chipHeight)
            .background(Ink.labelFill, in: Capsule())
    }
}
