import AppKit
import HQKit
import SwiftUI

/// One output: a file, an artifact, a PR, an issue or a linked task, drawn only: what holds it acts on clicks.
struct OutputChip: View {
    let route: ModalRoute
    /// Only what names it: T-34, #418, a file's first letters.
    var short = false
    /// Its holder is a button: it shows the plate.
    var plated = false
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Metric.chipGap) {
                icon
                if let maker = model.maker(of: route) { SessionFace(maker, size: Metric.faceChip) }
                Text(numbers: short ? model.shortTitle(of: route) : model.title(of: route), in: .callout)
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                if case .github(let url) = route, let item = model.githubItem(url) { PRMark(item: item) }
            }
            .kitType(.callout)
            .padding(.horizontal, Space.sm)
            .frame(height: Metric.rowAction)
            .hoverPlate(.rounded(Radius.control), shown: plated)
            .background(Ink.chipFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .help(help)
    }

    /// Its title, wrapped; a PR's checks and review under it (T-945).
    private var help: String {
        let title = LineCut.wrap(model.title(of: route))
        guard case .github(let url) = route, let item = model.githubItem(url) else { return title }
        return title + "\n" + model.prDetails(item)
    }

    @ViewBuilder
    private var icon: some View {
        switch route {
        case .github(let url):
            GitHubStateIcon(url: url, item: model.githubItem(url))
        // Kinds are quiet: color is for state (T-1005).
        case .file: KitIcon.fileTile.image.foregroundStyle(.secondary)
        case .artifact: KitIcon.artifact.image.foregroundStyle(.secondary)
        case .web: KitIcon.link.image.foregroundStyle(.secondary)
        case .slack: KitIcon.slack.image.foregroundStyle(.secondary)
        case .task(let id): if let task = model.task(id) { TaskGlyph(status: task.status) }
        default: EmptyView()
        }
    }
}

/// A project's chip in its color, as the task list and the item windows show it.
struct ProjectChip: View {
    let name: String
    @Environment(AppModel.self) private var model

    var body: some View { LabelChip(text: name, color: model.labelColor(.project, name), icon: .project) }
}

/// A tag's chip, its color as a dot.
struct TagChip: View {
    let name: String
    @Environment(AppModel.self) private var model

    var body: some View { LabelChip(text: name, color: model.labelColor(.tag, name), icon: .tag) }
}
