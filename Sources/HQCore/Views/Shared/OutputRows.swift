import AppKit
import HQKit
import SwiftUI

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
                            RowIconButton("Unlink", icon: .close, help: "Unlink it from the task") { model.unlink(route, from: task) }
                        }
                    }
                    .kitType(.title)
                    .padding(.horizontal, Space.md)
                    .frame(height: Metric.boxRow)
                .selectOpen(route, push: true)
                .contextMenu { if let task { LinkMenu(route: route, task: task) } }
                .uiTestAnchor("row:\(route.selectionKey)")
            }
        }
    }

    @ViewBuilder
    private func kindIcon(_ route: ModalRoute) -> some View {
        switch route {
        case .github(let url): GitHubStateIcon(url: url, item: model.githubItem(url))
        case .file: KitIcon.file.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot)
        case .artifact: KitIcon.artifact.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot)
        case .web: KitIcon.link.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot)
        case .slack: KitIcon.slack.image.foregroundStyle(.secondary).frame(width: Metric.glyphSlot)
        default: EmptyView()
        }
    }

    private func detail(_ route: ModalRoute) -> String {
        switch route {
        case .file(let id): "File · " + (model.file(id).map { model.ago($0.modified) } ?? "")
        case .artifact(let url): "Artifact · " + (model.artifacts.first { $0.id == url }.map { model.ago($0.published) } ?? "")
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
         item.map { model.ago($0.updatedAt) }].compactMap(\.self).joined(separator: " · ")
    }
}

/// A note's Links group (DESIGN.md §8): the tasks it's linked to, a click opens one over it and × unlinks, then Link….
struct TaskLinksGroup: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        ModalGroup(title: "Links") {
            let tasks = model.linkedTasks(route)
            if !tasks.isEmpty {
                ModalBox {
                    ForEach(tasks) { task in
                        HStack(spacing: Space.sm) {
                            TaskGlyph(status: task.status)
                            KeyLabel(key: task.key)
                            Text(task.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            if model.isLinked(route, to: task.id) {
                                RowIconButton("Unlink", icon: .close, help: "Unlink it from \(task.key)") { model.unlink(route, from: task.id) }
                            }
                        }
                        .kitType(.title)
                        .padding(.horizontal, Space.md)
                        .frame(height: Metric.boxRow)
                        .selectOpen(.task(task.id), push: true)
                        .uiTestAnchor("linked-task:\(task.id)")
                    }
                }
            }
        } actions: { LinkToTaskButton(route: route) }
    }
}

/// The tasks a web page's window links to, as chips on its header line: a click opens one over it.
struct LinkedTaskChips: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(model.linkedTasks(route)) { task in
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
    }
}

/// Link…: the task finder, to link the item to a task, as its menu's Link to Task… does.
struct LinkToTaskButton: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model
    @State private var shown = false

    var body: some View {
        Button("Link…") { shown = true }
            .help("Link it to a task")
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                TaskFinder { model.link(route, to: $0); shown = false }.environment(model)
            }
            .uiTestAnchor("link-to-task")
    }
}
