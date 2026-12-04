import AppKit
import HQKit
import SwiftUI

/// Where a PR stands, as a colored capsule at its row's end (DESIGN.md §6, T-868): orange while it waits for the user,
/// red for what to fix, green when approved, quiet otherwise.
struct StatePill: View {
    /// The tones every state capsule takes, a session's too.
    enum Tone {
        case needsYou, failed, done, motion, quiet
        /// A new session's: its words in the primary color on the quiet fill.
        case plain

        var text: AnyShapeStyle {
            switch self {
            case .needsYou: AnyShapeStyle(Ink.attention.text.color)
            case .failed: AnyShapeStyle(Ink.danger.text.color)
            case .done: AnyShapeStyle(Ink.success.text.color)
            case .motion: AnyShapeStyle(Ink.motion.text.color)
            case .quiet: AnyShapeStyle(.secondary)
            case .plain: AnyShapeStyle(.primary)
            }
        }

        var fill: AnyShapeStyle {
            switch self {
            case .needsYou: AnyShapeStyle(Ink.attention.fill.color)
            case .failed: AnyShapeStyle(Ink.danger.fill.color)
            case .done: AnyShapeStyle(Ink.success.fill.color)
            case .motion: AnyShapeStyle(Ink.motion.fill.color)
            case .quiet, .plain: AnyShapeStyle(Ink.chipFill)
            }
        }

        /// Quiet or plain: the capsule's fill alone says nothing.
        var isNeutral: Bool { self == .quiet || self == .plain }
    }

    let text: String
    let tone: Tone
    /// A PR's review seal before its words (T-945), and what names it in UI checks.
    var seal: (icon: KitIcon, color: NSColor)? = nil
    var sealAnchor = ""

    var body: some View {
        HStack(spacing: Space.xs) {
            if let seal {
                seal.icon.image(Metric.iconMark).foregroundStyle(Color(nsColor: seal.color)).uiTestAnchor(sealAnchor)
            }
            Text(text)
                .fontWeight(tone.isNeutral ? .regular : .semibold)
                .foregroundStyle(tone.text)
                .lineLimit(1)
        }
        .kitType(.secondary)
        .padding(.horizontal, Space.sm)
        .frame(height: Metric.chipHeight + 2)
        .background(tone.fill, in: Capsule())
    }

}
