import AppKit
import HQKit
import SwiftUI

/// The toolbar's Projects button (DESIGN.md §3, T-863): its menu lists every project, Default last, a check on the
/// shown ones; a click hides or shows one, ⌥ turns each into Show Only. In the bell and New's glass in every state: at
/// rest a plain glyph; while it filters, "3 of 7" or the one project's name in the accent color (T-899).
struct ProjectsButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let rows = model.projectRows
        let label = model.projectFilterLabel
        Menu {
            ProjectsMenuItems(model: model, rows: rows, filtering: model.projectFilter.isFiltering)
            Divider()
            Button("Projects…") {
                model.settingsTab = .projects
                openSettings()
            }
        } label: {
            if let label {
                Label(label, icon: .project, size: Metric.iconRow)
                    .labelStyle(.titleAndIcon)
                    .kitType(.titleStrong)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(Ink.accentText)
                    .frame(maxWidth: Metric.projectsLabel)
                    .padding(.horizontal, Space.sm)
                    .frame(minHeight: Metric.sectionBarItem)
            } else {
                Label("Projects", icon: .project, size: Metric.iconToolbar)
            }
        }
        .menuIndicator(.hidden)
        .help(help(rows))
        .accessibilityLabel(label.map { "Projects, \($0)" } ?? "Projects")
        .uiTestAnchor("projects")
    }

    private func help(_ rows: [AppModel.ProjectRow]) -> String {
        let shown = rows.filter(\.shown).map(\.name)
        guard shown.count < rows.count else { return "Projects: all shown" }
        return "Showing \(ListFormatter.localizedString(byJoining: shown)). ⌥-click a project to show only it"
    }
}

/// Show All, then each project with its check and color, Default last; the toolbar's menu and View › Projects alike.
struct ProjectsMenuItems: View {
    let model: AppModel
    let rows: [AppModel.ProjectRow]
    let filtering: Bool

    var body: some View {
        Button("Show All") { model.showAllProjects() }
            .disabled(!filtering)
        Divider()
        // One ForEach: a menu bar menu doesn't fill one that was empty when it was built.
        ForEach(rows, id: \.key) { row in
            if row.isDefault { Divider() }
            item(row)
        }
    }

    private func item(_ row: AppModel.ProjectRow) -> some View {
        Toggle(isOn: Binding(get: { row.shown }, set: { _ in model.toggleProject(row.key) })) {
            Label {
                Text(row.name)
                // A hidden project says what waits there, and only there (T-863, Co).
                if row.waiting > 0 { Text("\(row.waiting) need\(row.waiting == 1 ? "s" : "") you") }
            } icon: {
                Image(nsImage: LabelColor.menuDot(row.isDefault ? .gray : model.labelColor(.project, row.name)))
            }
        }
        .modifierKeyAlternate(.option) {
            Button("Show Only \(row.name)") { model.showOnlyProject(row.key) }
        }
    }
}

extension AppModel.ProjectRow {
    var isDefault: Bool { key == ProjectFilter.defaultKey }
}

extension LabelColor {
    /// A project's color as a dot for a menu item: menus draw an image in its own colors.
    @MainActor static func menuDot(_ color: LabelColor) -> NSImage {
        let side = Metric.labelDot + 2
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { rect in
            color.baseNS.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
