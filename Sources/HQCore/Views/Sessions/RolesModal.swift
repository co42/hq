import AppKit
import HQKit
import SwiftUI

/// What has the keyboard in Roles: the page, whose keys pick a role, or the name or line being edited.
enum RolesFocus: Hashable { case page, field }

/// Roles (DESIGN.md §8, T-415): the list card beside the role picked, laid out like a File; stacked at 756 pt and narrower.
/// ↑ ↓ pick a role, ⌘E edits its text.
struct RolesModal: View {
    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 0
    @FocusState private var focus: RolesFocus?

    var body: some View {
        let sideBySide = width >= Metric.rolesSideBySide
        Group {
            if sideBySide {
                HStack(alignment: .top, spacing: Space.xxl) {
                    ScrollView { list.padding(.vertical, Space.xs).uiTestAnchors() }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: Metric.rolesList)
                    ScrollView {
                        detail
                            .frame(maxWidth: Metric.pageWidth, alignment: .leading)
                            .padding(.vertical, Space.xs)
                            .padding(.bottom, Space.xl)
                            .frame(maxWidth: .infinity)
                            .uiTestAnchors()
                    }
                }
                .padding(.horizontal, Space.xxl)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        list
                        detail
                    }
                    .padding(.horizontal, Space.xxl)
                    .padding(.vertical, Space.xs)
                    .padding(.bottom, Space.xl)
                    .uiTestAnchors()
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .focusable(model.roleEdit == nil)
        .focusEffectDisabled()
        .focused($focus, equals: .page)
        .onAppear {
            focus = .page
            model.readClaudeDefaults()
        }
        // One focus for the page and its field: the field takes it as it shows, the page once the edit ends.
        .onChange(of: model.roleEdit) { _, edit in
            if edit == nil { focus = .page }
        }
        .onKeyPress(.downArrow) { pick(1) }
        .onKeyPress(.upArrow) { pick(-1) }
        .preference(key: OwnsEscape.self, value: model.roleEdit != nil)
        .uiTestAnchor("roles-page")
    }

    private func pick(_ step: Int) -> KeyPress.Result {
        guard model.roleEdit == nil else { return .ignored }
        model.moveRoleSelection(by: step)
        return .handled
    }

    // MARK: The list

    private var list: some View {
        ModalBox(rows: true) {
            ForEach(model.roles) { role in
                RoleRow(role: role, selected: role.name == model.pickedRole?.name, active: focus == .page)
            }
            Button { model.addRole() } label: {
                Label("New Role", icon: .new)
                    .frame(maxWidth: .infinity, minHeight: Metric.boxRow, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Ink.accentRole.text)
            .kitType(.title)
            .padding(.horizontal, Space.sm)
            .help("Make a new role: name it, then write what a session with it gets")
            .uiTestAnchor("roles-new")
        }
    }

    // MARK: The role

    @ViewBuilder
    private var detail: some View {
        if let role = model.pickedRole {
            RoleDetail(role: role, focus: $focus)
        } else {
            ContentUnavailableView {
                Label("No Role Selected", icon: .roles)
            } description: {
                Text("Pick one, or make a New Role.")
            }
            .frame(maxWidth: .infinity, minHeight: Metric.messageEditor)
        }
    }
}

/// A role in the list: a tile in its color, its name over its line, how many open sessions have it.
private struct RoleRow: View {
    let role: RoleItem
    let selected: Bool
    let active: Bool
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let users = model.sessions(withRole: role.name).count
        // A click picks it, on the press: a row in this list does nothing more on a double-click.
        Button { model.pickRole(role.name) } label: {
            HStack(spacing: Space.md) {
                SectionTile(icon: .role, tint: role.color.base)
                VStack(alignment: .leading, spacing: 0) {
                    Text(role.name).kitType(.titleStrong).foregroundStyle(.primary).lineLimit(1)
                    Text(role.line.isEmpty ? "No line yet" : role.line)
                        .kitType(.secondary)
                        .foregroundStyle(role.line.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(users)")
                    .kitType(.meta)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Metric.pillPadding)
                    .frame(height: Metric.chipHeight)
                    .background(Ink.chipFill, in: Capsule())
                    .help("Open sessions with this role: \(users)")
            }
            .padding(.horizontal, Space.sm)
            .frame(minHeight: Metric.roleRow)
            .rowHighlight(selected: selected, hovering: hovering, active: active)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { RoleMenu(role: role) }
        .help(role.line.isEmpty ? role.name : "\(role.name): \(role.line)")
        .uiTestAnchor("role:\(role.name)")
    }
}

/// The role picked, laid out like a File: path and byline, its chip and who has it, its name and line, then its text.
private struct RoleDetail: View {
    let role: RoleItem
    var focus: FocusState<RolesFocus?>.Binding
    @Environment(AppModel.self) private var model

    var body: some View {
        let edit = model.roleEdit?.role == role.name ? model.roleEdit : nil
        let users = model.sessions(withRole: role.name)
        VStack(alignment: .leading, spacing: Space.xl) {
            // The name and its line first, then where it lives and who has it (T-451).
            VStack(alignment: .leading, spacing: Space.md) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if edit?.field == .name { field(edit, type: .pageTitle, prompt: "Role name") } else {
                        Text(role.name)
                            .kitType(.pageTitle)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(EditOnDoubleClick { _ in model.beginRoleEdit(.name) })
                            .help("Double-click to rename")
                            .uiTestAnchor("role-name")
                    }
                    if edit?.field == .line { field(edit, type: .title, prompt: "What it’s for, in one line") } else {
                        Text(role.line.isEmpty ? "What it’s for, in one line. Double-click to write it." : role.line)
                            .kitType(.title)
                            .foregroundStyle(role.line.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(EditOnDoubleClick { _ in model.beginRoleEdit(.line) })
                            .help("Double-click to edit")
                            .uiTestAnchor("role-line")
                    }
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text(byLine).kitType(.secondary).foregroundStyle(.secondary)
                    FlowLayout(spacing: Space.sm) {
                        RoleChip(role: role)
                            .contextMenu { RoleColorMenu(role: role) }
                            .help("Role: \(role.name). Right-click to change its color")
                            .uiTestAnchor("role-chip")
                        Text(users.isEmpty ? "No open session has it" : "Used by")
                            .kitType(.secondary)
                            .foregroundStyle(.secondary)
                            .padding(.leading, Space.xs)
                            .frame(height: Metric.chipHeight + Space.xs)
                        ForEach(users) { session in UsedBy(session: session) }
                    }
                    // What a session with it starts on, unless its form or `hq session new` says otherwise (T-446).
                    HStack(spacing: Space.sm) {
                        Text("Starts on").kitType(.secondary).foregroundStyle(.secondary)
                        ModelPickers(model: role.model, effort: role.effort, anchor: "role") { picked, effort in
                            model.changeRole(role.name, "Change Model") { ($0.model, $0.effort) = (picked, effort) }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text("What a session with this role gets").kitType(.groupLabel).foregroundStyle(.secondary)
                    Text("at start, on resume and after a compact").kitType(.secondary).foregroundStyle(.tertiary)
                }
                text(edit)
                limitWarning(edit?.field == .text ? edit?.text ?? role.text : role.text)
            }
            VStack(alignment: .leading, spacing: Space.md) {
                Divider()
                Text("Sessions get it after HQ’s line, which says who started them, and before their task and your first message. A change reaches a session with this role when it next starts, resumes or compacts.")
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .uiTestAnchor("role-page")
    }

    /// "hq/roles/Leader.md · Ships with HQ · Edited 2 days ago".
    private var byLine: String {
        var parts = ["hq/roles/\(role.name).md"]
        if role.builtin { parts.append("Ships with HQ") }
        if role.modified > .distantPast, !role.builtin || model.isChangedDefault(role) {
            parts.append("Edited " + model.ago(role.modified))
        }
        return parts.joined(separator: " · ")
    }

    /// The name or the line in its field: Return or leaving keeps it, Escape drops it.
    private func field(_ edit: RoleEdit?, type: KitType, prompt: String) -> some View {
        TextField(prompt, text: Binding(get: { model.roleEdit?.text ?? "" }, set: { model.roleEdit?.text = $0 }))
            .textFieldStyle(.plain)
            .kitType(type)
            .focused(focus, equals: .field)
            // Once its view is in the window: SwiftUI ignores focus for a field that isn't there yet.
            .onInWindow { focus.wrappedValue = .field }
            .onSubmit { model.finishRoleEdit() }
            .onExitCommand { model.escapeRoleEdit() }
            .onChange(of: focus.wrappedValue == .field) { _, has in
                guard !has, model.roleEdit == edit, let edit else { return }
                // What took the keyboard, and on which event: a front run saw the name edit end as it began (T-535).
                let event = NSApp.currentEvent?.type
                AppLog.write("roles: the \(edit.field) edit lost the keyboard to \(String(describing: focus.wrappedValue)) (event \(event.map { "\($0.rawValue)" } ?? "none"), responder \(NSApp.keyWindow?.firstResponder.map { "\(Swift.type(of: $0))" } ?? "none"))", to: "focus.log")
                model.finishRoleEdit()
            }
            .uiTestAnchor("role-field")
    }

    /// The text on its card; a double-click or ⌘E turns it into the editor in place, Escape, ⌘Return or leaving saves; its checkboxes
    /// tick (T-469 item 8).
    private func text(_ edit: RoleEdit?) -> some View {
        MarkdownSurface(text: role.text, look: .compact, placeholder: "What a session with this role should know and do. Double-click to write it.",
                        toggle: { index in model.toggleRoleCheckbox(role.name, at: index) },
                        editing: MarkdownEditing(isOn: edit?.field == .text,
                                                 draft: Binding(get: { model.roleEdit?.text ?? "" }, set: { model.roleEdit?.text = $0 }),
                                                 begin: { point in
                                                     model.editorCaret = point
                                                     model.beginRoleEdit(.text)
                                                 },
                                                 done: { model.finishRoleEdit() },
                                                 end: { if model.roleEdit?.field == .text { model.commitRoleEdit() } }),
                        anchors: MarkdownAnchors(text: "role-text", editor: "role-editor"))
    }

    /// Near the editor's limit, a word says so; past it, in red: Claude Code takes so much from a hook, HQ's line included.
    @ViewBuilder
    private func limitWarning(_ text: String) -> some View {
        let count = text.utf16.count
        let limit = AppModel.roleTextLimit
        if count >= limit * 9 / 10 {
            Text(count > limit
                 ? "\(count.formatted()) of \(limit.formatted()) characters: a session may get it cut. Claude Code takes \(AppModel.hookTextLimit.formatted()) from a hook, HQ’s line included."
                 : "\(count.formatted()) of \(limit.formatted()) characters: Claude Code takes \(AppModel.hookTextLimit.formatted()) from a hook, HQ’s line included.")
                .kitType(.secondary)
                .foregroundStyle(count > limit ? AnyShapeStyle(Ink.danger.text.color) : AnyShapeStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
                .uiTestAnchor("role-limit")
        }
    }
}

/// A session under "Used by": its face and name; a click selects it on the page.
private struct UsedBy: View {
    let session: SessionItem
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.revealSession(session.id) } label: {
            HStack(spacing: Space.xs) {
                SessionFace(session, size: Metric.faceChip, badged: false)
                Text(session.name).lineLimit(1).truncationMode(.tail)
            }
            .kitType(.secondary)
            .foregroundStyle(session.isRunning ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.leading, Space.xs)
            .padding(.trailing, Space.sm)
            .frame(height: Metric.chipHeight + Space.xs)
            .frame(maxWidth: Metric.linkedTaskMax)
            .background(Ink.neutralFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("\(session.name): select it on the page")
        .uiTestAnchor("role-user:\(session.id)")
    }
}

/// The Roles window's actions for the picked role, in a note's order: Copy, Edit, then ⋯; while it's edited, Cancel and Save.
struct RoleActions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let role = model.pickedRole {
            if model.roleEdit != nil {
                EditButtons(cancelHelp: "Drop the changes (Escape in a name or a line)",
                            saveHelp: "Save the changes (Return in a name or a line; Escape or ⌘Return in the text)", anchor: "role",
                            cancel: { model.cancelRoleEdit() }, save: { model.commitRoleEdit() })
            } else {
                CopyButton(text: { model.line(ofRole: role) }, title: "Copy", icon: .copy, done: "Copied",
                           help: "Copy \u{201C}\(model.line(ofRole: role))\u{201D}", anchor: "copy-item")
                Button("Edit") { model.beginRoleEdit(.text) }
                    .mainButton()
                    .help("Edit what a session with this role gets (⌘E)")
                    .uiTestAnchor("role-edit")
                ModalMore(anchor: "role-more") { RoleMenu(role: role) }
            }
        }
    }
}
