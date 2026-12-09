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
                    Grid.form {
                        GridRow {
                            FormLabel("Name")
                            TextField("Session name", text: Binding(get: { draft.name }, set: { model.startDraft?.name = $0 }))
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { model.startFromDraft() }
                                .uiTestAnchor("start-name")
                        }
                        GridRow {
                            FormLabel("Folder")
                            PopUp("Folder", selection: Binding(get: { draft.folder }, set: { value in
                                if value == Self.other { choose() } else { model.startDraft?.folder = value }
                            }), fills: true) {
                                ForEach(folders(draft), id: \.self) { Text(($0 as NSString).abbreviatingWithTildeInPath).tag($0) }
                                Divider()
                                Text("Choose…").tag(Self.other)
                            }
                            .labelsHidden()
                            .uiTestAnchor("start-folder")
                            .frame(width: Metric.startPicker, alignment: .leading)
                        }
                        GridRow {
                            FormLabel("Role")
                            HStack(spacing: Space.md) {
                                rolePicker(draft)
                                hint(model.role(named: draft.role).map { $0.line.isEmpty ? "No line yet." : $0.line } ?? "No role: its first message says what to do.")
                            }
                        }
                        GridRow {
                            FormLabel("Model")
                            HStack(spacing: Space.md) {
                                ModelPickers(model: draft.model, effort: draft.effort, anchor: "start", fills: true) { picked, effort in
                                    model.startDraft?.model = picked
                                    model.startDraft?.effort = effort
                                    model.startDraft?.modelChosen = true
                                }
                                .frame(width: Metric.startPicker, alignment: .leading)
                                hint(draft.modelChosen ? "Picked for this session." : draft.role == nil ? "Claude Code’s own." : "Its role’s.")
                            }
                        }
                        GridRow {
                            FormLabel("Parent")
                            HStack(spacing: Space.md) {
                                sessionPicker("Parent", none: "None: at the top level", selection: draft.parent,
                                              rows: model.startParentRows, picks: \.isRunning, anchor: "start-parent") { model.setStartParent($0) }
                                hint(model.windowTTY(forChildOf: draft.parent) == nil ? "It opens in a new Ghostty tab." : "It opens in that session’s Ghostty window.")
                            }
                        }
                        GridRow {
                            FormLabel("History")
                            HStack(spacing: Space.md) {
                                sessionPicker("History", none: "None", selection: draft.history, rows: model.sessionRows,
                                              anchor: "start-history") { model.startDraft?.history = $0 }
                                hint("Starts with that session’s conversation so far.")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("First message").kitType(.groupLabel).foregroundStyle(.secondary)
                        MarkdownField(text: Binding(get: { model.startDraft?.message ?? "" }, set: { model.startDraft?.message = $0 }),
                                      focusOnAppear: true, minHeight: Metric.messageEditor,
                                      submit: { model.startFromDraft() }, cancel: { model.back() })
                            .uiTestAnchor("start-message")
                        Text("Sent as the first prompt, after HQ’s line and its role’s text; the task stays as it is.")
                            .kitType(.secondary).foregroundStyle(.secondary)
                    }
                }
            } buttons: {
                FormButtons(title: "Start", ready: !draft.name.trimmingCharacters(in: .whitespaces).isEmpty, anchor: "start-button",
                            help: model.windowTTY(forChildOf: draft.parent).flatMap { _ in model.session(draft.parent) }
                                .map { "Start the session in \($0.name)’s Ghostty window (⌘Return)" } ?? "Start the session in a new Ghostty tab (⌘Return)") {
                    model.startFromDraft()
                }
            }
            .frame(maxWidth: Metric.pageWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// A pop-up's tag for its last item: Choose… a folder, Edit Roles….
    private static let other = "\u{0}other"

    private func hint(_ text: String) -> some View {
        Text(text).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(text)
    }

    /// None, the roles each with its color, Edit Roles… (Roles over the form; Back returns).
    private func rolePicker(_ draft: StartDraft) -> some View {
        PopUp("Role", selection: Binding(get: { model.role(named: draft.role)?.name ?? "" }, set: { value in
            if value == Self.other { model.openRoles(draft.role, push: true) } else { model.setStartRole(value.isEmpty ? nil : value) }
        }), fills: true) {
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

    /// None, then sessions with their faces, each team's stepped in under its top card; one it `picks` not is a heading.
    private func sessionPicker(_ title: String, none: String, selection: String?, rows: [(session: SessionItem, depth: Int)],
                               picks: @escaping (SessionItem) -> Bool = { _ in true }, anchor: String,
                               set: @escaping (String?) -> Void) -> some View {
        let picked = model.session(selection)
        let shown = rows + (picked.map { picked in rows.contains { $0.session.id == picked.id } ? [] : [(picked, 0)] } ?? [])
        return PopUp(title, selection: Binding(get: { picked?.id ?? "" }, set: { set($0.isEmpty ? nil : $0) }), fills: true) {
            Text(none).tag("")
            Divider()
            ForEach(shown, id: \.session.id) { row in
                Label { Text(row.session.name) } icon: { Image(nsImage: MenuBarMenu.face(row.session, depth: row.depth)) }
                    .tag(row.session.id)
                    .disabled(!picks(row.session))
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
