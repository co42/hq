import AppKit
import HQKit
import SwiftUI

/// An item's web page in its window, under its own header: the artifact's and the PR's (DESIGN.md §8). Find, Reload and
/// Try Again act on it; a failed load says why and offers the page outside HQ.
struct WebItemPage<Header: View>: View {
    let site: WebSite
    /// What loads: for a PR, the review a notification told of.
    let url: URL?
    /// The item's address, as Reload knows it.
    let page: String
    var standIn: String?
    /// The failure's title and the way out: "Can’t Load This Artifact", "Open in Browser".
    let failure: String
    let outside: String
    let anchor: String
    var onSubmit: () -> Void = {}
    var onTitle: (String) -> Void = { _ in }
    @Binding var load: WebLoad
    @ViewBuilder let header: Header
    @Environment(AppModel.self) private var model
    @State private var find = PageFind(WebFind())

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, Space.lg)
            Divider()
            if let url {
                SignedInWebView(site: site, url: url, standIn: standIn, state: $load, reloads: model.artifactReloads, find: find.web,
                                onSubmit: onSubmit, onTitle: onTitle)
                    .overlay { failed(url) }
                    .reportsLoading(load, page: page)
                    .uiTestAnchor(anchor)
                    // Only the page is white: the sky shows behind the line above it.
                    .background(Ink.editor)
            }
        }
        .findsInPage(find)
    }

    @ViewBuilder
    private func failed(_ url: URL) -> some View {
        if case .failed(let message) = load {
            ContentUnavailableView {
                Label(failure, icon: .problem)
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { model.artifactReloads += 1 }
                    .pushButton()
                    .uiTestAnchor("page-try-again")
                Button(outside) { model.world.open(url) }
                    .pushButton()
            }
            .background(Ink.editor)
        }
    }
}

extension View {
    /// Tells the modal's Reload that this page loads.
    func reportsLoading(_ load: WebLoad, page: String) -> some View {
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
