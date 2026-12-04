import AppKit
import HQKit
import SwiftUI

/// Pull requests (DESIGN.md §6, T-868, Co: option A): one inbox, grouped by what the user does next.
struct PullRequestsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // One inbox per change: the count without the search only while one narrows it.
        let inbox = model.prInbox
        let shown = AppModel.prListed(inbox, under: model.prFilter).count
        let total = model.search.isEmpty ? shown : model.prListedCount
        // A dismissed PR keeps the card, for its foot line's Show (T-1039).
        let note = model.github != nil && shown == 0 && inbox[.dismissed] == nil ? emptyNote(waiting: inbox[.waiting]?.joined().count ?? 0) : nil
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(title: PageSection.pullRequests.title, count: model.search.isEmpty ? "\(total)" : "\(shown) of \(total)",
                          open: model.sectionOpen(.pullRequests), tile: PageSection.pullRequests.icon, note: note) {
                if model.github != nil { RefreshButton() }
                Button { NSWorkspace.shared.open(URL(string: "https://github.com/pulls")!) } label: { HeaderIcon(icon: .openExternal) }
                    .help("Open your pull requests on github.com")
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

    /// No card with nothing in it (T-902): "Nothing to do", and under Active what waits on others, with Show (T-961).
    private func emptyNote(waiting: Int) -> SectionNote {
        if !model.search.isEmpty { return SectionNote(text: "No match for “\(model.search)”") }
        guard waiting > 0, model.prFilter == .active else { return SectionNote(text: "Nothing to do") }
        return SectionNote(text: "Nothing to do · \(waiting) waiting on others", link: "Show") { model.prFilter = .all }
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

/// The inbox's card: its groups, Replies, Review, Fix, Merge and Waiting for review, each five rows before "Show N More";
/// drafts, what waits on others and what the user dismissed fold into its foot line (T-961, T-1039).
struct PRInbox: View {
    let inbox: [PRGroupKind: [[GitHubItem]]]
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = { (kind: PRGroupKind) in inbox[kind]?.joined().count ?? 0 }
        let narrow = model.narrowWindow
        // Shown only with rows: an empty inbox is its header's line (T-902).
        // Drafts, Waiting on others and Dismissed only once their fold line shows them.
        let groups = PRGroupKind.allCases.filter { count($0) > 0 && model.foldedShown($0.card) != true }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.self) { kind in
                PRGroupRows(kind: kind, stacks: inbox[kind] ?? [], narrow: narrow)
            }
            if count(.drafts) > 0 || count(.waiting) > 0 || count(.dismissed) > 0 {
                PRFoldLine(drafts: count(.drafts), waiting: count(.waiting), dismissed: count(.dismissed), rule: !groups.isEmpty)
            }
        }
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .surface()
        .uiTestAnchor("card:inbox")
    }
}

/// One group: its label, then its rows, five before "Show N More" (every one while the search narrows them); a folded
/// stack is one row (T-961).
private struct PRGroupRows: View {
    let kind: PRGroupKind
    let stacks: [[GitHubItem]]
    let narrow: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let card = kind.card
        let drawn = model.drawnEntries(stacks)
        let shown = model.shownStacks(stacks, in: card)
        let rows = drawn.reduce(0) { $0 + $1.rows.count }
        // The last stack shown, cut at the fifth row: its rail runs on toward Show N More.
        let cut = shown.last.map { last in (drawn.first { $0.stack[0].id == last.stack[0].id }?.rows.count ?? 0) > last.rows.count } ?? false
        VStack(spacing: 0) {
            GroupLabel(title: kind.title, count: drawn.count, color: kind.color, name: kind.rawValue)
            CardRows(count: shown.reduce(0) { $0 + $1.rows.count }, limit: PRCards.scrollsPast, rowHeight: Metric.prRow, inset: PRCards.inset, name: card.rawValue) {
                VStack(spacing: 0) {
                    // One list of rows, each by its PR: a row the search moves to another stack keeps its view (T-955).
                    ForEach(PRStackRow.rows(shown, cut: cut), id: \.item.id) { row in
                        PRStackRow(row: row, narrow: narrow)
                    }
                }
            }
            ShowMoreButton(card: card, count: rows)
                .padding(.horizontal, PRCards.inset)
        }
        .uiTestAnchor("card:\(card.rawValue)")
    }
}

/// The card's foot (T-961): "1 draft · Show", "4 waiting on others · Show" and "2 dismissed · Show" (T-1039), each a
/// group above it once shown, then Hide.
private struct PRFoldLine: View {
    let drafts: Int
    let waiting: Int
    let dismissed: Int
    /// A hairline above it, under the groups.
    let rule: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        FootLine(rule: rule) {
            if drafts > 0 {
                FootFold(words: drafts == 1 ? "1 draft" : "\(drafts) drafts", open: model.expandedCards.contains(.drafts), name: "drafts",
                         help: "Show your drafts, and those you review with View › Show Drafts", hide: "Fold the drafts into this line") {
                    model.toggleExpanded(.drafts)
                }
            }
            if waiting > 0 {
                FootFold(words: "\(waiting) waiting on others", open: model.prFilter == .all, name: "waiting",
                         help: "Show the reviews you gave (View › Pull Requests › All)",
                         hide: "Fold what waits on others into this line (View › Pull Requests › Active)") {
                    model.prFilter = model.prFilter == .all ? .active : .all
                }
            }
            if dismissed > 0 {
                FootFold(words: "\(dismissed) dismissed", open: model.expandedCards.contains(.dismissed), name: "dismissed",
                         help: "Show the pull requests you dismissed until they change", hide: "Fold the dismissed into this line") {
                    model.toggleExpanded(.dismissed)
                }
            }
        }
    }
}

/// A row of a group's entry (T-570): a stack, its base on top and a rail joining their kind tiles, folded to its base's row
/// with "+3 stacked" (T-961); or a PR alone, "on #80" when it's stacked on one. The rail hangs from the entry's first row,
/// the rule under its last.
private struct PRStackRow: View {
    struct Row {
        let item: GitHubItem
        let entry: PRDrawnStack
        /// The entry's first row, which draws its rail; its last, which draws the rule under it unless it ends the group.
        let first: Bool
        let ruled: Bool
        /// The entry is cut at the group's fifth row: its rail runs on toward Show N More.
        let continues: Bool
    }

    let row: Row
    let narrow: Bool
    @Environment(AppModel.self) private var model

    /// The rows the entries shown draw, top to bottom.
    static func rows(_ shown: [PRDrawnStack], cut: Bool) -> [Row] {
        shown.enumerated().flatMap { index, entry in
            let last = index == shown.count - 1
            return entry.rows.enumerated().map { place, item in
                Row(item: item, entry: entry, first: place == 0, ruled: place == entry.rows.count - 1 && !last, continues: cut && last)
            }
        }
    }

    var body: some View {
        let entry = row.entry, stack = entry.stack, item = row.item
        let fold = stack.count > 1 ? PRRow.Fold(base: stack[0].url, stacked: stack.count - 1, open: entry.rows.count > 1 || model.stackOpen(stack)) : nil
        // Its sessions given: a session's change redraws only the rows it's on (T-891).
        PRRow(item: item, on: stack.count > 1 ? item.stacked(in: stack)?.number : model.prStackedOn(item), narrow: narrow,
              fold: item.id == stack[0].id ? fold : nil,
              sessions: model.byImportance(model.sessions(onPullRequest: item, includeEnded: true)))
            .equatable()
            .id(ModalRoute.github(item.url).selectionKey)
            .background(alignment: .topLeading) {
                if row.first, entry.rows.count > 1 || row.continues {
                    StackRail(rows: entry.rows.count, rowHeight: Metric.prRow, continues: row.continues)
                        .padding(.leading, RowLead<EmptyView, EmptyView>.tileCenter)
                        .uiTestAnchor("stack-rail:\(stack[0].number)")
                }
            }
            .overlay(alignment: .bottom) { if row.ruled { RowRule() } }
    }
}

/// What every card of rows shares: PRs, files and artifacts.
enum PRCards {
    /// Rows shown before "Show N More": the page stays short with many open PRs.
    static let shown = 5
    /// Rows an open card shows before it scrolls inside (T-527).
    static let scrollsPast = 20
    /// The rows' inset from the card's sides.
    static var inset: CGFloat { Space.sm }
}

/// "Show N More" under a card's first five rows, "Show Fewer" once open; nothing while a filter shows them all.
struct ShowMoreButton: View {
    let card: RowCard
    /// The card's rows, shown or not.
    let count: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let folded = PRCards.shown
        if count > folded, model.foldsAtFive(card) {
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

/// "registry #418 · julien", and "on #80" for a stacked PR; its date is in the row's date column (T-939). Narrow, the
/// date and the task key end it, "· 9m · T-14" (T-961); a folded stack's toggle after it.
private struct PRByline: View {
    let item: GitHubItem
    /// The PR of its stack it's stacked on: "on #80".
    var on: Int?
    let narrow: Bool
    let task: String?
    let fold: PRRow.Fold?
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.xs) {
            let stacked = on.map { Text(" · \(Text("on #\($0)").foregroundStyle(.primary))") } ?? Text(verbatim: "")
            Text("\(item.reference) · \(item.author)\(stacked)")
                .kitType(.secondary)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if narrow {
                let date = model.prDate(item)
                Text(verbatim: "·").kitType(.secondary).foregroundStyle(.secondary).fixedSize()
                ItemDate(what: date.what, date: date.at, inline: true)
                    .uiTestAnchor("date:\(ModalRoute.github(item.url).selectionKey)")
                if let task {
                    Text(verbatim: "·").kitType(.secondary).foregroundStyle(.secondary).fixedSize()
                    KeyLabel(key: task)
                }
            }
            if let fold { StackToggle(stacked: fold.stacked, open: fold.open) { model.toggleStack(fold.base) }.uiTestAnchor("stack-toggle:\(item.number)") }
        }
        // As tall with its pills as without: every row's title sits at the same height.
        .frame(height: Metric.chipHeight)
    }
}

/// A row's date column, read from the clock: its tick redraws only this.
struct ItemDate: View {
    let what: String
    let date: Date
    var inline = false
    @Environment(AppModel.self) private var model

    var body: some View { RowDate(what: what, date: date, now: model.now, inline: inline) }
}

/// A PR row: its title in the middle; its status and its task's key in fixed columns on the right.
struct PRRow: View, Equatable {
    let item: GitHubItem
    /// The PR of its stack it's stacked on (T-570).
    var on: Int? = nil
    /// Under 900 pt: the date and the task key in the byline (T-961).
    var narrow = false
    /// A stack's base: its toggle (T-961).
    var fold: Fold? = nil
    /// The sessions on it, the one that matters most first.
    let sessions: [SessionItem]
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    /// A stack's toggle on its base's row: "+3 stacked".
    struct Fold: Equatable {
        let base: String
        let stacked: Int
        let open: Bool
    }

    /// Redrawn when its sessions' faces or names change, not at each of their tool calls.
    static func == (a: PRRow, b: PRRow) -> Bool {
        a.item == b.item && a.on == b.on && a.narrow == b.narrow && a.fold == b.fold
            && a.sessions.map(SessionFace.Shown.init) == b.sessions.map(SessionFace.Shown.init)
    }

    var body: some View {
        let _ = PerfCount.count("PR row body")
        let waits = model.waitsForReview(item)
        let task = model.tasks(linking: item.url).first
        let details = model.prDetails(item)
        HStack(spacing: Space.sm) {
                RowLead {
                    // As a task's faces: a click shows the first session's menu, or starts one.
                    Group {
                        if let first = sessions.first {
                            SessionFace(first, size: Metric.faceRow, plated: false)
                                .padding(1)
                                .background(Ink.content, in: RoundedRectangle(cornerRadius: (Metric.faceRow + 2) * FaceArt.corner, style: .continuous))
                        } else {
                            EmptyFaceSlot(size: Metric.faceRow)
                        }
                    }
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
                    PRByline(item: item, on: on, narrow: narrow, task: task?.key, fold: fold)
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
                if !narrow {
                    let date = model.prDate(item)
                    ItemDate(what: date.what, date: date.at)
                        .uiTestAnchor("date:\(ModalRoute.github(item.url).selectionKey)")
                    ZStack(alignment: .trailing) {
                        Color.clear
                        if let task { KeyLabel(key: task.key) }
                    }
                    .frame(width: Metric.rowKey)
                }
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
