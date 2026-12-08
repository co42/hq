import AppKit
import HQKit
import SwiftUI

/// The colors to pick for a tag or a project, the current one checked, and back to the name's own.
struct LabelColorMenu: View {
    let kind: AppModel.LabelKind
    let name: String
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Menu("Color") {
            ColorChoices(current: model.ownLabelColor(kind, name), automatic: true) { model.setLabelColor($0, kind, name) }
        }
        if kind == .project {
            Button("Edit Project…") {
                model.projectEditing = name
                model.settings.settingsTab = .projects
                openSettings()
            }
        }
    }
}

/// The project as a colored chip: a click picks another, a right-click recolors it.
struct ProjectPicker: View {
    let project: String?
    var empty = "None"
    /// No project: a quiet project icon, not the word.
    var iconOnly = false
    let set: (String?) -> Void
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var id = UUID()
    @FocusState private var focused: Bool

    /// New Project… shows its field: Return or leaving it sets the name, Escape drops it.
    private var naming: Bool { model.namingProject == id }

    var body: some View {
        if naming {
            TextField("New project", text: $draft)
                .textFieldStyle(.roundedBorder)
                .oneLine($draft)
                .controlSize(.small)
                .frame(width: Metric.searchWidth)
                .focused($focused)
                .onSubmit { finish() }
                .escapeDrops(id, while: focused) { draft = ""; finish() }
                .preference(key: OwnsEscape.self, value: focused)
                .onChange(of: focused) { if !focused { finish() } }
                .onAppear { draft = "" }
                .onDisappear { if naming { model.namingProject = nil } }
                .onInWindow { focused = true }
        } else {
            Menu {
                ProjectChoices(current: [project], set: set, newProject: { model.namingProject = id })
            } label: {
                if let project {
                    ProjectChip(name: project)
                } else if iconOnly {
                    KitIcon.project.image(Metric.iconRow)
                        .foregroundStyle(Ink.quieter)
                        .frame(height: Metric.chipHeight)
                } else {
                    Text(empty).kitType(.callout).foregroundStyle(.secondary)
                }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .contextMenu {
                if let project { LabelColorMenu(kind: .project, name: project) }
            }
            .help(project.map { "\($0): click to change the project, right-click to change its color" } ?? "Pick a project")
            .uiTestAnchor("project-picker:\(id.uuidString)")
        }
    }

    /// Return or leaving the field: the typed name becomes the project.
    private func finish() {
        guard naming else { return }
        model.namingProject = nil
        let name = draft.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { set(name) }
    }
}

extension View {
    /// A field that keeps what's typed when it ends editing: while it has the keyboard, HQ's key handling takes Escape first
    /// and `drop` puts back what was there, before the field ends editing (T-912).
    func escapeDrops(_ id: UUID, while active: Bool, drop: @escaping () -> Void) -> some View {
        modifier(EscapeDrops(id: id, active: active, drop: drop))
    }
}

private struct EscapeDrops: ViewModifier {
    let id: UUID
    let active: Bool
    let drop: () -> Void
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onChange(of: active, initial: true) {
                if active { model.escapeDrops = id } else if model.escapeDrops == id { model.escapeDrops = nil }
            }
            .onChange(of: model.escapeDrops) { old, new in if old == id, new == nil, active { drop() } }
            .onDisappear { if model.escapeDrops == id { model.escapeDrops = nil } }
    }
}

/// A new project's name, in a popover from a row's project chip: Return sets it, Escape leaves.
struct NewProjectField: View {
    let done: (String?) -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("New project", text: $name)
            .textFieldStyle(.roundedBorder)
            .oneLine($name)
            .frame(width: Metric.searchWidth)
            .focused($focused)
            .onSubmit {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                done(trimmed.isEmpty ? nil : trimmed)
            }
            .onExitCommand { done(nil) }
            .onInWindow { focused = true }
            .padding(Space.md)
    }
}

/// Tags as colored chips: a right-click recolors or removes one; + adds one, completing from the tags in use.
struct TagList: View {
    let tags: [String]
    let set: ([String]) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        FlowLayout(spacing: Space.xs) {
            ForEach(tags, id: \.self) { tag in
                TagChip(name: tag)
                    .contextMenu {
                        LabelColorMenu(kind: .tag, name: tag)
                        Divider()
                        Button("Remove #\(tag)") { set(tags.filter { $0 != tag }) } // lint: ok a tag is a string
                    }
                    .help("Right-click to change the color or remove the tag")
            }
            TagAdder(tags: tags) { set(tags + [$0]) }
        }
    }
}

/// The + after the tags, and the field it opens.
struct TagAdder: View {
    let tags: [String]
    let add: (String) -> Void
    @Environment(AppModel.self) private var model
    @State private var adding = false
    @State private var draft = ""
    @State private var id = UUID()
    @FocusState private var focused: Bool

    var body: some View {
        if adding {
            TextField("Tag", text: $draft)
                .textFieldStyle(.roundedBorder)
                .oneLine($draft)
                .controlSize(.small)
                .frame(width: Metric.tagField)
                .focused($focused)
                .textInputSuggestions {
                    ForEach(suggestions, id: \.self) { tag in
                        Text("#\(tag)").textInputCompletion(tag) // lint: ok a tag is a string
                    }
                }
                .onSubmit { commit(again: true) }
                .escapeDrops(id, while: focused) { draft = ""; adding = false }
                .preference(key: OwnsEscape.self, value: focused)
                .onChange(of: focused) { if !focused { commit(again: false) } }
                .onInWindow { focused = true }
                .uiTestAnchor("tag-adder-field")
        } else {
            Button { adding = true } label: {
                KitIcon.new.image(Metric.iconRow)
                    .frame(width: Metric.chipHeight, height: Metric.chipHeight)
                    .background(Ink.chipFill, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Add a tag")
            .uiTestAnchor("tag-adder")
        }
    }

    private var suggestions: [String] {
        let typed = draft.replacingOccurrences(of: "#", with: "").lowercased()
        return model.allTags.filter { !tags.contains($0) && (typed.isEmpty || $0.lowercased().hasPrefix(typed)) }.prefix(8).map { $0 }
    }

    /// Return adds and keeps the field for the next tag; leaving adds what's typed and closes it.
    private func commit(again: Bool) {
        let tag = draft.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespaces)
        draft = ""
        if !tag.isEmpty, !tags.contains(tag) { add(tag) }
        if !again || tag.isEmpty { adding = false }
    }
}

/// A file's or an artifact's project, tags and pin, on one line.
struct ItemLabels: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        let item = model.output(route)
        let pinned = item?.pinned ?? false
        HStack(alignment: .center, spacing: Space.md) {
            Button { model.setPinned(route, !pinned) } label: {
                Label(pinned ? "Pinned" : "Pin", icon: pinned ? .pinned : .pin)
            }
            .buttonStyle(.borderless)
            .help(pinned ? "Unpin it" : "Pin it to the top of Files and Artifacts")
            ProjectPicker(project: item?.project, empty: "No project") { model.setProject(of: route, $0) }
            TagList(tags: item?.tags ?? []) { model.setTags(of: route, $0) }
        }
        .kitType(.callout)
    }
}

/// Link to Task…: the tasks whose title or number has what the user types, open ones first; ↑ ↓ move, Return or a click links.
struct TaskFinder: View {
    let pick: (Int) -> Void
    @Environment(AppModel.self) private var model
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            PickList(prompt: "Find a task by title or number", query: $query, items: Self.matches(model, query: query),
                     empty: "No task matches “\(query)”.", anchor: "task-finder", rowAnchor: { "task-finder-match:\($0.key)" },
                     pick: { pick($0.id) }) { TaskPickRow(task: $0) }
        }
        .padding(Space.md)
        .frame(width: Metric.sheetWidth)
    }

    /// Open tasks before done ones, newest first; a number finds its task by key.
    static func matches(_ model: AppModel, query: String) -> [TaskItem] {
        let text = query.trimmingCharacters(in: .whitespaces)
        let number = Int(text.uppercased().replacingOccurrences(of: "T-", with: ""))
        let hits = model.tasks.filter { task in
            text.isEmpty || task.id == number || "\(task.key) \(task.title)".localizedStandardContains(text)
        }
        return hits.sorted { ($0.id == number ? 0 : 1, $0.status == .done ? 1 : 0, -$0.id) < ($1.id == number ? 0 : 1, $1.status == .done ? 1 : 0, -$1.id) }
            .prefix(Self.shown).map { $0 }
    }

    static let shown = 40
}
