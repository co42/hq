import SwiftUI

/// The gallery's colors (T-1005): each role by the one recipe, on in gray, the marker's marks, the label hues, and the parts that
/// carry them.
struct ColorGallery: View {
    private let roles: [(name: String, role: Ink.Role)] = [
        ("Accent", Ink.accentTint), ("Motion", Ink.motion), ("Attention", Ink.attention),
        ("Success", Ink.success), ("Danger", Ink.danger), ("Merged", Ink.merged),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            ForEach(roles, id: \.name) { item in
                HStack(spacing: Space.md) {
                    Text(item.name).kitType(.secondary).foregroundStyle(.secondary).frame(width: Metric.faceCard * 2, alignment: .leading)
                    Circle().fill(item.role.mark).frame(width: Metric.unreadDot, height: Metric.unreadDot)
                    swatch(Color(nsColor: item.role.washNS), edge: Color(nsColor: item.role.edgeNS))
                    Text(item.name).kitType(.secondary).fontWeight(.medium).foregroundStyle(item.role.text)
                        .padding(.horizontal, Space.sm).frame(height: Metric.chipHeight).background(item.role.fill, in: Capsule())
                }
            }
            HStack(spacing: Space.md) {
                Text("On").kitType(.secondary).foregroundStyle(.secondary).frame(width: Metric.faceCard * 2, alignment: .leading)
                Text("31").kitType(.callout).fontWeight(.medium).foregroundStyle(Ink.onText)
                    .padding(.horizontal, Space.sm).frame(height: Metric.chipHeight).background(Ink.on, in: Capsule())
                CardToggle(icon: .storyFilterOn, on: true, help: "On") {}
                CardToggle(icon: .storyFilter, on: false, help: "Off") {}
                KitIcon.pinned.image(Metric.iconRow).foregroundStyle(.primary)
            }
            HStack(spacing: Space.md) {
                Text("Marker").kitType(.secondary).foregroundStyle(.secondary).frame(width: Metric.faceCard * 2, alignment: .leading)
                Circle().fill(Ink.marker).frame(width: Metric.unreadDot, height: Metric.unreadDot)
                Text("highlight").background(Color(nsColor: Ink.highlightNS))
                Text(found).background(Ink.findMatch)
                Text("shown").foregroundStyle(Ink.findCurrentText).background(Ink.findCurrent)
            }
            HStack(spacing: Space.sm) {
                Text("Labels").kitType(.secondary).foregroundStyle(.secondary).frame(width: Metric.faceCard * 2, alignment: .leading)
                ForEach(LabelColor.allCases) { color in
                    LabelChip(text: color.title, color: color)
                }
            }
            HStack(spacing: Space.sm) {
                Text("Projects").kitType(.secondary).foregroundStyle(.secondary).frame(width: Metric.faceCard * 2, alignment: .leading)
                ForEach(LabelColor.allCases) { color in
                    LabelChip(text: color.title, color: color, icon: .project)
                }
            }
            HStack(spacing: Space.md) {
                Text("Tiles, pills").kitType(.secondary).foregroundStyle(.secondary).frame(width: Metric.faceCard * 2, alignment: .leading)
                KindTile(icon: .pullRequest, tint: nil)
                KindTile(icon: .merged, tint: Ink.merged.mark)
                KindTile(icon: .reminder, tint: Ink.needsYou)
                KindTile(icon: .reminder, tint: nil)
                StatePill(text: "Waiting for you", tone: .needsYou)
                StatePill(text: "Approved", tone: .done)
                StatePill(text: "Changes requested", tone: .failed)
                StatePill(text: "In review", tone: .quiet)
            }
            VStack(alignment: .leading, spacing: Space.sm) {
                ForEach(["note", "tip", "warning", "danger", "question", "quote"], id: \.self) { kind in
                    CalloutBox(kind: CalloutKind(kind), title: kind.capitalized, foldable: false, folded: false) { EmptyView() }
                }
            }
            .frame(maxWidth: Metric.faceCard * 16)
        }
    }

    private var found: AttributedString {
        var text = AttributedString("found")
        text.swiftUI.underlineStyle = Text.LineStyle(pattern: .solid, color: Ink.findEdge)
        return text
    }

    private func swatch(_ fill: Color, edge: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return shape.fill(fill).overlay(shape.strokeBorder(edge)).frame(width: Metric.faceCard, height: Metric.chipHeight)
    }
}
