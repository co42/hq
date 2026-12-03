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

    var body: some View {
        if let task = model.task(id) {
            // The top as Things and Linear draw it (2026-11-11): the status glyph at the title's left, its project and tags on
            // one line, then what blocks it (T-760); then the groups by use, each one's action at the end of its label line.
            ModalPage {
                VStack(alignment: .leading, spacing: Space.xs) {
                    placeLine(task)
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        StatusButton(id: id, status: task.status)
                        TextField("New task", text: $title, axis: .vertical) // lint: ok a title wraps; it is not markdown
                            .textFieldStyle(.plain)
                            .kitType(.pageTitle)
                            .accessibilityLabel("Title")
                            .lineLimit(1...4)
                            .focused($titleFocused)
                            .onSubmit { commitTitle() }
                            .onChange(of: titleFocused) { if titleFocused { titleBase = title } else { commitTitle() } }
                            .onAppear { title = task.title }
                            .onChange(of: task.title) { if !titleFocused { title = task.title } }
                            .oneLine($title)
                            .uiTestAnchor("modal-title")
                    }
                }
                // A story's progress, as on its header.
                if !model.taskTree.children(of: id).isEmpty { StorySummary(id: id).frame(height: Metric.storyLine) }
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

    /// Its key, and a subtask's parent as a link to it, over this window (Back returns); the glyph says the rest.
    @ViewBuilder
    private func placeLine(_ task: TaskItem) -> some View {
        HStack(spacing: Space.xs) {
            KeyLabel(key: task.key)
            if let parent = model.task(task.parent) {
                Text("Subtask of").padding(.leading, Space.xs)
                KeyLabel(key: parent.key)
                Button(parent.title.isEmpty ? "New task" : parent.title) { model.open(.task(parent.id), push: true) }
                    .buttonStyle(.link)
                    .lineLimit(1)
                    .help("Open \(parent.key)")
                    .uiTestAnchor("modal-parent")
            }
        }
        .kitType(.secondary)
        .foregroundStyle(.secondary)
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

/// The card a new subtask is typed in, as the list's new task card: dashed until typed in, then a card with its ring
/// (2026-11-10). Return adds it and keeps the card for the next; ↑ goes to the last subtask; Escape closes the window.
private struct NewSubtaskCard: View {
    let id: Int
    @Environment(AppModel.self) private var model
    @State private var typing = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        HStack(spacing: Space.sm) {
            KitIcon.addTask.image.foregroundStyle(Ink.accent).frame(width: Metric.glyphSlot).accessibilityHidden(true)
            NewSubtaskField(id: id, model: model, focus: model.newSubtaskFocus == id, typing: $typing)
        }
        .padding(.leading, Metric.cardPadding + TaskCell.faceSlot)
        .padding(.trailing, Metric.cardPadding)
        .frame(maxWidth: .infinity, minHeight: Metric.outlineQuick, maxHeight: Metric.outlineQuick, alignment: .leading)
        .background { if typing { shape.fill(Ink.card) } }
        .overlay {
            if typing {
                shape.strokeBorder(Ink.accent, lineWidth: Metric.selectionRing)
            } else {
                shape.strokeBorder(Ink.newCardLine, style: StrokeStyle(lineWidth: 1, dash: Metric.newCardDash))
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
            .font: KitType.title.nsFont, .foregroundColor: Ink.secondaryTextNS,
        ])
        field.setAccessibilityLabel("New Subtask")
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
                control.stringValue = ""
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
            ForEach(TaskStatus.allCases) { choice in
                Button(choice.title) { model.setStatus(id, choice) }
            }
        } label: {
            TaskGlyph(status: status).scaleEffect(1.25)
        } primaryAction: {
            model.nextStatus([id])
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverPlate(.circle, outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset))
        .help("\(status.title): click for the next status, hold for the list")
        .accessibilityLabel("Status: \(status.title)")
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
        .accessibilityLabel(editing ? "Done" : "Edit")
        .help(editing ? "Save the description (Escape or ⌘Return); ⌘Z undoes" : "Edit the description in markdown, or double-click it")
        .uiTestAnchor("modal-edit-description")
    }
}

/// After… at the end of the related tasks' label: its picker. Block… and Blocked By… are in the Blocked row (T-760).
private struct RelationActions: View {
    let id: Int
    @Environment(AppModel.self) private var model
    @State private var picking: HoldPicker.Kind?

    var body: some View {
        let task = model.task(id)
        let done = task?.status == .done
        button("After…", .after, help: "A task it comes after: the order you mean, nothing moves")
            .disabled(done)
        .popover(item: $picking, arrowEdge: .bottom) { kind in HoldPicker(task: id, kind: kind) { picking = nil }.environment(model) }
    }

    private func button(_ title: String, _ kind: HoldPicker.Kind, help: String) -> some View {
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
            ForEach(ids, id: \.self) { other in row(other, remove: remove) }
        }
    }

    private func row(_ other: Int, remove: ((Int) -> Void)?) -> some View {
        HStack(spacing: Space.sm) {
            if let task = model.task(other) {
                TaskGlyph(status: task.status)
                KeyLabel(key: task.key)
                Text(task.title.isEmpty ? "New task" : task.title)
                    .foregroundStyle(task.status == .done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if task.status == .done { Text("Done").kitType(.secondary).foregroundStyle(.secondary) }
            } else {
                Text("T-\(other), deleted").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let remove {
                Button("Remove", icon: .close) { remove(other) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .frame(width: Metric.rowAction, height: Metric.rowAction)
                    .hoverPlate(.chip)
                    .help("Take this link off")
            }
        }
        .kitType(.title)
        .padding(.horizontal, Space.md)
        .frame(height: Metric.boxRow)
        .selectOpen(ModalRoute.task(other).selectionKey) { model.open(.task(other), push: true) }
        .uiTestAnchor("relation:\(other)")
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
                        editing: MarkdownEditing(isOn: model.modalEditingDescription, draft: $model.descriptionDraft, label: "Description",
                                                 begin: { point in edit(at: point) }, commit: { model.saveModalEdits() },
                                                 cancel: { model.saveModalEdits() }, end: { model.saveModalEdits() }),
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
                    SessionFace(session, size: Metric.faceRow + Space.xs)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.name).kitType(.titleStrong).lineLimit(1)
                        Text(session.reason ?? session.status.title)
                            .kitType(.secondary)
                            .foregroundStyle(session.status.needsYou ? AnyShapeStyle(session.status.state == .failed ? Ink.failedText : Ink.needsYouText) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: 240, alignment: .leading)
                }
            .selectOpen(ModalRoute.session(session.id).selectionKey) { model.open(.session(session.id), push: true) }
            if let unlink {
                Button("Unlink", icon: .close, action: unlink)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .hoverPlate(.chip, outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset))
                    .help("Unlink this session from the task")
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .surface(radius: Radius.row)
    }
}

/// Outputs as rows: kind or face, title, kind and time; under a task, × unlinks what was linked by hand.
struct OutputRows: View {
    let routes: [ModalRoute]
    var task: Int?
    @Environment(AppModel.self) private var model

    var body: some View {
        ModalBox {
            ForEach(routes, id: \.self) { route in
                HStack(spacing: Space.sm) {
                        kindIcon(route).uiTestAnchor("kind-icon:\(route.selectionKey)")
                        if let maker = model.maker(of: route) { SessionFace(maker, size: Metric.faceChip) }
                        Text(model.title(of: route))
                            .lineLimit(1)
                            .truncationMode(route.isWeb ? .middle : .tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(LineCut.wrap(model.title(of: route)))
                        if case .github(let url) = route, let item = model.githubItem(url) { PRMark(item: item) }
                        Text(detail(route)).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1)
                        if case .github(let url) = route { OpenOnGitHubButton(url: url) }
                        if let task, model.isLinked(route, to: task) {
                            Button("Unlink", icon: .close) { model.unlink(route, from: task) }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .frame(width: Metric.rowAction, height: Metric.rowAction)
                                .hoverPlate(.chip)
                                .help("Unlink it from the task")
                        }
                    }
                    .kitType(.title)
                    .padding(.horizontal, Space.md)
                    .frame(height: Metric.boxRow)
                .selectOpen(route.selectionKey) { model.open(route, push: true) }
                .contextMenu { if let task { LinkMenu(route: route, task: task) } }
                .uiTestAnchor("row:\(route.selectionKey)")
            }
        }
    }

    @ViewBuilder
    private func kindIcon(_ route: ModalRoute) -> some View {
        switch route {
        case .github(let url): GitHubStateIcon(url: url, item: model.githubItem(url))
        case .file: KitIcon.file.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot).accessibilityLabel("File")
        case .artifact: KitIcon.artifact.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot).accessibilityLabel("Artifact")
        case .web: KitIcon.link.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot).accessibilityLabel("Web page")
        case .slack: KitIcon.slack.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot).accessibilityLabel("Slack")
        default: EmptyView()
        }
    }

    private func detail(_ route: ModalRoute) -> String {
        switch route {
        case .file(let id): "File · " + (model.file(id)?.modified.formatted(.relative(presentation: .named)) ?? "")
        case .artifact(let url): "Artifact · " + (model.artifacts.first { $0.id == url }?.published.formatted(.relative(presentation: .named)) ?? "")
        // A PR says where it stands, as on the task's card: "PR · Approved · 2 hours ago" (T-393).
        case .github(let url): githubDetail(url, model.githubItem(url))
        case .web: "Link · opens in the browser"
        case .slack: "Slack · opens in Slack"
        default: ""
        }
    }

    /// Its kind, then its status and time once GitHub brought it.
    private func githubDetail(_ url: String, _ item: GitHubItem?) -> String {
        [GitHubStateIcon.isIssue(url, item) ? "Issue" : "PR", item.flatMap(GitHubStateIcon.status)?.word,
         item?.updatedAt.formatted(.relative(presentation: .named))].compactMap(\.self).joined(separator: " · ")
    }
}

/// Link…: a task, a file, an artifact, a PR or an issue to link to the task, searched as the user types, or a pasted address.
struct LinkButton: View {
    let task: Int
    @State private var shown = false

    var body: some View {
        Button("Link…") { shown = true }
            .help("Link a task, a file, an artifact, a pull request or a web page to this task")
            .popover(isPresented: $shown, arrowEdge: .bottom) { LinkPicker(task: task) { shown = false } }
            .uiTestAnchor("link-button")
    }
}

/// Search, or paste a link: the matches as the user types, ↑ ↓ or the pointer to move, Return or a click to link one.
/// For a task, it links there; for a form being written (New Task…, New Reminder…), `pick` takes it.
struct LinkPicker: View {
    var task: Int?
    /// A form's links so far: not offered again.
    var linked: [ModalRoute] = []
    var pick: ((ModalRoute) -> Void)?
    let done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    init(task: Int, done: @escaping () -> Void) {
        self.task = task
        self.done = done
    }

    init(linked: [ModalRoute], pick: @escaping (ModalRoute) -> Void, done: @escaping () -> Void) {
        self.linked = linked
        self.pick = pick
        self.done = done
    }

    var body: some View {
        let matches = Array((task.map { Self.matches(model, task: $0, query: query) } ?? Self.matches(model, query: query, leaving: Set(linked)))
            .prefix(Self.shown))
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Search, or paste a link", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onChange(of: query) { index = 0 }
                .onKeyPress(.downArrow) { index = min(index + 1, max(matches.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                .uiTestAnchor("link-picker")
                .onSubmit { if matches.indices.contains(index) { choose(matches[index]) } }
            ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element) { position, route in
                        Button { choose(route) } label: {
                            HStack(spacing: Space.sm) {
                                Group {
                                    switch route {
                                    case .github(let url): GitHubStateIcon(url: url, item: model.githubItem(url))
                                    case .file: KitIcon.file.image.foregroundStyle(.secondary)
                                    case .task(let id): if let task = model.task(id) { TaskGlyph(status: task.status) }
                                    case .web: KitIcon.link.image.foregroundStyle(.secondary)
                                    case .slack: KitIcon.slack.image.foregroundStyle(.secondary)
                                    case .artifact: KitIcon.artifact.image.foregroundStyle(.secondary)
                                    default: EmptyView()
                                    }
                                }
                                .frame(width: Metric.glyphSlot)
                                Text(Self.name(route, model)).kitType(.title).lineLimit(1)
                                if case .github(let url) = route, let item = model.githubItem(url) { PRMark(item: item) }
                                Spacer(minLength: 0)
                                Text(Self.kind(route, model)).kitType(.meta).foregroundStyle(.secondary)
                            }
                            .pickerLine(highlighted: position == index)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(position == index ? .isSelected : [])
                        .onHover { if $0 { index = position } }
                        .id(position)
                        .uiTestAnchor("link-match:\(route.selectionKey)")
                    }
                    if matches.isEmpty {
                        Text(query.isEmpty ? "Nothing left to link." : "No match for “\(query)”.")
                            .kitType(.callout).foregroundStyle(.secondary).padding(Space.xs)
                    }
                }
                .uiTestAnchors()
            }
            .onChange(of: index) { scroller.scrollTo(index) }
            }
            .frame(height: Metric.linkPicker)
        }
        .padding(Space.md)
        .frame(width: Metric.sheetWidth)
        .onInWindow { focused = true }
    }

    static let shown = 40

    /// What a task can link: not itself, nothing linked already.
    static func matches(_ model: AppModel, task: Int, query: String) -> [ModalRoute] {
        matches(model, query: query) { $0 == .task(task) || model.isLinked($0, to: task) }
    }

    /// What a form being written can link: not what it links already.
    static func matches(_ model: AppModel, query: String, leaving linked: Set<ModalRoute>) -> [ModalRoute] {
        matches(model, query: query) { linked.contains($0) }
    }

    /// A pasted address first (T-298); then the task a key names; then tasks, files, artifacts, PRs and issues whose title
    /// (or key, or PR reference) has the query, newest first. Tasks only once something is typed.
    private static func matches(_ model: AppModel, query: String, leaving: (ModalRoute) -> Bool) -> [ModalRoute] {
        let text = query.trimmingCharacters(in: .whitespaces)
        func hit(_ words: String) -> Bool { text.isEmpty || words.localizedStandardContains(text) }
        var routes: [ModalRoute] = []
        if let url = URL(string: text), url.scheme == "https" || url.scheme == "http", url.host() != nil {
            routes.append(model.artifacts.first { $0.id == url }.map { .artifact($0.id) }
                          ?? (GitHubLinks.isItem(text) ? .github(text) : SlackLink.isLink(text) ? .slack(text) : .web(text)))
        }
        if text.uppercased().hasPrefix("T-") || Int(text) != nil, let id = TaskItem.key(text), model.task(id) != nil { routes.append(.task(id)) }
        let tasks = text.isEmpty ? [] : model.tasks.filter { $0.status != .done }.sorted { $0.modified > $1.modified }
            .filter { hit("\($0.key) \($0.title)") }.map { ModalRoute.task($0.id) }
        let files = model.files.sorted { $0.modified > $1.modified }.filter { hit($0.title) }.map { ModalRoute.file($0.id) }
        let artifacts = model.artifacts.sorted { $0.published > $1.published }.filter { hit($0.title) }.map { ModalRoute.artifact($0.id) }
        let github = (model.github?.items ?? []).filter { $0.state == .open || $0.state == .draft }
            .sorted { $0.updatedAt > $1.updatedAt }.filter { hit("\($0.title) \($0.reference)") }.map { ModalRoute.github($0.url) }
        var seen = Set<ModalRoute>()
        return (routes + tasks + files + artifacts + github).filter { !leaving($0) && seen.insert($0).inserted }
    }

    static func name(_ route: ModalRoute, _ model: AppModel) -> String {
        if case .task(let id) = route, let task = model.task(id) { return "\(task.key) \(task.title)" }
        return model.title(of: route)
    }

    static func kind(_ route: ModalRoute, _ model: AppModel) -> String {
        switch route {
        case .task: "Task"
        case .file: "File"
        case .artifact: "Artifact"
        case .github(let url): model.githubItem(url).map { "\($0.kind == .issue ? "Issue" : "PR") · \($0.reference)" } ?? ItemLine.github(url).map { "\($0.kind) · \($0.key)" } ?? "Link"
        case .web: "Link"
        case .slack: "Slack"
        default: ""
        }
    }

    private func choose(_ route: ModalRoute) {
        if let task { model.link(route, to: task) } else { pick?(route) }
        done()
    }
}

