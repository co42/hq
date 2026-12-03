import AppKit
import HQKit
import SwiftUI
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

