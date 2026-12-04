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
