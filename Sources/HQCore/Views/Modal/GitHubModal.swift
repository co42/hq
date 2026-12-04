import AppKit
import HQKit
import SwiftUI
// MARK: GitHub

struct GitHubModal: View {
    let item: GitHubItem
    /// Read from GitHub: false for a stand-in built from its address (T-888), its line saying HQ asks.
    var fetched = true
    @Environment(AppModel.self) private var model
    @State private var load = WebLoad.loading

    var body: some View {
        // At the review or comment a notification told of, else the PR (T-328).
        let url = URL(string: model.githubPage.flatMap { $0.pr == item.url ? $0.page : nil } ?? item.url)
        WebItemPage(site: .github, url: url, page: item.url, standIn: model.world.githubPage?(item),
                    failure: "Can’t Load This Page", outside: "Open on GitHub", anchor: "github-page",
                    onSubmit: { model.pollGitHubSoon() }, load: $load) {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.sm) {
                    if fetched { state } else { LoadingLine(title: "Asking GitHub about it…") }
                    Spacer(minLength: Space.md)
                    linked
                }
                if model.waitsForReview(item) {
                    HStack(spacing: Space.md) {
                        Text("\(item.author) asked for your review \(model.ago(item.reviewAskedAt))")
                            .kitType(.titleStrong).foregroundStyle(Ink.attention.text).lineLimit(1)
                        Spacer(minLength: Space.sm)
                        Button("Start Review Session…") { model.beginStart(pullRequest: item, push: true) }
                            .help("Start a Claude session that reviews this PR")
                    }
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .surface(glow: Ink.attention.mark.color)
                }
                if load == .signIn {
                    Text("Sign in to GitHub once to see pull requests here; HQ keeps it apart from your browser.")
                        .kitType(.secondary).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, Space.sm)
        }
    }

    /// Its state, its author and branch, its row's pill and its checks' glyph.
    @ViewBuilder private var state: some View {
        HStack(spacing: Space.xs) {
            GitHubStateIcon(item: item)
            Text(item.state.rawValue.capitalized).kitType(.callout)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Metric.lineGap)
        .background(Ink.neutralFill, in: Capsule())
        .fixedSize()
        Text(model.prSummary(item))
            .kitType(.secondary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        if item.kind == .pullRequest {
            PRPill(standing: model.standing(item)).fixedSize().uiTestAnchor("window-pill")
            if item.checks != .none { ChecksGlyph(item: item, failing: model.failingChecks(item)) }
        }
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


/// A PR window's actions: Reload, Remind Me…, Copy, Next Review while Reviews lists another PR (T-456) else Open on GitHub,
/// then ⋯. One HQ hasn't read from GitHub yet (T-888) has its page's alone.
struct GitHubActions: View {
    let url: String
    let item: GitHubItem?
    @Environment(AppModel.self) private var model

    var body: some View {
        ReloadButton(page: url)
        if item != nil { RemindMeButton(route: .github(url)) }
        CopyItemButton(route: .github(url))
        if item != nil, let next = model.nextReview(after: url) {
            Button("Next Review") { model.goToNextReview(from: url) }
                .mainButton()
                .help("Open the next PR of Reviews: \(model.title(of: .github(next.url)))")
                .uiTestAnchor("next-review")
        } else {
            OpenOutsideButton(title: "Open on GitHub", help: "Open it on github.com", url: url, anchor: "github-main-action")
        }
        if let item { ModalMore(anchor: "github-more") { PullRequestMenu(item: item) } }
    }
}
