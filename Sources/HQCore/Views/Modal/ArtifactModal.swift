import AppKit
import HQKit
import SwiftUI
// MARK: Artifact

/// An artifact's live page. claude.ai asks to sign in once; HQ keeps that sign-in apart from the browser's.
struct ArtifactReader: View {
    let artifact: ArtifactItem
    @Environment(AppModel.self) private var model
    @State private var load = WebLoad.loading

    var body: some View {
        WebItemPage(site: .claude, url: artifact.id, page: artifact.id.absoluteString, standIn: model.world.artifactPage?(artifact),
                    failure: "Can’t Load This Artifact", outside: "Open in Browser", anchor: "artifact-page",
                    onTitle: { model.setArtifactTitle(artifact.id, $0) }, load: $load) {
            HStack {
                Text(load == .signIn ? "Sign in to claude.ai once to see artifacts in HQ." : model.artifactDetail(artifact))
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: Space.md)
                LinkedTaskChips(route: .artifact(artifact.id))
                LinkToTaskButton(route: .artifact(artifact.id))
                    .buttonStyle(.borderless)
                    .kitType(.callout)
                let item = model.artifacts.first { $0.id == artifact.id } ?? artifact
                ItemLabels(project: item.project, tags: item.tags, pinned: item.pinned,
                           setProject: { model.setArtifactLabels(item.id, project: .some($0)) },
                           setTags: { model.setArtifactLabels(item.id, tags: $0) },
                           setPinned: { model.setArtifactLabels(item.id, pinned: $0) })
                    .fixedSize()
            }
            .frame(height: Metric.boxRow)
        }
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

/// An artifact window's actions: Reload, Remind Me…, Copy, Open in Browser, then ⋯; none once it's removed from HQ.
struct ArtifactActions: View {
    let url: URL
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.artifacts.contains(where: { $0.id == url }) {
            ReloadButton(page: url.absoluteString)
            RemindMeButton(route: .artifact(url))
            CopyItemButton(route: .artifact(url))
            OpenOutsideButton(title: "Open in Browser", help: "Open the artifact in the browser", url: url.absoluteString, anchor: "artifact-main-action")
            ModalMore(anchor: "artifact-more") { OutputMenu(route: .artifact(url)) }
        }
    }
}
