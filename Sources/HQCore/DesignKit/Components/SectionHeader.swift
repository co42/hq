import AppKit
import HQKit
import SwiftUI

/// A section's header on the page: its title in Title 3, a count, and buttons on the trailing edge.
/// With `open`, a click on the title folds the section to its header, and its buttons go with it.
struct SectionHeader<Trailing: View>: View {
    let title: String
    var count: String?
    var open: Binding<Bool>?
    /// Its keyboard shortcut, for the tooltip.
    var key: String?
    /// Its symbol, on the neutral tile.
    var tile: KitIcon?
    /// An empty section's line after the count, in place of a card (T-902).
    var note: SectionNote?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Row(title: title, count: count, open: open, key: key, tile: tile, note: note, trailing: trailing)
            .frame(minHeight: Metric.sectionBar)
            .pinsWhileScrolling()
    }
}

/// What an empty section says on its header's line (DESIGN.md §4, T-902): "Nothing to do · 4 waiting on others",
/// the second part a link that shows them.
struct SectionNote {
    let text: String
    var link: String?
    var action: (() -> Void)?
}

/// The header's line: slimmer while it's pinned under the toolbar (DESIGN.md §4, T-644), in the same height on the page.
private struct Row<Trailing: View>: View {
    let title: String
    let count: String?
    let open: Binding<Bool>?
    let key: String?
    let tile: KitIcon?
    let note: SectionNote?
    let trailing: Trailing
    @Environment(\.headerPinned) private var pinned

    var body: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            if let open {
                Button { withAnimation(Motion.lift) { open.wrappedValue.toggle() } } label: {
                    titleLine(open: open.wrappedValue).contentShape(Rectangle())
                }
                .buttonStyle(PlateButtonStyle(shape: .rounded(Radius.tile + Space.xs), outset: CGSize(width: Space.xs, height: Space.xs)))
                .help((open.wrappedValue ? "Hide \(title)" : "Show \(title)") + (key.map { " (\($0))" } ?? ""))
                // The title keeps its width: the buttons give way first.
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            } else {
                titleLine(open: nil)
            }
            if let note, open?.wrappedValue != false, !pinned {
                NoteLine(note: note)
                    // The first to give way, before the buttons.
                    .layoutPriority(-1)
                    .uiTestAnchor("section-note:\(title)")
            }
            Spacer(minLength: Space.sm)
            if open?.wrappedValue != false {
                // The section's controls: one glass group, like a toolbar of its own.
                GlassEffectContainer(spacing: Space.sm) {
                    HStack(spacing: Space.sm) { trailing }
                        .buttonStyle(HeaderButtonStyle())
                        .toggleStyle(HeaderToggleStyle())
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                }
            }
        }
        .frame(minHeight: Metric.sectionBar)
        .animation(Motion.lift, value: pinned)
    }

    private func titleLine(open: Bool?) -> some View {
        HStack(alignment: .center, spacing: Space.sm) {
            if let tile {
                SectionTile(icon: tile, size: pinned ? Metric.pinnedTile : Metric.sectionTile)
            }
            Text(title)
                .kitType(pinned ? .section : .sectionTitle)
                .foregroundStyle(open == false ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            if let count {
                Text(count)
                    .kitType(.meta)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Metric.pillPadding)
                    .frame(height: Metric.chipHeight)
                    .background(Ink.chipFill, in: Capsule())
                    .contentTransition(.numericText())
            }
            if let open, !pinned {
                KitIcon.disclosure.image(Metric.iconMark)
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: Metric.glyphSlot)
            }
        }
    }
}

/// A `SectionNote` drawn: quiet words, then its link.
private struct NoteLine: View {
    let note: SectionNote
    private static let go = URL(string: "hq-note:go")!

    var body: some View {
        LinkText(text)
            .kitType(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(note.link.map { "\(note.text) · \($0)" } ?? note.text)
            .environment(\.openURL, OpenURLAction { _ in
                note.action?()
                return .handled
            })
    }

    private var text: AttributedString {
        var text = AttributedString(note.text)
        if let words = note.link {
            var link = AttributedString(words)
            link.link = Self.go
            text += AttributedString(" · ") + link
        }
        return text
    }
}

/// A section header's action as its icon, with a count when it has one; its name goes in the tooltip.
struct HeaderIcon: View {
    let icon: KitIcon
    var count: Int?
    /// Turns while what it does runs (Refresh, T-870).
    var spinning = false

    var body: some View {
        HStack(spacing: Space.xs) {
            Group {
                if spinning { SpinningIcon(icon: icon, box: Metric.icon, color: Ink.secondaryText.ns) } else { icon.image }
            }
            .frame(width: Metric.glyphSlot)
            if let count, count > 0 { Text("\(count)").monospacedDigit() }
        }
    }
}
