import AppKit
import HQKit
import SwiftUI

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
            PickList(prompt: "Search, or paste a link", query: $query, items: matches,
                     empty: query.isEmpty ? "Nothing left to link." : "No match for “\(query)”.", anchor: "link-picker",
                     rowAnchor: { "link-match:\($0.selectionKey)" }, pick: choose) { route in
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
            }
        }
        .padding(Space.md)
        .frame(width: Metric.sheetWidth)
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

/// A task in a pick list: its glyph, its key, its title.
struct TaskPickRow: View {
    let task: TaskItem

    var body: some View {
        HStack(spacing: Space.sm) {
            TaskGlyph(status: task.status).frame(width: Metric.glyphSlot)
            KeyLabel(key: task.key)
            Text(task.title).kitType(.title).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}
