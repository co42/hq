import AppKit
import HQKit
import SwiftUI

/// The toolbar's Projects button (DESIGN.md §3, T-863, T-910): a click opens the Projects popover, which stays open while
/// projects are picked. On a glass capsule of its own, the system's size, its glyph at one size and place in every state
/// (T-927): at rest the glyph alone; while it filters, the accent glyph and how many show in an accent capsule, or the one
/// project's name.
struct ProjectsButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        let label = model.projectFilterLabel
        // The glyph's inset is the round glass's, so it sits where it does at rest whatever follows it.
        let inset = (Metric.toolbarGlass - Metric.iconToolbar) / 2
        Button { model.projectsOpen.toggle() } label: {
            HStack(spacing: Space.sm) {
                KitIcon.project.image(Metric.iconToolbar)
                    .foregroundStyle(label == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(Ink.accentText))
                    .uiTestAnchor("projects-glyph")
                switch label {
                case .count(let shown):
                    Text("\(shown)")
                        .kitType(.titleStrong)
                        .monospacedDigit()
                        .foregroundStyle(Ink.accentText)
                        .padding(.horizontal, Space.sm)
                        .frame(minWidth: Metric.chipHeight, minHeight: Metric.chipHeight)
                        .background(Capsule().fill(Ink.filterFill))
                case .one(let name):
                    Text(name)
                        .kitType(.titleStrong)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(Ink.accentText)
                        .frame(maxWidth: Metric.projectsLabel)
                case nil:
                    EmptyView()
                }
            }
            .padding(.leading, inset)
            .padding(.trailing, label == nil ? inset : Space.md)
            .wholeWidth()
            .frame(height: Metric.toolbarGlass)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: $model.projectsOpen, arrowEdge: .bottom) {
            ProjectsPicker(model: model) {
                model.projectsOpen = false
                model.settingsTab = .projects
                openSettings()
            }
        }
        .help(help(model.projectRows))
        .accessibilityLabel(accessibility(label))
        .uiTestAnchor("projects")
    }

    private func accessibility(_ label: AppModel.ProjectsLabel?) -> String {
        switch label {
        case .count(let shown): "Projects, \(shown) of \(model.projectRows.count) shown"
        case .one(let name): "Projects, \(name)"
        case nil: "Projects"
        }
    }

    private func help(_ rows: [AppModel.ProjectRow]) -> String {
        let shown = rows.filter(\.shown).map(\.name)
        guard shown.count < rows.count else { return "Projects: all shown. Click to hide some" }
        return "Showing \(ListFormatter.localizedString(byJoining: shown)). Click to change"
    }
}

/// Its content at the leading edge, its width rounded up to whole points: a toolbar item centers a fractional width, which
/// moves the glyph by half a point (T-927).
private struct WholeWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: size.width.rounded(.up), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let content = subviews.first else { return }
        content.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(content.sizeThatFits(proposal)))
    }
}

private extension View {
    func wholeWidth() -> some View { WholeWidth { self } }
}

/// The Projects popover (T-910): Show All, a checkbox line per project, Default last, Projects…. A click on a line hides or
/// shows its project and leaves it open; Only, on the line under the pointer, shows that one alone. ↑ ↓ move, Space acts,
/// Return or Escape closes.
struct ProjectsPicker: View {
    let model: AppModel
    let openProjects: () -> Void
    /// The highlighted line: none until the pointer or the keys move.
    @State private var index: Int?
    @FocusState private var focused: Bool

    private enum Line: Equatable {
        case showAll, project(AppModel.ProjectRow), settings
    }

    var body: some View {
        let rows = model.projectRows
        let lines: [Line] = [.showAll] + rows.map(Line.project) + [.settings]
        VStack(alignment: .leading, spacing: Space.xs) {
            line(.showAll, at: 0)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.key) { position, row in
                        if row.isDefault { Divider().padding(.vertical, Space.xs) }
                        line(.project(row), at: position + 1)
                    }
                }
                .uiTestAnchors()
            }
            .scrollBounceBehavior(.basedOnSize)
            .fitsContent(max: Metric.projectsList)
            Divider()
            line(.settings, at: lines.count - 1)
        }
        .padding(Space.md)
        .frame(width: Metric.projectsPicker)
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.downArrow) { index = min((index ?? -1) + 1, lines.count - 1); return .handled }
        .onKeyPress(.upArrow) { index = max((index ?? lines.count) - 1, 0); return .handled }
        .onKeyPress(.space) { if let index, lines.indices.contains(index) { act(lines[index]) }; return .handled }
        .onKeyPress(.return) {
            if let index, lines.indices.contains(index), lines[index] == .settings { openProjects() } else { model.projectsOpen = false }
            return .handled
        }
        .onExitCommand { model.projectsOpen = false }
        .onInWindow { focused = true }
        .uiTestAnchor("projects-picker")
    }

    private func act(_ line: Line) {
        switch line {
        case .showAll: model.showAllProjects()
        case .project(let row): model.toggleProject(row.key)
        case .settings: openProjects()
        }
    }

    private func line(_ line: Line, at position: Int) -> some View {
        let highlighted = position == index
        return Button { act(line) } label: {
            HStack(spacing: Space.sm) {
                switch line {
                case .showAll:
                    Text("Show All").kitType(.title).foregroundStyle(model.projectFilter.isFiltering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                case .project(let row):
                    (row.shown ? KitIcon.checked : KitIcon.unchecked).image
                        .foregroundStyle(row.shown ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(.secondary))
                    LabelDot(color: row.isDefault ? .gray : model.labelColor(.project, row.name))
                    Text(row.name).kitType(.title).lineLimit(1).truncationMode(.tail)
                    // A hidden project says what waits there, and only there (T-863, Co).
                    if row.waiting > 0 {
                        Text("\(row.waiting) need\(row.waiting == 1 ? "s" : "") you").kitType(.meta).foregroundStyle(Ink.needsYouText).fixedSize()
                    }
                case .settings:
                    Text("Projects…").kitType(.title)
                }
                Spacer(minLength: Space.sm)
            }
            .pickerLine(highlighted: highlighted)
        }
        .buttonStyle(.plain)
        .disabled(line == .showAll && !model.projectFilter.isFiltering)
        .overlay(alignment: .trailing) {
            if highlighted, case .project(let row) = line {
                Button { model.showOnlyProject(row.key) } label: {
                    Text("Only").kitType(.meta).padding(.horizontal, Space.xs).frame(height: Metric.rowAction)
                }
                .buttonStyle(PlateButtonStyle(shape: .chip))
                .padding(.trailing, Space.xs)
                .help("Show only \(row.name)")
                .uiTestAnchor("project-only:\(row.name)")
            }
        }
        .onHover { if $0 { index = position } }
        .accessibilityAddTraits(highlighted ? .isSelected : [])
        .uiTestAnchor(anchor(line))
    }

    private func anchor(_ line: Line) -> String {
        switch line {
        case .showAll: "projects-show-all"
        case .project(let row): "project-line:\(row.name)"
        case .settings: "projects-settings"
        }
    }
}

/// Show All, then each project with its check and color, Default last: View › Projects in the menu bar.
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
