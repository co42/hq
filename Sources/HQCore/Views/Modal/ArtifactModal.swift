import AppKit
import HQKit
import SwiftUI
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
                .background(Ink.editor)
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
            .background(Ink.editor)
        case .loading, .shown, .signIn:
            EmptyView()
        }
    }

    /// Test runs show a stand-in, unless HQ_WEB=1 lets them reach claude.ai.
    private static func standIn(_ artifact: ArtifactItem) -> String? {
        guard Store.isOverridden, ProcessInfo.processInfo.environment["HQ_WEB"] != "1" else { return nil }
        return LaunchHooks.artifactPage(artifact)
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

