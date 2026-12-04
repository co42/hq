import AppKit
import HQKit
import SwiftUI

/// Where a PR stands, as a colored capsule at its row's end (DESIGN.md §6, T-868): orange while it waits for the user,
/// red for what to fix, green when approved, quiet otherwise.
struct StatePill: View {
    enum Tone { case needsYou, failed, done, quiet }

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
                .fontWeight(tone == .quiet ? .regular : .semibold)
                .foregroundStyle(foreground)
                .lineLimit(1)
        }
        .kitType(.secondary)
        .padding(.horizontal, Space.sm)
        .frame(height: Metric.chipHeight + 2)
        .background(fill, in: Capsule())
    }

    private var foreground: AnyShapeStyle {
        switch tone {
        case .needsYou: AnyShapeStyle(Ink.needsYouText)
        case .failed: AnyShapeStyle(Ink.failedText)
        case .done: AnyShapeStyle(Ink.doneText)
        case .quiet: AnyShapeStyle(.secondary)
        }
    }

    private var fill: AnyShapeStyle {
        switch tone {
        case .needsYou: AnyShapeStyle(Ink.needsYouFill)
        case .failed: AnyShapeStyle(Ink.failedFill)
        case .done: AnyShapeStyle(Ink.doneFill)
        case .quiet: AnyShapeStyle(Ink.chipFill)
        }
    }
}
