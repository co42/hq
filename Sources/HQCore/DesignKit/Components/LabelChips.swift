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
            .background(Ink.neutralFill, in: Capsule())
    }
}

/// A label on a neutral capsule, its color only in its mark: a dot for `#perf`, the tinted symbol for a project.
struct LabelChip: View {
    let text: String
    let color: LabelColor
    var icon: KitIcon?

    var body: some View {
        HStack(spacing: Space.xs) {
            if icon == .tag || icon == nil {
                LabelDot(color: color)
            } else if let icon {
                icon.image(Metric.iconRow).foregroundStyle(color.text)
            }
            Text(text).lineLimit(1).foregroundStyle(.secondary)
        }
        .labelCapsule()
    }
}

/// A fact on a label's capsule, without a color: a session's folder and branch, its model and context (T-446).
struct FactChip: View {
    let text: String
    var truncation: Text.TruncationMode = .tail

    var body: some View {
        Text(text).lineLimit(1).truncationMode(truncation).foregroundStyle(.secondary).monospacedDigit()
            .labelCapsule()
    }
}

private extension View {
    func labelCapsule() -> some View {
        kitType(.secondary)
            .fontWeight(.medium)
            .padding(.horizontal, Metric.pillPadding)
            .frame(height: Metric.chipHeight)
            .background(Ink.neutralFill, in: Capsule())
    }
}
