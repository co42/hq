import AppKit
import HQKit
import SwiftUI

/// The modal's text column: a readable width, centered, scrolling. Back to it from an expanded block, it's scrolled where
/// it was (T-490).
struct ModalPage<Content: View>: View {
    var width = Metric.pageWidth
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var model
    @Environment(\.modalRoute) private var route
    @State private var position = ScrollPosition(edge: .top)
    /// What shows of the content, and how far it scrolls: kept aside, so scrolling draws nothing again.
    @State private var shown = ScrollShown()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) { content }
                .frame(maxWidth: width, alignment: .leading)
                .padding(.horizontal, Space.xxl)
                .gridArea("modal-column", inset: Space.xxl, within: "modal")
                .padding(.vertical, Space.xl)
                .frame(maxWidth: .infinity)
                .coordinateSpace(.modalPage)
                .environment(\.revealInPage, PageReveal(scroll: reveal))
                .uiTestAnchors()
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollPlace.self) { ScrollPlace(offset: $0.contentOffset.y, reach: $0.contentSize.height - $0.containerSize.height, height: $0.containerSize.height) } action: { _, place in
            shown.place = place
            guard let route else { return }
            // Back to it: its first layout scrolls where it was, before anything new is kept.
            if model.restoreScroll == route {
                guard place.reach > 0 else { return }
                model.restoreScroll = nil
                if let target = model.pageOffsets[route] { position.scrollTo(y: min(target, place.reach)) }
                return
            }
            model.pageOffsets[route] = place.offset
        }
    }

    /// Scrolls to a rect of the content, centered, unless it shows already, clear of the find bar at the foot.
    private func reveal(_ rect: CGRect) {
        guard let place = shown.place else { return }
        let margin = Metric.findBarClearance
        guard rect.minY < place.offset || rect.maxY > place.offset + place.height - margin else { return }
        position.scrollTo(y: min(max(rect.midY - place.height / 2, 0), max(place.reach, 0)))
    }
}

/// How far a page is scrolled, how far it can be, and how tall it shows.
private struct ScrollPlace: Equatable {
    let offset: CGFloat
    let reach: CGFloat
    var height: CGFloat = 0
}

/// A page's last scroll place, kept outside SwiftUI's state: scrolling draws nothing again.
private final class ScrollShown {
    var place: ScrollPlace?
}

// MARK: Task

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

// MARK: Session

/// Rename… (T-905): the session's name edited where it shows, the keyboard in it, all of it selected. Return or leaving it
/// renames (a running session gets /rename typed), Escape drops the edit.
private struct SessionNameField: View {
    let session: SessionItem
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @FocusState private var typing: Bool
    @State private var held = false

    var body: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.plain)
            .kitType(.pageTitle)
            .oneLine($name)
            .focused($typing)
            .onSubmit { save() }
            .onExitCommand { model.renamingSession = nil }
            .preference(key: OwnsEscape.self, value: true)
            // Leaving it saves, once it has had the keyboard, while HQ is the active app: a background copy loses it on its own.
            .onChange(of: typing) { if typing { held = true } else if held, NSApp.isActive { save() } }
            .onAppear {
                name = session.name
                typing = true
            }
            // The accent outline 4 pt around it, as an edited description's: it reads as a field, the text where it was.
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Ink.accent).padding(-Space.xs).allowsHitTesting(false)
            }
            .accessibilityLabel("Name")
            .uiTestAnchor("session-name-field")
    }

    private func save() {
        guard model.renamingSession == session.id else { return }
        model.renamingSession = nil
        model.rename(session: session.id, to: name)
    }
}

struct SessionModal: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.session(id) {
            ModalPage {
                HStack(spacing: Space.lg) {
                    SessionFace(session, size: Metric.faceModal)
                        .task(id: id) { model.learnBackground(id) }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if model.renamingSession == id {
                            SessionNameField(session: session)
                        } else {
                            Text(session.name).kitType(.pageTitle).lineLimit(2)
                        }
                        Text(session.place).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: Space.sm) {
                            SessionStatePill(session: session, now: model.now, tall: true)
                                .uiTestAnchor("session-state")
                            // What it runs on, "Opus VH · 442k", while it runs (T-446, T-475); Model ▸, Effort ▸ and Role ▸ are in ⋯.
                            ModelChip(session: session, tall: true)
                                .uiTestAnchor("session-model")
                        }
                    }
                }
                // A prompt HQ holds always shows: the line of the one answered before never hides it.
                if model.prompt(of: id) == nil, let note = model.answerNotes[id] { answerNoteBox(note) } else if session.status.needsYou { needsYouBox(session) }
                if let ping = session.ping { pingBox(session, ping) }
                if session.isRunning, model.backgroundHandles[id] != nil {
                    Text("Running in the background (claude --bg), in no terminal of its own: Focus brings forward a Ghostty tab that shows it, when one does. Close Session stops it.")
                        .kitType(.callout).foregroundStyle(.secondary)
                } else if session.isRunning, let tty = session.tty, !session.inGhostty {
                    Text("Running in another terminal, \(tty): HQ can't bring it forward or close it.").kitType(.callout).foregroundStyle(.secondary)
                } else if session.isRunning, session.tty == nil {
                    Text("HQ doesn't know its terminal, so it can't bring it forward: it may run in an editor or the Claude app.")
                        .kitType(.callout).foregroundStyle(.secondary)
                }
                ModalGroup(title: "Works on") {
                    ModalBox {
                        let tasks = model.tasks(of: id)
                        ForEach(tasks) { task in
                            HStack(spacing: Space.sm) {
                                TaskGlyph(status: task.status)
                                Text(task.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    .selectOpen(ModalRoute.task(task.id).selectionKey) { model.open(.task(task.id), push: true) }
                                KeyLabel(key: task.key)
                                Button("Unlink", icon: .close) { model.unlink(task: task.id, session: id) }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(.secondary)
                                    .hoverPlate(.chip, outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset))
                                    .help("Unlink this task from the session")
                            }
                            .kitType(.title)
                            .padding(.horizontal, Space.md)
                            .frame(height: Metric.boxRow)
                        }
                        if tasks.isEmpty {
                            Text("On no task yet. Drop a task on its card.")
                                .kitType(.callout).foregroundStyle(.secondary)
                                .padding(.horizontal, Space.md).frame(height: Metric.boxRow)
                        }
                    }
                }
                // Its team: the sessions under it, as a task's Subtasks (T-411).
                let team = model.team(of: id)
                if !team.isEmpty {
                    ModalGroup(title: "Its sessions · \(team.count)") { TeamRows(rows: team) }
                }
                let outputs = model.outputs(ofSession: id)
                if !outputs.isEmpty {
                    ModalGroup(title: "Made and linked") { OutputRows(routes: outputs) }
                }
                if let message = session.lastMessage, !message.isEmpty {
                    ModalGroup(title: "Last message") {
                        MarkdownSurface(text: message, look: .compact)
                    }
                }
                ModalGroup(title: "Details") {
                    ModalBox {
                        if let role = model.role(named: session.role) {
                            DetailRow(label: "Role") {
                                Button { model.openRoles(role.name, push: true) } label: { RoleChip(role: role) }
                                    .buttonStyle(PlateButtonStyle(shape: .capsule))
                                    .help("\(role.name): open it in Roles")
                                    .uiTestAnchor("session-role")
                            }
                        }
                        if let parent = model.parentSession(of: id) {
                            DetailRow(label: "Started by") {
                                Button { model.open(.session(parent.id), push: true) } label: {
                                    HStack(spacing: Space.xs + 2) {
                                        SessionFace(parent, size: Metric.faceChip, badged: false)
                                        Text(parent.name).lineLimit(1)
                                    }
                                }
                                .buttonStyle(.link)
                                .help("Open \(parent.name)")
                                .accessibilityLabel("Started by \(parent.name)")
                                .uiTestAnchor("session-parent")
                            }
                        }
                        CopyableValue(label: "Directory", value: session.cwd)
                        if !session.branch.isEmpty { CopyableValue(label: "Branch", value: session.branch) }
                        CopyableValue(label: "Started", value: session.started.formatted(date: .abbreviated, time: .shortened))
                        CopyableValue(label: "Session ID", value: session.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func needsYouBox(_ session: SessionItem) -> some View {
        let failed = session.status.state == .failed
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(model.prompt(of: session.id)?.title ?? session.askTitle ?? session.status.title)
                .kitType(.titleStrong)
                .foregroundStyle(failed ? Ink.failedText : Ink.needsYouText)
            switch session.status.state {
            case .waiting(.question):
                if let prompt = model.prompt(of: session.id), prompt.kind == .question {
                    QuestionForm(prompt: prompt).id(prompt.id)
                } else {
                    if let question = session.question { MarkdownSurface(text: question).kitType(.title) }
                    ForEach(Array(session.options.enumerated()), id: \.offset) { index, option in
                        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                            Text("\(index + 1)").kitType(.meta).foregroundStyle(.secondary)
                            Text(option).kitType(.body)
                        }
                    }
                    if session.questionCount > 1 {
                        let more = session.questionCount - 1
                        Text(more == 1 ? "And 1 more question." : "And \(more) more questions.")
                            .kitType(.secondary).foregroundStyle(.secondary)
                    }
                }
            case .waiting(.plan):
                if let prompt = model.prompt(of: session.id), prompt.kind == .plan {
                    PlanForm(prompt: prompt).id(prompt.id)
                } else if let path = session.planPath {
                    Group {
                        if let plan = model.diskTexts[path]?.text {
                            MarkdownSurface(text: plan)
                                .padding(Space.md)
                                .background(Ink.editor, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                        } else {
                            LoadingLine(title: "Loading the plan…")
                        }
                    }
                    .task(id: session.status.since) {
                        await model.readDiskText(path, version: session.status.since) { (try? String(contentsOfFile: $0, encoding: .utf8)) ?? "" }
                    }
                }
            case .waiting(.permission):
                if let prompt = model.prompt(of: session.id), prompt.kind == .permission {
                    PermissionForm(prompt: prompt).id(prompt.id)
                } else {
                    if let detail = session.toolDetail { Text(detail).kitType(.body).foregroundStyle(.secondary) }
                    if let input = session.toolInput { CodeBlock(text: input, copies: true) }
                }
            case .failed:
                Text("Nothing is lost: resume the session to carry on.").kitType(.callout).foregroundStyle(.secondary)
            default:
                EmptyView()
            }
            if failed {
                Text("Answer in its terminal: Focus.").kitType(.secondary).foregroundStyle(.secondary)
            } else if model.prompt(of: session.id) == nil, !model.awaitsHandOver {
                // HQ doesn't hold it: why, and the way to the terminal that does (T-985). A held form says nothing of the
                // terminal: the header's Focus reaches it. Just launched, nothing yet: its hook may bring it back (T-990).
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text(model.unheld[session.id]?.line ?? "Answer it in its terminal.")
                        .kitType(.secondary).foregroundStyle(.secondary)
                        .uiTestAnchor("answer-unheld")
                    Spacer(minLength: 0)
                    Button("Focus") { model.open(session.id) }
                        .help("Bring its terminal forward, to answer there")
                }
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(glow: failed ? Ink.failed : Ink.needsYou)
    }

    /// After an answer from HQ, until its turn ends (T-976).
    private func answerNoteBox(_ note: AnswerNote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            switch note {
            case .sent(let line):
                Text("Sent").kitType(.titleStrong)
                Text(line).kitType(.title).foregroundStyle(.secondary).lineLimit(2)
            case .late:
                Text("Answered in the terminal").kitType(.titleStrong)
                Text("Nothing was sent from HQ.").kitType(.title).foregroundStyle(.secondary)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .uiTestAnchor("answer-note-line")
    }

    /// Its ping, while it waits on the user (T-893): when, its words in full, what it links; Done once it no longer holds.
    @ViewBuilder
    private func pingBox(_ session: SessionItem, _ ping: SessionPing) -> some View {
        let routes = ping.links.compactMap(ModalRoute.init(noticeKey:)).filter { $0 != .session(session.id) }
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text("Pinged \(AppModel.ago(ping.at, now: model.now))")
                    .kitType(.titleStrong)
                    .foregroundStyle(Ink.needsYouText)
                Spacer(minLength: 0)
                Button("Done") { model.readPings(of: session.id, by: "its window") }
                    .buttonStyle(PlateButtonStyle(shape: .capsule, outset: CGSize(width: Space.sm, height: Metric.lineGap)))
                    .kitType(.callout)
                    .help("It no longer waits on you")
                    .uiTestAnchor("ping-done")
            }
            MarkdownLine.text(ping.text)
                .kitType(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if !routes.isEmpty {
                HStack(spacing: Space.xs) {
                    ForEach(routes.prefix(4), id: \.self) { route in
                        Button { model.open(route, push: true) } label: { OutputChip(route: route, plain: true, plated: true) }
                            .buttonStyle(.plain)
                            .help("Open \(model.title(of: route))")
                    }
                }
            }
            Text(session.isRunning ? "Looking at its terminal reads it: Focus." : "Resume it to carry on.")
                .kitType(.secondary)
                .foregroundStyle(.secondary)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(glow: Ink.needsYou)
        .uiTestAnchor("session-ping")
    }
}

/// A detail whose value acts, in the label column of `CopyableValue`: a session's role, who started it.
private struct DetailRow<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(label)
                .kitType(.callout)
                .foregroundStyle(.secondary)
                .frame(width: Metric.propertyLabel + Space.lg, alignment: .leading)
            value
            Spacer(minLength: Space.sm)
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Metric.boxRow)
    }
}

/// A session's team in its window: a row per session under it, deeper ones stepped in; a click selects, a double-click
/// opens it over this one (Back returns).
private struct TeamRows: View {
    let rows: [(session: SessionItem, depth: Int)]
    @Environment(AppModel.self) private var model

    var body: some View {
        ModalBox(rows: true) {
            ForEach(rows, id: \.session.id) { row in
                let session = row.session
                HStack(spacing: Space.sm) {
                    SessionFace(session, size: Metric.faceRow + Space.xs)
                    Text(session.name).kitType(.title).lineLimit(1)
                    if let role = model.role(named: session.role) { RoleChip(role: role) }
                    Spacer(minLength: Space.sm)
                    SessionStatePill(session: session, now: model.now)
                }
                .padding(.leading, Space.sm + Metric.subtaskIndent * CGFloat(row.depth - 1))
                .padding(.trailing, Space.sm)
                .frame(height: Metric.boxRow + Space.xs)
                .selectOpen(ModalRoute.session(session.id).selectionKey) { model.open(.session(session.id), push: true) }
                .accessibilityLabel("\(session.name), \(session.isRunning ? session.stateWords : "Ended")")
                .uiTestAnchor("team-row:\(session.id)")
            }
        }
    }
}

// MARK: File

struct FileModal: View {
    let file: FileItem
    @Environment(AppModel.self) private var model
    @State private var find = PageFind(MarkdownFind())

    var body: some View {
        @Bindable var model = model
        // The text on a card at a readable width, the byline and labels above it (T-470). Editing swaps only the text for the
        // editor: the card, byline, labels and title stay where they are (T-368).
        ModalPage(width: model.wideNotes ? .infinity : Metric.noteCard) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(byLine).kitType(.secondary).foregroundStyle(.secondary)
                ItemLabels(project: file.project, tags: file.tags, pinned: file.pinned,
                           setProject: { model.setFileLabels(file.id, project: .some($0)) },
                           setTags: { model.setFileLabels(file.id, tags: $0) },
                           setPinned: { model.setFileLabels(file.id, pinned: $0) })
            }
            let editing = model.editingFile == file.id
            let blocks = model.fileMarkdown(file.id)
            // A note without a `# Title` shows its file's, as tall and as far above its text.
            MarkdownSurface(prepared: blocks ?? [], look: .page, title: true, fallbackTitle: file.title,
                            loading: model.fileBody(file.id) == nil || (blocks == nil && !editing) ? "Loading the note…" : nil,
                            placeholder: "No text yet. Double-click to write it.",
                            toggle: { index in model.toggleFileCheckbox(file.id, at: index) },
                            editing: MarkdownEditing(isOn: editing, draft: $model.fileDraft, label: file.title,
                                                     begin: { point in
                                                         model.editorCaret = point
                                                         model.beginFileEdit(file.id)
                                                     },
                                                     commit: { model.saveModalEdits() }, cancel: { model.saveModalEdits() }),
                            anchors: MarkdownAnchors(text: "file-text", editor: "file-editor", loading: "file-loading"),
                            find: find.markdown)
                .uiTestAnchor("file-card")
        }
        .task(id: file.modified) { await model.loadFileBody(file.id) }
        .uiTestAnchor("file-page")
        // Find in the note (T-922): its text as it shows, searched again when it changes; the editor has its own.
        .findsInPage(find)
        .onAppear {
            find.markdown?.blocks = { [model, id = file.id] in model.fileMarkdown(id) ?? [] }
            find.markdown?.title = { [model, id = file.id, title = file.title] in MarkdownView.hasTitle(model.fileMarkdown(id)) ? nil : title }
        }
        .onChange(of: "\(file.modified) \(model.fileMarkdown(file.id) == nil)") { find.pageChanged() }
        .onChange(of: model.editingFile == file.id) { _, editing in if editing, find.shown { find.close() } }
    }

    private var byLine: String {
        let when = file.modified.formatted(.relative(presentation: .named))
        guard let maker = model.session(file.sessions.last) else { return "Edited \(when)" }
        return "Written by \(maker.name) · \(when)"
    }
}

// MARK: Artifact

/// An artifact's live page. claude.ai asks to sign in once; HQ keeps that sign-in apart from the browser's.
struct ArtifactReader: View {
    let artifact: ArtifactItem
    @Environment(AppModel.self) private var model
    @State private var load = ArtifactLoad.loading
    @State private var find = PageFind(WebFind())

    var body: some View {
        page.findsInPage(find)
    }

    private var page: some View {
        VStack(spacing: 0) {
            HStack {
                Text(load == .signIn ? "Sign in to claude.ai once to see artifacts in HQ." : model.artifactDetail(artifact))
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: Space.md)
                let item = model.artifacts.first { $0.id == artifact.id } ?? artifact
                ItemLabels(project: item.project, tags: item.tags, pinned: item.pinned,
                           setProject: { model.setArtifactLabels(item.id, project: .some($0)) },
                           setTags: { model.setArtifactLabels(item.id, tags: $0) },
                           setPinned: { model.setArtifactLabels(item.id, pinned: $0) })
                    .fixedSize()
            }
            .padding(.horizontal, Space.lg)
            .frame(height: Metric.boxRow)
            Divider()
            ArtifactWebView(url: artifact.id, standIn: Self.standIn(artifact), state: $load, reloads: model.artifactReloads, find: find.web,
                            onTitle: { model.setArtifactTitle(artifact.id, $0) })
                .overlay { overlay }
                .reportsLoading(load, page: artifact.id.absoluteString)
                .uiTestAnchor("artifact-page")
                // Only the page is white: the sky shows behind the line above it.
                .background(Ink.text)
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch load {
        case .failed(let message):
            ContentUnavailableView {
                Label("Can’t Load This Artifact", icon: .problem)
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { model.artifactReloads += 1 }
                    .uiTestAnchor("page-try-again")
                Button("Open in Browser") { NSWorkspace.shared.open(artifact.id) }
            }
            .background(Ink.text)
        case .loading, .shown, .signIn:
            EmptyView()
        }
    }

    /// Test runs show a stand-in, unless HQ_WEB=1 lets them reach claude.ai.
    private static func standIn(_ artifact: ArtifactItem) -> String? {
        guard Store.isOverridden, ProcessInfo.processInfo.environment["HQ_WEB"] != "1" else { return nil }
        return SeedData.artifactPage(artifact)
    }
}

extension AppModel {
    /// The session that published an artifact, and when.
    func artifactDetail(_ artifact: ArtifactItem) -> String {
        let date = artifact.published.formatted(date: .abbreviated, time: .shortened)
        guard let name = session(artifact.session)?.name else { return date }
        return "Published by \(name) · \(date)"
    }
}

extension View {
    /// Tells the modal's Reload that this page loads.
    func reportsLoading(_ load: ArtifactLoad, page: String) -> some View {
        modifier(LoadingReport(loading: load == .loading, page: page))
    }
}

private struct LoadingReport: ViewModifier {
    let loading: Bool
    let page: String
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onChange(of: loading, initial: true) { _, loading in
                let next = loading ? page : model.loadingPage == page ? nil : model.loadingPage
                if model.loadingPage != next { model.loadingPage = next }
            }
            .onDisappear { if model.loadingPage == page { model.loadingPage = nil } }
    }
}

// MARK: GitHub

struct GitHubModal: View {
    let item: GitHubItem
    /// Read from GitHub: false for a stand-in built from its address (T-888), its line saying HQ asks.
    var fetched = true
    @Environment(AppModel.self) private var model
    @State private var load = ArtifactLoad.loading
    @State private var find = PageFind(WebFind())

    var body: some View {
        page.findsInPage(find)
    }

    private var page: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.sm) {
                    if fetched { state } else { LoadingLine(title: "Asking GitHub about it…") }
                    Spacer(minLength: Space.md)
                    linked
                }
                if model.waitsForReview(item) {
                    HStack(spacing: Space.md) {
                        Text("\(item.author) asked for your review \(item.reviewAskedAt.formatted(.relative(presentation: .named)))")
                            .kitType(.titleStrong).foregroundStyle(Ink.needsYouText).lineLimit(1)
                        Spacer(minLength: Space.sm)
                        Button("Start Review Session…") { model.beginStart(pullRequest: item, push: true) }
                            .help("Start a Claude session that reviews this PR")
                    }
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .surface(glow: Ink.needsYou)
                }
                if load == .signIn {
                    Text("Sign in to GitHub once to see pull requests here; HQ keeps it apart from your browser.")
                        .kitType(.secondary).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            Divider()
            // At the review or comment a notification told of, else the PR (T-328).
            if let url = URL(string: model.githubPage.flatMap { $0.pr == item.url ? $0.page : nil } ?? item.url) {
                GitHubWebView(url: url, standIn: Self.standIn(item), state: $load, reloads: model.artifactReloads, find: find.web, onSubmit: { model.pollGitHubSoon() })
                    .overlay { overlay(url) }
                    .reportsLoading(load, page: item.url)
                    .uiTestAnchor("github-page")
                    .background(Ink.text)
            }
        }
    }

    /// Its state pill, its summary and its checks' glyph.
    @ViewBuilder private var state: some View {
        HStack(spacing: Space.xs) {
            GitHubStateIcon(item: item)
            Text(item.state.rawValue.capitalized).kitType(.callout)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Metric.lineGap)
        .background(Ink.boxFill, in: Capsule())
        .fixedSize()
        Text(summary)
            .kitType(.secondary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        if item.kind == .pullRequest, item.checks != .none { ChecksGlyph(item: item, failing: model.failingChecks(item)) }
    }

    /// "julien · retry-budget · Approved by anna": the modal's title names it, its checks' glyph follows (T-870).
    private var summary: String {
        var parts = [item.author]
        if let branch = item.headBranch { parts.append(branch) }
        if item.kind == .pullRequest { parts.append(reviewText) }
        return parts.joined(separator: " · ")
    }

    /// Its tasks and sessions, and Link to add one.
    private var linked: some View {
        HStack(spacing: Space.sm) {
            ForEach(model.tasks(linking: item.url)) { task in
                Button { model.open(.task(task.id), push: true) } label: {
                    HStack(spacing: Space.xs) {
                        TaskGlyph(status: task.status)
                        KeyLabel(key: task.key)
                        Text(task.title).lineLimit(1)
                    }
                    .kitType(.callout)
                    .frame(maxWidth: Metric.linkedTaskMax)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlateButtonStyle(shape: .chip, outset: Metric.keyPlate))
                .help("Open \(task.key) \(task.title)")
            }
            ForEach(model.sessions(onPullRequest: item)) { session in
                SessionFace(session, size: Metric.faceChip + Space.xs)
            }
            Menu {
                Menu("Link to Task") {
                    ForEach(model.taskTree.outline().filter { model.task($0)?.status.isOpen == true }.compactMap { model.task($0) }) { task in
                        Button("\(task.key) \(task.title)") { if let url = URL(string: item.url) { model.link(task: task.id, url: url) } }
                    }
                }
                Menu("Link to Session") {
                    ForEach(model.gridSessions) { session in
                        Button(session.name) { model.link(pullRequest: item.url, session: session.id) }
                    }
                }
            } label: {
                Label("Link", icon: .link)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Link it to a task or a session")
        }
    }

    @ViewBuilder
    private func overlay(_ url: URL) -> some View {
        if case .failed(let message) = load {
            ContentUnavailableView {
                Label("Can’t Load This Page", icon: .problem)
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { model.artifactReloads += 1 }
                    .uiTestAnchor("page-try-again")
                Button("Open on GitHub") { NSWorkspace.shared.open(url) }
            }
            .background(Ink.text)
        }
    }

    private var reviewText: String {
        if item.state == .draft { return "Draft" }
        switch item.review {
        case .approved: return "Approved" + (item.reviewers.isEmpty ? "" : " by \(item.reviewers.joined(separator: ", "))")
        case .changesRequested: return "Changes requested" + (item.reviewers.isEmpty ? "" : " by \(item.reviewers.joined(separator: ", "))")
        case .required, .none: return "Review required"
        }
    }

    /// Test runs show a stand-in, unless HQ_WEB=1 lets them reach github.com.
    private static func standIn(_ item: GitHubItem) -> String? {
        guard Store.isOverridden, ProcessInfo.processInfo.environment["HQ_WEB"] != "1" else { return nil }
        return SeedData.githubPage(item)
    }
}

extension GitHubItem {
    /// A PR or an issue HQ hasn't read from GitHub yet, from its address alone: its window shows its page meanwhile (T-888).
    static func unfetched(_ url: String) -> GitHubItem? {
        guard GitHubLinks.isItem(url) else { return nil }
        let parts = url.split(separator: "/")
        guard parts.count >= 6, let number = Int(parts[5]) else { return nil }
        return GitHubItem(url: url, kind: parts[4] == "pull" ? .pullRequest : .issue, number: number, repo: "\(parts[2])/\(parts[3])",
                          title: "\(parts[2])/\(parts[3])#\(number)", author: "", state: .open, updatedAt: .distantPast)
    }
}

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
                        .buttonStyle(.glassProminent)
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
