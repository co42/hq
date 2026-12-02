import AppKit
import HQKit
import SwiftUI

/// Pull requests (DESIGN.md §6, T-868, Co: option A): one inbox, grouped by what the user does next.
struct PullRequestsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let inbox = model.prInbox
        let total = model.prListedCount
        let shown = inbox.values.joined().joined().count
        let note = model.github != nil && shown == 0 ? emptyNote : nil
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(title: PageSection.pullRequests.title, count: model.search.isEmpty ? "\(total)" : "\(shown) of \(total)",
                          open: model.sectionOpen(.pullRequests), tile: PageSection.pullRequests.icon, note: note) {
                if model.github != nil { RefreshButton() }
                Button { NSWorkspace.shared.open(URL(string: "https://github.com/pulls")!) } label: { HeaderIcon(icon: .openExternal) }
                    .help("Open your pull requests on github.com")
                    .accessibilityLabel("Open GitHub")
            }
            if model.folded.contains(.pullRequests) {
                EmptyView()
            } else if model.github == nil, model.problem != .githubMissing, model.problem != .githubSignedOut {
                LoadingLine(title: "Loading pull requests…")
                    .uiTestAnchor("prs-loading")
            } else if model.github == nil {
                EmptySection(title: setupTitle, message: setupMessage) {
                    if model.setup.ghPath != nil || model.problem == .githubSignedOut {
                        Button("Copy Command") { Pasteboard.copy("gh auth login") }
                    }
                }
            } else if note == nil {
                PRInbox(inbox: inbox)
            }
        }
    }

    /// No card with nothing in it (T-902): "Nothing to do", and under Active what waits on others, a link to All.
    private var emptyNote: SectionNote {
        if !model.search.isEmpty { return SectionNote(text: "No match for “\(model.search)”") }
        let waiting = model.prWaitingAside
        guard waiting > 0 else { return SectionNote(text: "Nothing to do") }
        return SectionNote(text: "Nothing to do", link: "\(waiting) waiting on others") { model.prFilter = .all }
    }

    /// "Updated just now", "Updated 3 minutes ago".
    /// When GitHub last answered: in the tooltip, not on the page. It turns while HQ asks.
    /// Its own view: a poll that changed nothing redraws only this.
    private struct RefreshButton: View {
        @Environment(AppModel.self) private var model

        var body: some View {
            let fetched = model.githubUpdated ?? model.now
            Button { model.refreshGitHub() } label: {
                HeaderIcon(icon: .reload, spinning: model.githubPolling)
            }
            .disabled(model.githubPolling)
            .help(help(fetched))
            .accessibilityLabel(model.githubPolling ? "Refreshing" : "Refresh")
        }

        /// What it does, when GitHub last answered, and when a nearly spent rate limit lets HQ ask again.
        private func help(_ fetched: Date) -> String {
            let updated = PullRequestsSection.updated(fetched, now: model.now)
            if let until = model.githubLimitedUntil, until > model.now {
                return "Refresh: ask GitHub now. \(updated). GitHub's rate limit is nearly spent: HQ asks again at \(until.formatted(date: .omitted, time: .shortened))"
            }
            return "Refresh: ask GitHub now. \(updated); HQ looks for changes every 30 seconds while it's on screen"
        }
    }

    static func updated(_ fetched: Date, now: Date) -> String {
        guard now.timeIntervalSince(fetched) >= 60 else { return "Updated just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "Updated " + formatter.localizedString(for: fetched, relativeTo: now)
    }

    private var setupTitle: String {
        switch model.problem {
        case .githubMissing: "GitHub CLI isn’t installed"
        case .githubSignedOut: "GitHub CLI is signed out"
        default: "Waiting for GitHub"
        }
    }

    private var setupMessage: String {
        switch model.problem {
        case .githubMissing: "Install it with brew install gh, then run gh auth login."
        case .githubSignedOut: "Run gh auth login in a terminal; your pull requests show up a minute later."
        default: "Your pull requests show up after the first answer."
        }
    }
}

/// The inbox's card: "To do" with what each group holds and the filter, then Review, Fix, Merge and Waiting on others,
/// each five rows before "Show N More"; drafts fold into one line.
struct PRInbox: View {
    let inbox: [PRGroupKind: [[GitHubItem]]]
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let count = { (kind: PRGroupKind) in PRGroupKind.count(inbox[kind] ?? []) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                Text("To do").kitType(.titleStrong)
                Text(summary(count)).kitType(.meta).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                // Always there: it brings back what it hides.
                FilterPicker(icon: .filter, name: "Pull Requests", value: model.prFilter.title + (model.reviewDrafts ? " + Drafts" : ""),
                             active: model.prFilter != .active || model.reviewDrafts,
                             help: model.prFilter.help + (model.reviewDrafts ? ", drafts you review included" : ", drafts you review left out")) {
                    Picker("Pull Requests", selection: $model.prFilter) {
                        ForEach(PRFilter.allCases) { Text($0.title).tag($0) }
                    }
                    Divider()
                    Toggle("Show Drafts", isOn: $model.reviewDrafts)
                }
                .buttonStyle(HeaderButtonStyle(compact: true))
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .padding(.trailing, -Space.xs)
            }
            .padding(.horizontal, Space.md)
            .frame(height: Metric.boxRow + Space.xs, alignment: .center)
            // Shown only with rows: an empty inbox is its header's line (T-902).
            ForEach(PRGroupKind.allCases.filter { $0 != .drafts && count($0) > 0 }, id: \.self) { kind in
                PRGroupRows(kind: kind, stacks: inbox[kind] ?? [])
            }
            if count(.drafts) > 0 { PRDrafts(stacks: inbox[.drafts] ?? []) }
        }
        .padding(.bottom, Space.xs)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .surface()
        .uiTestAnchor("card:inbox")
    }

    /// "1 reply · 1 to review · 5 to fix · 1 to merge", then under Active "· 2 waiting for review", under All "· 3 waiting on others".
    private func summary(_ count: (PRGroupKind) -> Int) -> String {
        [(PRGroupKind.replies, count(.replies) == 1 ? "reply" : "replies"), (.review, "to review"), (.fix, "to fix"), (.merge, "to merge"),
         (.waitingReview, "waiting for review"), (.waiting, "waiting on others")].compactMap { kind, words in
            count(kind) > 0 ? "\(count(kind)) \(words)" : nil
        }.joined(separator: " · ")
    }
}

/// A group's label line: its color, its name and count, a hairline to the card's edge.
private struct PRGroupLabel: View {
    let kind: PRGroupKind
    let count: Int

    var body: some View {
        HStack(spacing: Space.sm) {
            Circle().fill(kind.color).frame(width: Metric.labelDot, height: Metric.labelDot)
            Text(kind.title.uppercased()).kitType(.groupLabel).foregroundStyle(.secondary)
            Text("\(count)").kitType(.meta).foregroundStyle(.secondary)
            Ink.rowRule.frame(height: 1)
        }
        .frame(height: Metric.prGroupLabel)
        .padding(.horizontal, Space.md)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.xs)
        .accessibilityElement(children: .combine)
        .uiTestAnchor("group:\(kind.rawValue)")
    }
}

/// One group: its label, then its rows, five before "Show N More" (every one while the search narrows them).
private struct PRGroupRows: View {
    let kind: PRGroupKind
    let stacks: [[GitHubItem]]
    @Environment(AppModel.self) private var model

    var body: some View {
        let card = kind.card
        let shown = model.shownStacks(stacks, in: card)
        // The last stack shown, cut at the fifth row: its rail runs on toward Show N More.
        let cut = shown.last.flatMap { last in stacks.first { $0[0].id == last[0].id }.map { $0.count > last.count } } ?? false
        VStack(spacing: 0) {
            PRGroupLabel(kind: kind, count: PRGroupKind.count(stacks))
            CardRows(count: shown.joined().count, limit: PRCards.scrollsPast, rowHeight: Metric.prRow, inset: PRCards.inset, name: card.rawValue) {
                VStack(spacing: 0) {
                    ForEach(shown, id: \.[0].id) { stack in
                        PRStack(stack: stack, continues: cut && stack[0].id == shown.last?[0].id)
                            .overlay(alignment: .bottom) { if stack[0].id != shown.last?[0].id { RowRule() } }
                    }
                }
            }
            ShowMoreButton(card: card, count: stacks.joined().count)
                .padding(.horizontal, PRCards.inset)
        }
        .uiTestAnchor("card:\(card.rawValue)")
    }
}

/// Drafts, folded into one line: "2 drafts", Show; open, a group of their own and Hide.
private struct PRDrafts: View {
    let stacks: [[GitHubItem]]
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = stacks.joined().count
        let open = model.expandedCards.contains(.drafts)
        VStack(spacing: 0) {
            if open {
                PRGroupLabel(kind: .drafts, count: count)
                VStack(spacing: 0) {
                    ForEach(stacks, id: \.[0].id) { stack in
                        PRStack(stack: stack)
                            .overlay(alignment: .bottom) { if stack[0].id != stacks.last?[0].id { RowRule() } }
                    }
                }
                .padding(.horizontal, PRCards.inset)
            }
            HStack(spacing: Space.sm) {
                KitIcon.pullRequest.image.foregroundStyle(.secondary)
                Text("\(count) draft\(count == 1 ? "" : "s")").kitType(.callout).foregroundStyle(.secondary)
                Button(open ? "Hide" : "Show") { model.toggleExpanded(.drafts) }
                    .buttonStyle(PlateButtonStyle(shape: .capsule, outset: CGSize(width: Space.sm, height: Metric.lineGap)))
                    .kitType(.callout)
                    .help(open ? "Fold the drafts into this line" : "Show your drafts, and those you review with Show Drafts")
                    .uiTestAnchor("show-more:drafts")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.md)
            .frame(minHeight: Metric.boxRow)
        }
        .uiTestAnchor("card:drafts")
    }
}

/// A stack's PRs (T-570), its base on top, a rail joining their kind tiles; a PR on no other is a stack of one.
private struct PRStack: View {
    let stack: [GitHubItem]
    /// Cut at the group's fifth row: the rest shows behind Show N More.
    var continues = false
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ForEach(stack) { item in
                // Its sessions given: a session's change redraws only the rows it's on (T-891).
                PRRow(item: item, on: item.stacked(in: stack)?.number,
                      sessions: model.byImportance(model.sessions(onPullRequest: item, includeEnded: true)))
                    .equatable()
                    .id(ModalRoute.github(item.url).selectionKey)
            }
        }
        .background(alignment: .topLeading) {
            if stack.count > 1 || continues {
                StackRail(rows: stack.count, rowHeight: Metric.prRow, continues: continues)
                    .padding(.leading, RowLead<EmptyView, EmptyView>.tileCenter)
                    .uiTestAnchor("stack-rail:\(stack[0].number)")
            }
        }
    }
}

/// The inbox's groups (DESIGN.md §6, T-868): what the user does next with each PR; Replies, a mention or a reply on
/// something outside the others, while it's new (T-893).
enum PRGroupKind: String, CaseIterable {
    case replies, review, fix, merge, waitingReview, waiting, drafts

    var title: String {
        switch self {
        case .replies: "Replies"
        case .review: "Review"
        case .fix: "Fix"
        case .merge: "Merge"
        case .waitingReview: "Waiting for review"
        case .waiting: "Waiting on others"
        case .drafts: "Drafts"
        }
    }

    var color: Color {
        switch self {
        case .replies: Ink.accent
        case .review: Ink.needsYou
        case .fix: Ink.failed
        case .merge: Ink.done
        case .waitingReview, .waiting, .drafts: Ink.quietMark
        }
    }

    var card: RowCard { RowCard(rawValue: rawValue) ?? .waiting }

    /// The groups that wait on the user: the section bar counts them (T-963).
    static let toDo: [PRGroupKind] = [.review, .fix, .merge]

    /// A group's count, on its label and the section bar: its PRs, stacked ones too.
    static func count(_ stacks: [[GitHubItem]]) -> Int { stacks.joined().count }
}

/// What every card of rows shares: PRs, files and artifacts.
enum PRCards {
    /// Rows shown before "Show N More": the page stays short with many open PRs.
    static let shown = 5
    /// Rows an open card shows before it scrolls inside (T-527).
    static let scrollsPast = 20
    /// The rows' inset from the card's sides.
    static var inset: CGFloat { Space.xs + 2 }
}

/// The page's cards and groups of rows, each opened past its first five on its own: the inbox's groups, files, artifacts.
enum RowCard: String {
    case replies, review, fix, merge, waitingReview, waiting, drafts, files, artifacts

    /// What its rows are, for the tooltip of "Show N More".
    var rows: String {
        switch self {
        case .replies, .review, .fix, .merge, .waitingReview, .waiting, .drafts: "pull request"
        case .files: "file"
        case .artifacts: "artifact"
        }
    }

    /// The inbox's group it is, for a PR card.
    var group: PRGroupKind? { PRGroupKind(rawValue: rawValue) }
}

/// "Show N More" under a card's first five rows, "Show Fewer" once open; nothing while a filter shows them all.
struct ShowMoreButton: View {
    let card: RowCard
    /// The card's rows, shown or not.
    let count: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let folded = PRCards.shown
        if count > folded, !model.cardFiltered(card) {
            let open = model.expandedCards.contains(card)
            Button(open ? "Show Fewer" : "Show \(count - folded) More") { model.toggleExpanded(card) }
                .buttonStyle(PlateButtonStyle(shape: .capsule, outset: CGSize(width: Space.sm, height: Metric.lineGap)))
                .kitType(.callout)
                .help(open ? "Show the first \(PRCards.shown) only" : "Show every \(card.rows) in this card")
                .uiTestAnchor("show-more:\(card.rawValue)")
                .padding(.leading, Space.sm)
                .frame(maxWidth: .infinity, minHeight: Metric.boxRow, alignment: .leading)
        }
    }
}

extension AppModel {
    /// The PRs the page's search leaves: title, reference or author.
    func searched(_ items: [GitHubItem]) -> [GitHubItem] {
        guard !search.isEmpty else { return items }
        return items.filter { "\($0.title) \($0.reference) \($0.author)".localizedStandardContains(search) }
    }

    /// Which group of the inbox a PR goes in (T-868): one the user reviews, Review while it waits for them, else Waiting on
    /// others; one of theirs, Fix for changes requested or failed checks, Merge once approved, its checks running
    /// too (T-959), else Waiting on others, under Active Waiting for review while it waits for one (T-936); a draft, Drafts.
    func prGroup(_ item: GitHubItem, under filter: PRFilter? = nil) -> PRGroupKind {
        if item.state == .draft { return .drafts }
        if !item.mine || item.reviewRequested { return waitsForReview(item) && !dismissed(item) ? .review : .waiting }
        if item.review == .changesRequested || item.checks == .failed { return .fix }
        if item.review == .approved { return .merge }
        return (filter ?? prFilter) == .active && !dismissed(item) ? .waitingReview : .waiting
    }

    /// The inbox: each group's stacks, a stack in its base's group, the latest asked or updated first; Waiting on others only
    /// under All, Waiting for review only under Active. Stacks are read among the PRs the user reviews, and among theirs, apart (T-570).
    var prInbox: [PRGroupKind: [[GitHubItem]]] { prInbox(under: prFilter) }

    /// The PRs Waiting on others that Active leaves out, the search aside: the empty inbox's link to All (T-902).
    var prWaitingAside: Int {
        guard prFilter == .active else { return 0 }
        return prListed(under: .all) - prListedCount
    }

    /// What the inbox has for the user to review, fix or merge, the search aside: Pull Requests' count on the section bar (T-963).
    var prToDo: Int {
        let inbox = prInbox(under: prFilter, searched: false)
        return PRGroupKind.toDo.reduce(0) { $0 + PRGroupKind.count(inbox[$1] ?? []) }
    }

    /// The PRs the inbox lists, the search aside: the section's count.
    var prListedCount: Int { prListed(under: prFilter) }

    private func prListed(under filter: PRFilter) -> Int { prInbox(under: filter, searched: false).values.joined().joined().count }

    /// The inbox under a filter: what the page shows, and what `hq ls prs` lists without the search (T-941).
    func prInbox(under filter: PRFilter, searched narrow: Bool = true) -> [PRGroupKind: [[GitHubItem]]] {
        let pick = { (items: [GitHubItem]) in narrow ? self.searched(items) : items }
        return inbox(pick(reviewRequests), pick(ownPullRequests(under: filter)), pick(prReplies), under: filter)
    }

    private func inbox(_ reviewed: [GitHubItem], _ own: [GitHubItem], _ replies: [GitHubItem], under filter: PRFilter) -> [PRGroupKind: [[GitHubItem]]] {
        let reviews = GitHubItem.stacks(reviewed), yours = GitHubItem.stacks(own)
        func date(_ stack: [GitHubItem]) -> Date { stack[0].mine && !stack[0].reviewRequested ? stack[0].updatedAt : stack[0].reviewAskedAt }
        var groups: [PRGroupKind: [(Int, [GitHubItem])]] = [:]
        for (index, stack) in (reviews + yours).enumerated() { groups[prGroup(stack[0], under: filter), default: []].append((index, stack)) }
        if filter == .active { groups[.waiting] = nil }
        return groups.mapValues { stacks in
            stacks.sorted { (date($0.1), -$0.0) > (date($1.1), -$1.0) }.map(\.1)
        }.merging(replies.isEmpty ? [:] : [.replies: replies.map { [$0] }]) { mine, _ in mine }
    }

    /// A filter narrows the card: it shows every row it leaves.
    func cardFiltered(_ card: RowCard) -> Bool {
        switch card {
        case .replies, .review, .fix, .merge, .waitingReview, .waiting, .drafts: !search.isEmpty
        case .files, .artifacts: filesFiltered
        }
    }

    /// Every row of a card, shown or not, top to bottom.
    func cardRoutes(_ card: RowCard) -> [ModalRoute] {
        switch card {
        case .replies, .review, .fix, .merge, .waitingReview, .waiting, .drafts: prStacks(card).joined().map { .github($0.url) }
        case .files: listedFiles.map { .file($0.id) }
        case .artifacts: listedArtifacts.map { .artifact($0.id) }
        }
    }

    /// A PR group's entries: each stack together, its base on top (T-570).
    func prStacks(_ card: RowCard) -> [[GitHubItem]] {
        card.group.flatMap { prInbox[$0] } ?? []
    }

    /// The stacks a PR group shows: all of them while a filter narrows it or Show More opened it, else its first five rows,
    /// a stack cut at the fifth (T-767). Drafts: all once shown, none while folded.
    func shownStacks(_ stacks: [[GitHubItem]], in card: RowCard) -> [[GitHubItem]] {
        if card == .drafts { return expandedCards.contains(.drafts) ? stacks : [] }
        guard !cardFiltered(card), !expandedCards.contains(card) else { return stacks }
        var left = PRCards.shown
        var shown: [[GitHubItem]] = []
        for stack in stacks where left > 0 {
            shown.append(Array(stack.prefix(left)))
            left -= min(stack.count, left)
        }
        return shown
    }

    /// The rows a card shows, which the keys walk too, in the order of `cardRoutes`.
    func shown<Row>(_ rows: [Row], in card: RowCard) -> [Row] {
        if card == .drafts { return expandedCards.contains(.drafts) ? rows : [] }
        return cardFiltered(card) || expandedCards.contains(card) ? rows : Array(rows.prefix(PRCards.shown))
    }

    /// Show N More or Show Fewer; a selected row Show Fewer hides gives the selection to the last row still shown.
    func toggleExpanded(_ card: RowCard) {
        guard expandedCards.remove(card) != nil else {
            expandedCards.insert(card)
            return
        }
        let rows = cardRoutes(card)
        let folded = card == .drafts ? 0 : PRCards.shown
        if let index = rows.firstIndex(where: { $0.selectionKey == selectedItem }), index >= folded {
            selectedItem = folded > 0 ? rows[folded - 1].selectionKey : nil
        }
    }
}

/// Opens a PR or an issue in the browser.
struct OpenOnGitHubButton: View {
    let url: String

    var body: some View {
        Button("Open on GitHub", icon: .openExternal) { if let link = URL(string: url) { NSWorkspace.shared.open(link) } }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .frame(width: Metric.rowAction, height: Metric.rowAction)
            .hoverPlate(.chip)
            .help("Open on GitHub")
    }
}

/// A hairline between rows in a card, starting where the rows' text starts.
struct RowRule: View {
    var inset = RowLead<EmptyView, EmptyView>.textInset

    var body: some View {
        Ink.rowRule
            .frame(height: 1)
            .padding(.leading, inset)
            .padding(.trailing, Space.sm)
            .allowsHitTesting(false)
    }
}

/// The left of every PR, file and artifact row (DESIGN.md §6): one face against the kind's icon.
/// The rows of the three cards line up.
struct RowLead<Faces: View, Icon: View>: View {
    /// Where a row's text starts: the row's padding, the face, the icon.
    static var textInset: CGFloat { Space.sm + Metric.faceRow + Space.sm + Metric.kindTile + Space.sm }
    /// The middle of the kind tile, where a stack's rail runs.
    static var tileCenter: CGFloat { Space.sm + Metric.faceRow + Space.sm + Metric.kindTile / 2 }

    @ViewBuilder var faces: Faces
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(spacing: Space.sm) {
            faces.frame(width: Metric.faceRow)
            icon.frame(width: Metric.kindTile)
        }
    }
}

/// "registry #418 · julien", and "on #80" for a stacked PR; its date is in the row's date column (T-939).
private struct PRByline: View {
    let item: GitHubItem
    /// The PR of its stack it's stacked on: "on #80".
    var on: Int?

    var body: some View {
        let stacked = on.map { Text(" · \(Text("on #\($0)").foregroundStyle(.primary))") } ?? Text(verbatim: "")
        Text("\(item.reference) · \(item.author)\(stacked)")
            .kitType(.secondary)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

/// A row's date column, read from the clock: its tick redraws only this.
struct ItemDate: View {
    let what: String
    let date: Date
    @Environment(AppModel.self) private var model

    var body: some View { RowDate(what: what, date: date, now: model.now) }
}

/// A PR row: its title in the middle; its status and its task's key in fixed columns on the right.
struct PRRow: View, Equatable {
    let item: GitHubItem
    /// The PR of its stack it's stacked on (T-570).
    var on: Int? = nil
    /// The sessions on it, the one that matters most first.
    let sessions: [SessionItem]
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    /// Redrawn when its sessions' faces or names change, not at each of their tool calls.
    static func == (a: PRRow, b: PRRow) -> Bool {
        a.item == b.item && a.on == b.on && a.sessions.map(SessionFace.Shown.init) == b.sessions.map(SessionFace.Shown.init)
    }

    var body: some View {
        let _ = PerfCount.count("PR row body")
        let waits = model.waitsForReview(item)
        let task = model.tasks(linking: item.url).first
        let details = model.prDetails(item)
        HStack(spacing: Space.sm) {
                RowLead {
                    // As a task's faces: a click shows the first session's menu, or starts one.
                    FaceStack(sessions: Array(sessions.prefix(1)), size: Metric.faceRow, limit: 1)
                        .facePlate(Metric.faceRow)
                        .overlay {
                            ClickTarget { view in
                                if let first = sessions.first, let menu = model.faceMenu(first.id, pullRequest: item) {
                                    FaceMenu.showUnder(view, menu, first.id)
                                } else {
                                    model.beginStart(pullRequest: item)
                                }
                            }
                        }
                        .help(sessions.isEmpty ? "Start a session on it" : sessions.map(\.name).joined(separator: "\n") + "\nClick the face for its session's menu")
                        .uiTestAnchor("pr-face:\(item.number)")
                } icon: {
                    GitHubStateIcon.tile(item)
                }
                VStack(alignment: .leading, spacing: Metric.lineGap) {
                    HStack(spacing: Space.xs) {
                        ReminderMark(route: .github(item.url))
                        Text(item.title)
                            .kitType(waits ? .titleStrong : .title)
                            .lineLimit(1)
                    }
                    PRByline(item: item, on: on)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                StatePill(text: model.reviewText(item), tone: tone(waits: waits), seal: seal(waits: waits), sealAnchor: "seal:\(item.url)")
                    .help(details)
                    .frame(width: Metric.rowStatus, alignment: .trailing)
                    .uiTestAnchor("pill:\(item.url)")
                NewCommentsMark(url: item.url, new: model.newActivity(item), now: model.now)
                    .frame(width: Metric.rowNew, alignment: .leading)
                ChecksGlyph(item: item, failing: model.failingChecks(item), help: details)
                    .frame(width: Metric.rowChecks, alignment: .leading)
                let date = model.prDate(item)
                ItemDate(what: date.what, date: date.at)
                    .uiTestAnchor("date:\(ModalRoute.github(item.url).selectionKey)")
                ZStack(alignment: .trailing) {
                    Color.clear
                    if let task { KeyLabel(key: task.key) }
                }
                .frame(width: Metric.rowKey)
            }
            .padding(.horizontal, Space.sm)
            .frame(height: Metric.prRow)
            .background(hovering ? Ink.hoverFill : Color.clear, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .selectOpen(ModalRoute.github(item.url).selectionKey, in: .pullRequests) { model.open(.github(item.url)) }
        .onDrag { DragItem.provider(.github(item.url), line: model.line(of: .github(item.url))) }
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .help("\(item.title) (\(item.reference))")
        .contextMenu { PullRequestMenu(item: item) }
        .menuPicks()
        .uiTestAnchor("pr:\(item.number)")
    }

    /// "Waiting for you", "Approved by you", "You asked for changes", "Reviewed", "Draft", "Approved by noor".
    static func reviewText(_ item: GitHubItem, waits: Bool) -> String {
        func by(_ what: String) -> String { item.reviewers.isEmpty ? what : "\(what) by \(item.reviewers.joined(separator: ", "))" }
        // A Replies row: someone else's PR, or an issue (T-893).
        if item.kind == .issue || !(item.mine || item.reviewRequested || item.reviewedByMe) {
            switch item.state {
            case .open: return "Open"
            case .draft: return "Draft"
            case .merged: return "Merged"
            case .closed: return "Closed"
            }
        }
        if item.reviewRequested || item.reviewedByMe {
            if waits { return "Waiting for you" }
            if item.myReview == .approved { return "Approved by you" }
            if item.review == .approved { return by("Approved") }
            if item.myReview == .changesRequested { return "You asked for changes" }
            return "Reviewed"
        }
        if item.state == .draft { return "Draft" }
        switch item.review {
        case .approved: return by("Approved")
        case .changesRequested: return "Changes requested"
        case .required, .none: return "Review required"
        }
    }

    /// A PR's date (T-939): for one the user reviews, when their review was asked, else when they reviewed it; else its
    /// last update.
    static func date(_ item: GitHubItem) -> (what: String, at: Date) {
        if item.mine { return ("Updated", item.updatedAt) }
        return item.reviewRequestedAt.map { ("Review asked", $0) } ?? item.myReviewAt.map { ("Reviewed", $0) } ?? ("Updated", item.updatedAt)
    }

    /// The review's seal before the pill's words, as on the PR's chip (T-945): an open PR the user wrote or reviews.
    private func seal(waits: Bool) -> (icon: KitIcon, color: NSColor)? {
        guard item.kind == .pullRequest, item.state == .open, item.mine || item.reviewRequested || item.reviewedByMe else { return nil }
        return PRMark.seal(item, waits: waits)
    }

    /// The pill's color: orange while it waits for the user; on theirs, red for changes requested, green once approved.
    private func tone(waits: Bool) -> StatePill.Tone {
        if waits { return .needsYou }
        if item.kind == .issue || !(item.mine || item.reviewRequested || item.reviewedByMe) { return .quiet }
        guard item.mine, !item.reviewRequested, item.state != .draft, !model.isDismissed(item) else {
            return item.myReview == .approved || item.review == .approved ? .done : .quiet
        }
        switch item.review {
        case .changesRequested: return .failed
        case .approved: return .done
        case .required, .none: return .quiet
        }
    }

}
