import AppKit
import HQKit
import SwiftUI
// MARK: Start a session

struct StartSessionForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let draft = model.startDraft {
            FormLayout(padding: Space.xxl) {
                VStack(alignment: .leading, spacing: Space.lg) {
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.lg, verticalSpacing: Space.md) {
                        GridRow {
                            label("Name")
                            TextField("Session name", text: Binding(get: { draft.name }, set: { model.startDraft?.name = $0 }))
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { model.startFromDraft() }
                                .uiTestAnchor("start-name")
                        }
                        GridRow {
                            label("Folder")
                            Picker("Folder", selection: Binding(get: { draft.folder }, set: { value in
                                if value == Self.other { choose() } else { model.startDraft?.folder = value }
                            })) {
                                ForEach(folders(draft), id: \.self) { Text(($0 as NSString).abbreviatingWithTildeInPath).tag($0) }
                                Divider()
                                Text("Choose…").tag(Self.other)
                            }
                            .labelsHidden()
                            .uiTestAnchor("start-folder")
                            .frame(width: Metric.startPicker, alignment: .leading)
                        }
                        GridRow {
                            label("Role")
                            HStack(spacing: Space.md) {
                                rolePicker(draft)
                                hint(model.role(named: draft.role).map { $0.line.isEmpty ? "No line yet." : $0.line } ?? "No role: its first message says what to do.")
                            }
                        }
                        GridRow {
                            label("Model")
                            HStack(spacing: Space.md) {
                                ModelPickers(model: draft.model, effort: draft.effort, anchor: "start") { picked, effort in
                                    model.startDraft?.model = picked
                                    model.startDraft?.effort = effort
                                    model.startDraft?.modelChosen = true
                                }
                                .frame(width: Metric.startPicker, alignment: .leading)
                                hint(draft.modelChosen ? "Picked for this session." : draft.role == nil ? "Claude Code’s own." : "Its role’s.")
                            }
                        }
                        GridRow {
                            label("Parent")
                            HStack(spacing: Space.md) {
                                sessionPicker("Parent", none: "None: at the top level", selection: draft.parent,
                                              sessions: model.sessionRows.map(\.session).filter(\.isRunning), anchor: "start-parent") { model.setStartParent($0) }
                                hint(model.windowTTY(forChildOf: draft.parent) == nil ? "It opens in a new Ghostty tab." : "It opens in that session’s Ghostty window.")
                            }
                        }
                        GridRow {
                            label("History")
                            HStack(spacing: Space.md) {
                                sessionPicker("History", none: "None", selection: draft.history, sessions: model.sessionRows.map(\.session),
                                              anchor: "start-history") { model.startDraft?.history = $0 }
                                hint("Starts with that session’s conversation so far.")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("First message").kitType(.groupLabel).foregroundStyle(.secondary)
                        MarkdownField(text: Binding(get: { model.startDraft?.message ?? "" }, set: { model.startDraft?.message = $0 }),
                                      label: "First message", focusOnAppear: true, minHeight: Metric.messageEditor,
                                      submit: { model.startFromDraft() }, cancel: { model.closeModal() })
                            .uiTestAnchor("start-message")
                        Text("Sent as the first prompt, after HQ’s line and its role’s text; the task stays as it is.")
                            .kitType(.secondary).foregroundStyle(.secondary)
                    }
                }
            } buttons: {
                HStack {
                    Spacer()
                    Button("Cancel") { model.closeModal() }
                    Button("Start") { model.startFromDraft() }
                        .mainButton()
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .help(model.windowTTY(forChildOf: draft.parent).flatMap { _ in model.session(draft.parent) }
                            .map { "Start the session in \($0.name)’s Ghostty window (⌘Return)" } ?? "Start the session in a new Ghostty tab (⌘Return)")
                        .uiTestAnchor("start-button")
                }
            }
            .frame(maxWidth: Metric.pageWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// A pop-up's tag for its last item: Choose… a folder, Edit Roles….
    private static let other = "\u{0}other"

    private func label(_ text: String) -> some View {
        Text(text).kitType(.callout).foregroundStyle(.secondary).frame(width: Metric.propertyLabel, alignment: .leading)
    }

    private func hint(_ text: String) -> some View {
        Text(text).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(text)
    }

    /// None, the roles each with its color, Edit Roles… (Roles over the form; Back returns).
    private func rolePicker(_ draft: StartDraft) -> some View {
        Picker("Role", selection: Binding(get: { model.role(named: draft.role)?.name ?? "" }, set: { value in
            if value == Self.other { model.openRoles(draft.role, push: true) } else { model.setStartRole(value.isEmpty ? nil : value) }
        })) {
            Text("None").tag("")
            Divider()
            ForEach(model.roles) { role in
                Label { Text(role.name) } icon: { Image(nsImage: role.color.swatch) }.tag(role.name)
            }
            Divider()
            Text("Edit Roles…").tag(Self.other)
        }
        .labelsHidden()
        // The control itself, before its column: the checks hold its leading edge to the name field's.
        .uiTestAnchor("start-role")
        .frame(width: Metric.startPicker, alignment: .leading)
        .background(Self.shows("start-role", model.role(named: draft.role)?.name ?? "None"))
    }

    /// None, then sessions with their faces, each team's under its top card.
    private func sessionPicker(_ title: String, none: String, selection: String?, sessions: [SessionItem], anchor: String,
                               set: @escaping (String?) -> Void) -> some View {
        let picked = model.session(selection)
        let shown = sessions + (picked.map { picked in sessions.contains { $0.id == picked.id } ? [] : [picked] } ?? [])
        return Picker(title, selection: Binding(get: { picked?.id ?? "" }, set: { set($0.isEmpty ? nil : $0) })) {
            Text(none).tag("")
            Divider()
            ForEach(shown) { session in
                Label { Text(session.name) } icon: { Image(nsImage: FaceArt.image(session.face, size: Metric.faceMenu, ended: !session.isRunning)) }
                    .tag(session.id)
            }
        }
        .labelsHidden()
        .uiTestAnchor(anchor)
        .frame(width: Metric.startPicker, alignment: .leading)
        .background(Self.shows(anchor, picked?.name ?? none))
    }

    /// What a pop-up shows, as an anchor of its own for the UI checks: SwiftUI draws the pop-up, AppKit can't read it.
    private static func shows(_ anchor: String, _ value: String) -> some View {
        Color.clear.uiTestAnchor("\(anchor)=\(value)").id(value)
    }

    private func folders(_ draft: StartDraft) -> [String] {
        var list = model.recentDirectories(for: draft.task)
        if !list.contains(draft.folder) { list.insert(draft.folder, at: 0) }
        return list
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { model.startDraft?.folder = url.path }
    }
}

extension AppModel {
    /// The sessions on the page in its order, each team's under its top card with its depth: the form's pop-ups, the menu
    /// bar's Focus ▸.
    var sessionRows: [(session: SessionItem, depth: Int)] {
        let tree = sessionTree
        return tree.roots.compactMap { session($0) }.flatMap { [($0, 0)] + team(of: $0.id, in: tree) }
    }

    /// The form's Parent: its folder follows, and its role, until the user picks one.
    func setStartParent(_ parent: SessionItem.ID?) {
        guard var draft = startDraft else { return }
        draft.parent = parent
        if let folder = session(parent)?.cwd { draft.folder = folder }
        if !draft.roleChosen { draft.role = siblingsRole(under: parent) }
        followRole(&draft)
        startDraft = draft
    }

    func setStartRole(_ role: String?) {
        guard var draft = startDraft else { return }
        draft.role = role
        draft.roleChosen = true
        followRole(&draft)
        startDraft = draft
    }

    /// The form's model and effort are its role's until the user picks them (T-446).
    func followRole(_ draft: inout StartDraft) {
        guard !draft.modelChosen else { return }
        let role = role(named: draft.role)
        (draft.model, draft.effort) = (role?.model, role?.effort)
    }
}
