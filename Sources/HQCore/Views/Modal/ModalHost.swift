import AppKit
import HQKit
import SwiftUI

/// The modal (DESIGN.md §8): a sheet over the page, about 88% of the window, with Close, Back and the kind's actions.
struct ModalHost: View {
    @Environment(AppModel.self) private var model
    /// The route and Back stack last shown: the sheet keeps them while it animates out, so it never
    /// flashes empty or jumps to another size.
    @State private var shown: (route: ModalRoute, stack: [ModalRoute])?
    /// The content takes Escape itself: a form's Cancel, a field being edited, the Archive's search.
    @State private var contentEscapes = false
    /// The PR or issue last shown: a poll that no longer brings it leaves its page as it was.
    @State private var kept: GitHubItem?

    private var route: ModalRoute? { model.modal ?? shown?.route }

    var body: some View {
        let route = route
        let page: GitHubItem? = if case .github(let url) = route { model.githubItem(url) ?? (kept?.url == url ? kept : nil) } else { nil }
        let small = route == .closedSessions
        // Never bigger than the window, at any zoom (T-544); a form's fields scroll there, its buttons stay (T-564).
        let room = Metric.modalRoom(window: model.windowSize)
        let size = switch route {
        case .start: Metric.startSheet
        case .newTask: Metric.taskSheet
        case .newReminder: Metric.reminderSheet
        case .newFile: Metric.fileSheet
        case .importArtifact: Metric.importSheet
        default: small ? Metric.modalMin : Metric.modalSize(window: model.windowSize)
        }
        VStack(spacing: 0) {
            ModalHeader(route: route, page: page, stack: model.modal == nil ? shown?.stack ?? [] : model.modalStack, escapes: !contentEscapes)
            Group {
                switch route {
                case .task(let id): if model.task(id) != nil { TaskModal(id: id).id(id) } else { gone }
                case .session(let id): if model.session(id) != nil { SessionModal(id: id).id(id) } else { gone }
                case .file(let id): if let file = model.file(id) { FileModal(file: file).id(id) } else { gone }
                case .artifact(let url):
                    if let artifact = model.artifactItem(url) { ArtifactReader(artifact: artifact).id(url) } else { gone }
                case .github(let url):
                    // One HQ hasn't read from GitHub yet shows its page all the same, never the browser (T-888).
                    if let item = page ?? GitHubItem.unfetched(url) { GitHubModal(item: item, fetched: page != nil).id(url) } else { gone }
                // A web page or a Slack link opens outside HQ, never here.
                case .web, .slack: gone
                case .newTask(let status): NewTaskForm(status: status, project: model.shownProject)
                case .newReminder: NewReminderForm(about: model.reminderAbout)
                case .newFile: NewFileForm()
                case .importArtifact: ImportArtifactForm()
                case .start: StartSessionForm()
                case .closedSessions: ClosedSessionsModal()
                case .roles: RolesModal()
                case .archive: ArchiveView()
                case .archivedTask(let id): ArchivedTaskView(id: id).id(id)
                case .block(let block): ExpandedBlockView(block: block).id(block.id)
                case nil: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: min(size.width, room.width), height: min(size.height, room.height))
        .uiTestAnchors()
        .background(alignment: .top) {
            // The item's own sky: warm while it needs the user.
            CanvasView(mood: model.mood(of: route), sky: 0.7)
        }
        .environment(\.inModal, true)
        .environment(\.modalRoute, route)
        .onPreferenceChange(OwnsEscape.self) { contentEscapes = $0 }
        .hqWindow()
        .controlSize(Zoom.controlSize(model.settings.zoom))
        .id(model.settings.zoom)
        .gridArea("modal", inset: 0)
        .onChange(of: page, initial: true) { _, page in if let page { kept = page } }
        .onChange(of: model.modal, initial: true) { _, next in
            if let next {
                shown = (next, model.modalStack)
            } else {
                model.modalSelection = nil
                model.renamingSession = nil
                // Once the sheet is gone, nothing is drawn: a host SwiftUI keeps around stays cheap.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(Motion.sheetOutSeconds))
                    if model.modal == nil { shown = nil }
                }
            }
        }
        .onChange(of: model.modalStack) { _, next in
            if let modal = model.modal { shown = (modal, next) }
        }
    }

    /// An item removed while its window shows; nothing while the sheet goes out after it was removed from there.
    @ViewBuilder private var gone: some View {
        if model.modal != nil {
            ContentUnavailableView("This Item Is Gone", icon: .trash)
                .onAppear { TestRun.goneShown += 1 }
        }
    }
}

extension EnvironmentValues {
    /// Inside the modal: a row selects there, not on the page.
    @Entry var inModal = false
    /// The modal's item: its page keeps its scroll for Back (T-490).
    @Entry var modalRoute: ModalRoute?
}

/// The modal's content takes Escape itself (a form's Cancel goes back, an inline editor cancels): the header's Close doesn't.
struct OwnsEscape: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension ModalHost {
    /// The AppKit view with a sheet's keyboard ends its own edit on Escape: a description's editor, a task's title, selected subtasks.
    static func takesEscape(_ responder: NSResponder?) -> Bool {
        if responder is MarkdownEditor.EditorTextView || (responder as? NSTextView)?.editedTitle != nil { return true }
        if let outline = responder as? TaskOutlineView { return !outline.selectedRowIndexes.isEmpty }
        return false
    }
}

/// Close, Back, the title, then the kind's actions.
private struct ModalHeader: View {
    let route: ModalRoute?
    /// The PR or issue shown, kept when a poll drops it.
    let page: GitHubItem?
    let stack: [ModalRoute]
    /// Escape closes the modal, unless its content takes Escape.
    let escapes: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        // An expanded block over a note or a task: Escape goes back to it, as a form over an item does (T-490).
        let escapesBack: Bool = if case .block = route, !stack.isEmpty { escapes } else { false }
        HStack(spacing: Space.sm) {
            Button("Close", icon: .close) { model.closeModal() }
                .labelStyle(.iconOnly)
                .buttonStyle(ModalButtonStyle(circle: true))
                .keyboardShortcut(escapes && !escapesBack ? .cancelAction : nil)
                .help(escapes && !escapesBack ? "Close (Escape)" : "Close")
                .uiTestAnchor("modal-close")
            if let previous = stack.last {
                Button { model.back() } label: {
                    HStack(spacing: Space.xs) {
                        KitIcon.back.image
                        Text(numbers: backTitle(previous), in: .title).lineLimit(1).truncationMode(.tail)
                    }
                    .frame(maxWidth: Metric.backTitleMax).fixedSize(horizontal: true, vertical: false)
                }
                .keyboardShortcut(escapesBack ? .cancelAction : nil)
                .help("Back to \(model.title(of: previous)) (\(escapesBack ? "Escape" : "⌘["))")
                .uiTestAnchor("modal-back")
            }
            Text(numbers: title, in: .header)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, Space.xs)
            Spacer(minLength: Space.sm)
            // The kind's actions float as one glass group, as a toolbar's do.
            GlassEffectContainer(spacing: Space.sm) {
                HStack(spacing: Space.sm) { ModalActions(route: route, page: page) }
            }
        }
        // One height for every control: buttons, menus and icons (2026-11-18, T-569).
        .buttonStyle(ModalButtonStyle())
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .padding(.horizontal, Metric.modalEdge)
        .frame(height: Metric.modalHeader)
    }

    private var title: String {
        switch route {
        case .task(let id): model.task(id)?.key ?? "Task"
        case .session: "Session"
        case .file: "File"
        case .artifact: "Artifact"
        case .github(let url): (page ?? GitHubItem.unfetched(url)).map { $0.kind == .issue ? "Issue \($0.reference)" : "Pull Request \($0.reference)" } ?? "GitHub"
        case .web: "Link"
        case .slack: "Slack"
        case .newTask: "New Task"
        case .newReminder: "New Reminder"
        case .newFile: "New File"
        case .importArtifact: "Import an Artifact"
        case .start: "Start a Session"
        case .closedSessions: "Closed Sessions"
        case .roles: "Roles"
        case .archive: "Archive"
        case .archivedTask(let id): "T-\(id)"
        case .block(let block): block.title
        case nil: ""
        }
    }

    private func backTitle(_ route: ModalRoute) -> String {
        switch route {
        case .task(let id): "T-\(id) \(model.title(of: route))"
        default: model.title(of: route)
        }
    }
}

/// The open item's actions (DESIGN.md §8): icons, one prominent action, then ⋯, its right-click menu. Each kind's are in its file.
private struct ModalActions: View {
    let route: ModalRoute?
    let page: GitHubItem?

    var body: some View {
        switch route {
        case .task(let id): TaskActions(id: id)
        case .session(let id): SessionActions(id: id)
        case .file(let id): FileActions(id: id)
        case .artifact(let url): ArtifactActions(url: url)
        case .github(let url): GitHubActions(url: url, item: page)
        case .roles: RoleActions()
        case .archivedTask(let id): ArchivedTaskActions(id: id)
        case .block(let block): ExpandedActions(block: block)
        case .archive, .start, .closedSessions, .web, .slack, .newTask, .newReminder, .newFile, .importArtifact, nil: EmptyView()
        }
    }
}
