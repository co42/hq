import AppKit
import HQKit
import SwiftUI
struct TaskModal: View {
    let id: Int
    @Environment(AppModel.self) private var model
    @State private var title = ""
    /// The title when the field took the keyboard: untouched, it writes nothing (a rename made meanwhile stays).
    @State private var titleBase = ""
    /// The subtasks' outline's width: the window's column.
    @State private var outlineWidth: CGFloat = 0
    @FocusState private var titleFocused: Bool
    /// Escape in the title, which HQ's key handling takes before the header's Close.
    @State private var titleEscape = UUID()

    var body: some View {
        if let task = model.task(id) {
            // The top as Things and Linear draw it (2026-11-11): the status glyph at the title's left, its project and tags on
            // one line, then what blocks it (T-760); then the groups by use, each one's action at the end of its label line.
            ModalPage {
                TaskPageTop(key: task.key, parent: model.task(task.parent).map { parent in
                    TaskPageTop.Parent(key: parent.key, title: parent.title) { model.open(.task(parent.id), push: true) }
                }, since: TaskAge(task, now: model.ageNow)?.words) {
                    StatusButton(id: id, status: task.status)
                } title: {
                    TextField("New task", text: $title, axis: .vertical) // lint: ok a title wraps; it is not markdown
                        .textFieldStyle(.plain)
                        .kitType(.pageTitle)
                        .lineLimit(1...4)
                        .focused($titleFocused)
                        .onSubmit { commitTitle() }
                        .onChange(of: titleFocused) { if titleFocused { titleBase = title } else { commitTitle() } }
                        .onAppear { title = task.title }
                        .onChange(of: task.title) { if !titleFocused { title = task.title } }
                        .oneLine($title)
                        // Escape ends the edit, the title kept, as a subtask's does; again, it closes the window.
                        .escapeDrops(titleEscape, while: titleFocused) { titleFocused = false }
                        .preference(key: OwnsEscape.self, value: titleFocused)
                        .uiTestAnchor("modal-title")
                }
                // A story's progress, as on its header.
                if !model.taskTree.children(of: id).isEmpty { StoryProgress(tally: model.taskFlow.tally(of: id)).frame(height: Metric.storyLine) }
                HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                    ProjectPicker(project: task.project) { model.setProject(id, $0) }
                    TagList(tags: task.tags) { model.setTags(id, $0) }
                }
                TaskBlockers(id: id)
                ModalGroup(title: "On it") { onIt(task) }
                ModalGroup(title: "Description") { DescriptionCard(id: id) } actions: { DescriptionAction(id: id) }
                // Its subtasks as the list shows them: the same cards, chips, fold, drag and keys (2026-11-10).
                ModalGroup(title: "Subtasks") { subtasks(task) }
                // What it waits on and what waits on it, and the tasks linked to it: the list shows them as chips and on
                // selection only (2026-11-10).
                ModalGroup(title: "Related tasks") { TaskRelations(id: id) } actions: { RelationActions(id: id) }
                ModalGroup(title: "Links") {
                    let outputs = model.outputs(ofTask: id).filter { $0.taskID == nil }
                    if !outputs.isEmpty { OutputRows(routes: outputs, task: id) }
                } actions: { LinkButton(task: id) }
            }
        }
    }

    private func commitTitle() {
        guard let task = model.task(id) else { return }
        // Return submits while the field keeps the keyboard: what's saved is the new base.
        guard title != titleBase else { return title = task.title }
        titleBase = title
        guard title != task.title else { return }
        model.setTitle(id, title)
        title = model.task(id)?.title ?? title
    }

    @ViewBuilder
    private func onIt(_ task: TaskItem) -> some View {
        let sessions = model.sessions(on: task.id, includeEnded: true)
        FlowLayout(spacing: Space.sm) {
            ForEach(sessions) { session in
                SessionChip(session: session) { model.unlink(task: id, session: session.id) }
            }
            if sessions.isEmpty {
                Text("No session on this task: Start Session… is at the top.").kitType(.callout).foregroundStyle(.secondary).frame(height: Metric.boxRow)
            }
        }
    }

    @ViewBuilder
    private func subtasks(_ task: TaskItem) -> some View {
        if !model.taskTree.children(of: id).isEmpty {
            TaskOutline(width: max(outlineWidth, 1), root: id)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { outlineWidth = $0 }
                .uiTestAnchor("subtask-outline")
        }
        NewSubtaskCard(id: id)
    }
}

/// A task window's top, live or archived: its key, a subtask's parent as a link over this window (Back returns), then its glyph
/// and title.
struct TaskPageTop<Glyph: View, Title: View>: View {
    struct Parent {
        let key: String
        let title: String
        let open: () -> Void
    }

    let key: String
    let parent: Parent?
    /// Since when it's in its status, in words (T-1120).
    var since: String?
    @ViewBuilder let glyph: Glyph
    @ViewBuilder let title: Title

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                KeyLabel(key: key)
                if let parent {
                    Text("Subtask of").padding(.leading, Space.xs)
                    KeyLabel(key: parent.key)
                    Button(parent.title.isEmpty ? "New task" : parent.title, action: parent.open)
                        .buttonStyle(.link)
                        .lineLimit(1)
                        .help("Open \(parent.key)")
                        .uiTestAnchor("modal-parent")
                }
                if let since { Text(numbers: "· \(since)", in: .secondary).lineLimit(1).layoutPriority(1).uiTestAnchor("modal-since") }
            }
            .kitType(.secondary)
            .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                glyph
                title
            }
        }
    }
}

/// The card a new subtask is typed in, as the list's new task card: dashed until typed in, then a card with its ring
/// (2026-11-10). Return adds it and keeps the card for the next; ↑ goes to the last subtask; Escape closes the window.
private struct NewSubtaskCard: View {
    let id: Int
    @Environment(AppModel.self) private var model
    @State private var typing = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        HStack(spacing: Space.sm) {
            KitIcon.addTask.image.foregroundStyle(Ink.accent).frame(width: Metric.glyphSlot)
            NewSubtaskField(id: id, model: model, focus: model.newSubtaskFocus == id, typing: $typing)
        }
        .padding(.leading, Metric.cardPadding + TaskCell.faceSlot(.line))
        .padding(.trailing, Metric.cardPadding)
        .frame(maxWidth: .infinity, minHeight: Metric.outlineQuick, maxHeight: Metric.outlineQuick, alignment: .leading)
        .background { if typing { shape.fill(Ink.card) } }
        .overlay {
            if typing {
                shape.strokeBorder(Ink.accent, lineWidth: Metric.selectionRing)
            } else {
                shape.strokeBorder(Ink.newCardLine, style: StrokeStyle(lineWidth: Metric.hairline, dash: Metric.newCardDash))
            }
        }
        .contentShape(shape)
        .onTapGesture { model.newSubtaskFocus = id }
        .uiTestAnchor("new-subtask")
    }
}

/// The new subtask's field, in AppKit as the page's new task field: its keys go to its delegate first.
private struct NewSubtaskField: NSViewRepresentable {
    let id: Int
    let model: AppModel
    /// Asked to take the keyboard: ↓ on the last subtask, or a click on the card.
    let focus: Bool
    @Binding var typing: Bool

    func makeNSView(context: Context) -> FocusField {
        let field = FocusField()
        field.onFocus = { [weak coordinator = context.coordinator] in coordinator?.parent.typing = true }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = KitType.title.nsFont
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.placeholderAttributedString = NSAttributedString(string: "New Subtask", attributes: [
            .font: KitType.title.nsFont, .foregroundColor: Ink.secondaryText.ns,
        ])
        field.identifier = NSUserInterfaceItemIdentifier("new-subtask-field")
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: FocusField, context: Context) {
        context.coordinator.parent = self
        guard focus else { return }
        DispatchQueue.main.async {
            if model.newSubtaskFocus == id { model.newSubtaskFocus = nil }
            field.window?.makeFirstResponder(field)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NewSubtaskField
        init(_ parent: NewSubtaskField) { self.parent = parent }

        func controlTextDidBeginEditing(_ notification: Notification) { parent.typing = true }
        func controlTextDidEndEditing(_ notification: Notification) { parent.typing = false }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let model = parent.model, id = parent.id
            if selector.breaksLine { return true }
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                let text = control.stringValue.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { return true }
                if let added = model.addSubtask(to: id) { model.setTitle(added.id, text) }
                (control as? NSTextField)?.replaceText("")
                return true
            case #selector(NSResponder.moveUp(_:)):
                OutlineCoordinator.scoped(id)?.selectLast()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                model.closeModal()
                return true
            default:
                return false
            }
        }
    }
}

/// The task window's status: the glyph the list draws, larger; a click moves it on, as on a card; its menu picks one.
private struct StatusButton: View {
    let id: Int
    let status: TaskStatus
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            StatusChoices(current: [status]) { model.setStatus(id, $0) }
        } label: {
            TaskGlyph(status: status).scaleEffect(Metric.pageGlyphScale)
        } primaryAction: {
            model.nextStatus([id])
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverPlate(.circle, outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset))
        .help("\(status.title): click for the next status, hold for the list")
        .uiTestAnchor("modal-status")
    }
}

/// Edit, or Done while the description is in its editor, at the end of the Description label (2026-11-11).
private struct DescriptionAction: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let editing = model.modalEditingDescription
        Button {
            if editing { model.saveModalEdits() } else { model.editorCaret = nil; model.beginModalDescription(id) }
        } label: {
            // One width for Edit and Done: the label line never moves.
            ZStack {
                Text("Edit").opacity(editing ? 0 : 1)
                Text("Done").opacity(editing ? 1 : 0)
            }
        }
        .help(editing ? "Save the description (Escape or ⌘Return); ⌘Z undoes" : "Edit the description in markdown, or double-click it")
        .uiTestAnchor("modal-edit-description")
    }
}

/// After… at the end of the related tasks' label: its picker. Block… and Blocked By… are in the Blocked row (T-760).
private struct RelationActions: View {
    let id: Int
    @Environment(AppModel.self) private var model
    @State private var picking: HoldKind?

    var body: some View {
        let task = model.task(id)
        let done = task?.status == .done
        button("After…", .after, help: "A task it comes after: the order you mean, nothing moves")
            .disabled(done)
        .popover(item: $picking, arrowEdge: .bottom) { kind in HoldPicker(task: id, kind: kind) { picking = nil }.environment(model) }
    }

    private func button(_ title: String, _ kind: HoldKind, help: String) -> some View {
        Button(title) { picking = kind }
            .help(help)
            .uiTestAnchor("relation-add:\(title)")
    }
}

/// What a task waits on and what waits on it, in its window (2026-11-10): the tasks it comes after, each removable, with After…
/// to add one; the tasks it blocks and that come after it; the tasks linked to it. What blocks it is in the Blocked row (T-760).
/// A click on a row opens that task.
private struct TaskRelations: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let task = model.task(id)
        let flow = model.taskFlow
        let linked = model.outputs(ofTask: id).compactMap(\.taskID)
        let none = (task?.after ?? []).isEmpty && flow.dependents(of: id, .blockedBy).isEmpty
            && flow.dependents(of: id, .after).isEmpty && linked.isEmpty
        if none {
            Text("No task comes before it, waits on it or is linked to it.").kitType(.callout).foregroundStyle(.secondary)
        } else {
            ModalBox {
                section("Comes after", task?.after ?? [], help: "The order you mean: nothing moves") { model.removeLink(id, .after, $0) }
                section("Blocks", flow.dependents(of: id, .blockedBy), help: "These can't go on until this one is done", remove: nil)
                section("Comes before", flow.dependents(of: id, .after), help: "These come after this one", remove: nil)
                section("Linked", linked, help: "Linked to this task") { model.unlink(.task($0), from: id) }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ ids: [Int], help: String, remove: ((Int) -> Void)?) -> some View {
        if !ids.isEmpty {
            Text(title).kitType(.groupLabel).foregroundStyle(.secondary)
                .padding(.horizontal, Space.md).padding(.top, Space.sm)
                .help(help)
            ForEach(ids, id: \.self) { other in TaskLine(id: other, anchor: "relation:\(other)", remove: remove.map { remove in { remove(other) } }) }
        }
    }
}

/// A task on one line in a window: glyph, key, title, Done once done, its age in its status; a click selects it, a
/// double-click opens it over the window, × takes it off (a task's relations, a session's Works on).
struct TaskLine: View {
    let id: Int
    let anchor: String
    var removeHelp = "Take this link off"
    var remove: (() -> Void)?
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.sm) {
            if let task = model.task(id) {
                TaskGlyph(status: task.status)
                KeyLabel(key: task.key)
                Text(task.title.isEmpty ? "New task" : task.title)
                    .foregroundStyle(task.status == .done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if task.status == .done { Text("Done").kitType(.secondary).foregroundStyle(.secondary) }
                if let since = TaskAge(task, now: model.ageNow) {
                    Text(verbatim: since.short).kitType(.meta).foregroundStyle(.secondary).fixedSize().help(since.help)
                }
            } else {
                Text(numbers: "T-\(id), deleted", in: .title).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let remove {
                RowIconButton("Remove", icon: .close, help: removeHelp, action: remove)
            }
        }
        .kitType(.title)
        .padding(.horizontal, Space.md)
        .frame(height: Metric.boxRow)
        .selectOpen(.task(id), push: true)
        .uiTestAnchor(anchor)
    }
}

/// The description in the modal: rendered, checkboxes tick in place, a double-click (or Edit on its label line) edits at the
/// spot. Editing swaps only the text for the editor, in the same place and width: nothing around it moves (T-368).
private struct DescriptionCard: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        MarkdownSurface(text: model.task(id)?.body ?? "", look: .compact, placeholder: "No description yet. Double-click to write one.",
                        toggle: { index in model.toggleCheckbox(id, at: index) },
                        editing: MarkdownEditing(isOn: model.modalEditingDescription, draft: $model.descriptionDraft,
                                                 begin: { point in edit(at: point) }, done: { model.saveModalEdits() },
                                                 end: { model.saveModalEdits() }),
                        anchors: MarkdownAnchors(text: "modal-description", editor: "modal-description-editor"))
    }

    /// Edits the description: the caret under a point of the rendered text, else at the end.
    private func edit(at point: CGPoint?) {
        model.editorCaret = point
        model.beginModalDescription(id)
    }
}

/// A session on a task: face, name and state; × unlinks it.
struct SessionChip: View {
    let session: SessionItem
    var unlink: (() -> Void)?
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                    SessionFace(session, size: Metric.faceListRow)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.name).kitType(.titleStrong).lineLimit(1)
                        Text(session.reason ?? session.status.title)
                            .kitType(.secondary)
                            .foregroundStyle(session.status.needsYou ? AnyShapeStyle(session.status.state == .failed ? Ink.danger.text.color : Ink.attention.text.color) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: Metric.rowDetailMax, alignment: .leading)
                }
            .selectOpen(.session(session.id), push: true)
            if let unlink {
                RowIconButton("Unlink", icon: .close, help: "Unlink this session from the task", action: unlink)
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .surface(radius: Radius.row)
    }
}

/// A task window's actions: Remind Me…, Copy, Focus its running session or Start Session…, then ⋯.
struct TaskActions: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.task(id) != nil {
            RemindMeButton(route: .task(id))
            CopyItemButton(route: .task(id))
            if let session = model.byImportance(model.sessions(on: id)).first(where: \.isRunning), session.tty != nil {
                Button("Focus") { model.open(session.id) }
                    .mainButton()
                    .help("Bring \(session.name)’s terminal forward")
                    .uiTestAnchor("task-main-action")
            } else {
                Button("Start Session…") { model.beginStart(task: id, push: true) }
                    .mainButton()
                    .help("Start a Claude session on this task (⌥⌘Return)")
                    .uiTestAnchor("task-main-action")
            }
            ModalMore(anchor: "task-more") { TaskMenu(ids: [id]) }
        }
    }
}
