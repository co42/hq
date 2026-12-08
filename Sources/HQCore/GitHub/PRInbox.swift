import AppKit
import HQKit
import SwiftUI

/// An inbox group's color and card; the group itself is HQKit's (`PRStanding.group`).
extension PRGroupKind {
    var color: Color {
        switch self {
        case .replies: Ink.accent.color
        case .review: Ink.attention.mark.color
        case .fix: Ink.danger.mark.color
        case .merge: Ink.success.mark.color
        case .waitingReview, .waiting, .drafts, .snoozed, .dismissed: Ink.quietMark.color
        }
    }

    var card: RowCard { RowCard(rawValue: rawValue) ?? .waiting }
}

/// The page's cards and groups of rows, each opened past its first five on its own: the inbox's groups, files, artifacts.
enum RowCard: String {
    case replies, review, fix, merge, waitingReview, waiting, drafts, snoozed, dismissed, files, artifacts, archivedFiles, archivedArtifacts

    /// What its rows are, for the tooltip of "Show N More".
    var rows: String {
        switch self {
        case .replies, .review, .fix, .merge, .waitingReview, .waiting, .drafts, .snoozed, .dismissed: "pull request"
        case .files, .archivedFiles: "file"
        case .artifacts, .archivedArtifacts: "artifact"
        }
    }

    /// The inbox's group it is, for a PR card.
    var group: PRGroupKind? { PRGroupKind(rawValue: rawValue) }
}

/// A group's entry as the page draws it (T-961): its rows, and the stack they're from.
struct PRDrawnStack {
    /// The rows drawn: the stack's base alone while it's folded, cut at the group's fifth row.
    let rows: [GitHubItem]
    /// The whole entry: a stack, its base on top, or a PR alone.
    let stack: [GitHubItem]
}

extension AppModel {
    /// The PRs the page's search leaves: title, reference or author.
    func searched(_ items: [GitHubItem]) -> [GitHubItem] {
        guard !search.isEmpty else { return items }
        return items.filter { "\($0.title) \($0.reference) \($0.author)".localizedStandardContains(search) }
    }

    /// Which group of the inbox a PR goes in (T-868).
    func prGroup(_ item: GitHubItem) -> PRGroupKind { standing(item).group }

    /// The inbox, every group: Active folds Waiting on others into a line, as drafts are (T-961).
    var prInbox: [PRGroupKind: [[GitHubItem]]] { prInbox(searched: true) }

    /// Each group's entries, the latest asked or updated first: a stack in its base's group, its base on top (T-570), and a
    /// stacked PR in `prAlone`'s groups also alone there (T-961). Stacks are read among the PRs the user reviews, and among
    /// theirs, apart.
    func prInbox(searched narrow: Bool) -> [PRGroupKind: [[GitHubItem]]] {
        let pick = { (items: [GitHubItem]) in narrow ? self.searched(items) : items }
        let stacks = GitHubItem.stacks(pick(reviewRequests)) + GitHubItem.stacks(pick(ownPullRequests(under: .all)))
        func date(_ item: GitHubItem) -> Date { item.role == .mine ? item.updatedAt : item.reviewAskedAt }
        var groups: [PRGroupKind: [(Int, [GitHubItem])]] = [:]
        var order = 0
        for stack in stacks {
            groups[prGroup(stack[0]), default: []].append((order, stack))
            order += 1
            for item in stack.dropFirst() {
                let group = prGroup(item)
                guard Self.prAlone.contains(group) else { continue }
                groups[group, default: []].append((order, [item]))
                order += 1
            }
        }
        let replies = pick(prReplies)
        return groups.mapValues { entries in
            entries.sorted { (date($0.1[0]), -$0.0) > (date($1.1[0]), -$1.0) }.map(\.1)
        }.merging(replies.isEmpty ? [:] : [.replies: replies.map { [$0] }]) { mine, _ in mine }
    }

    /// The groups that need the user.
    static let prNeedsYou: Set<PRGroupKind> = [.review, .fix, .merge]

    /// A stacked PR in one shows there on its own too (T-961): what needs the user, and what they snoozed or dismissed
    /// (2026-12-08), each where they'll look for it.
    static let prAlone: Set<PRGroupKind> = prNeedsYou.union([.snoozed, .dismissed])

    /// The groups Active leaves out: what waits on others, and what the user dismissed (T-1039).
    static let prOnlyUnderAll: Set<PRGroupKind> = [.waiting, .snoozed, .dismissed]

    /// What a filter lists, group by group, each PR once: a stacked PR alone in its own group is listed there, not in its
    /// stack; Waiting on others and Dismissed only under All. The section counts it; `hq ls prs` lists it, the search aside (T-941).
    static func prListed(_ inbox: [PRGroupKind: [[GitHubItem]]], under filter: PRFilter) -> [(item: GitHubItem, group: PRGroupKind)] {
        let stacked = Set(inbox.values.joined().filter { $0.count > 1 }.flatMap { $0.dropFirst().map(\.url) })
        let alone = Set(inbox.values.joined().filter { $0.count == 1 && stacked.contains($0[0].url) }.map { $0[0].url })
        return PRGroupKind.allCases.filter { filter == .all || !Self.prOnlyUnderAll.contains($0) }.flatMap { group in
            (inbox[group] ?? []).flatMap { entry in
                entry.filter { entry.count == 1 || !alone.contains($0.url) }.map { (item: $0, group: group) }
            }
        }
    }

    /// The PRs to review, fix or merge, each once as the section counts them, the search aside: Pull Requests' count on the
    /// section bar (T-963).
    var prToDo: Int { Self.prListed(prInbox(searched: false), under: settings.prFilter).filter { Self.prNeedsYou.contains($0.group) }.count }

    /// The PRs the inbox lists, the search aside: the section's count.
    var prListedCount: Int { Self.prListed(prInbox(searched: false), under: settings.prFilter).count }

    /// A filter narrows Files and Artifacts: they show every row it leaves. PR groups fold at five during a search too (T-955).
    func cardFiltered(_ card: RowCard) -> Bool {
        switch card {
        case .replies, .review, .fix, .merge, .waitingReview, .waiting, .drafts, .snoozed, .dismissed: false
        case .files, .artifacts, .archivedFiles, .archivedArtifacts: filesFiltered
        }
    }

    /// Every row of a card, shown or not, top to bottom.
    func cardRoutes(_ card: RowCard) -> [ModalRoute] {
        switch card {
        case .replies, .review, .fix, .merge, .waitingReview, .waiting, .drafts, .snoozed, .dismissed: drawnRows(prStacks(card)).map { .github($0.url) }
        case .files: listedFiles.map(\.route)
        case .archivedFiles: fileLists.away.map(\.route)
        case .artifacts: listedArtifacts.map(\.route)
        case .archivedArtifacts: artifactLists.away.map(\.route)
        }
    }

    /// A PR group's entries: each stack together, its base on top (T-570).
    func prStacks(_ card: RowCard) -> [[GitHubItem]] {
        card.group.flatMap { prInbox[$0] } ?? []
    }

    /// The number of the open PR a PR is stacked on, among the user's or among those they review: "on #80" on a stacked PR
    /// alone in its group (T-961).
    func prStackedOn(_ item: GitHubItem) -> Int? {
        guard let base = item.baseBranch else { return nil }
        return github?.items.first { pr in
            pr.repo == item.repo && pr.headBranch == base && pr.url != item.url && (pr.role == .mine) == (item.role == .mine)
                && pr.kind == .pullRequest && (pr.state == .open || pr.state == .draft)
        }?.number
    }

    /// A stack shows whole once opened, and while a search narrows the page (T-961).
    func stackOpen(_ stack: [GitHubItem]) -> Bool {
        stack.count > 1 && (!search.isEmpty || openStacks.contains(stack[0].url))
    }

    /// A group's entries with their rows: an open stack whole, a folded one its base; a stacked PR alone in the group of
    /// its open stack shows in the stack only (T-961).
    func drawnEntries(_ stacks: [[GitHubItem]]) -> [PRDrawnStack] {
        let inOpen = Set(stacks.filter(stackOpen).flatMap { $0.dropFirst().map(\.url) })
        return stacks.compactMap { stack in
            if stack.count == 1 { return inOpen.contains(stack[0].url) ? nil : PRDrawnStack(rows: stack, stack: stack) }
            return PRDrawnStack(rows: stackOpen(stack) ? stack : [stack[0]], stack: stack)
        }
    }

    /// Every row a group draws, shown or behind Show N More: a folded stack counts one (T-961).
    func drawnRows(_ stacks: [[GitHubItem]]) -> [GitHubItem] { drawnEntries(stacks).flatMap(\.rows) }

    /// The entries a PR group shows: all of them while a filter narrows it or Show More opened it, else its first five
    /// rows, a stack cut at the fifth (T-767). Drafts, and Waiting on others under Active: all once shown, none while folded.
    func shownStacks(_ stacks: [[GitHubItem]], in card: RowCard) -> [PRDrawnStack] {
        let entries = drawnEntries(stacks)
        if let folded = foldedShown(card) { return folded ? [] : entries }
        guard foldsAtFive(card), !expandedCards.contains(card) else { return entries }
        var left = PRCards.shown
        var shown: [PRDrawnStack] = []
        for entry in entries where left > 0 {
            shown.append(PRDrawnStack(rows: Array(entry.rows.prefix(left)), stack: entry.stack))
            left -= min(entry.rows.count, left)
        }
        return shown
    }

    /// The rows a card shows, which the keys walk too, in the order of `cardRoutes`.
    func shown<Row>(_ rows: [Row], in card: RowCard) -> [Row] {
        if let folded = foldedShown(card) { return folded ? [] : rows }
        return foldsAtFive(card) && !expandedCards.contains(card) ? Array(rows.prefix(PRCards.shown)) : rows
    }

    /// A card that shows five rows, then Show N More: not one a filter shows whole, nor a group that opens whole from the foot (T-972).
    func foldsAtFive(_ card: RowCard) -> Bool { foldedShown(card) == nil && !cardFiltered(card) }

    /// A group that folds into the card's foot (T-961): true while folded, false once shown, nil for the others.
    func foldedShown(_ card: RowCard) -> Bool? {
        switch card {
        case .drafts, .snoozed, .dismissed, .archivedFiles, .archivedArtifacts: !expandedCards.contains(card)
        case .waiting: settings.prFilter != .all
        default: nil
        }
    }

    /// Show N More or Show Fewer; a selected row Show Fewer hides gives the selection to the last row still shown.
    func toggleExpanded(_ card: RowCard) {
        guard expandedCards.remove(card) != nil else {
            expandedCards.insert(card)
            return
        }
        let rows = cardRoutes(card)
        let folded = foldedShown(card) == nil ? PRCards.shown : 0
        if let index = rows.firstIndex(where: { $0.selectionKey == selectedItem }), index >= folded {
            selectedItem = folded > 0 ? rows[folded - 1].selectionKey : nil
        }
    }

    /// Opens or folds a stack (T-961); a selected row it hides gives the selection to its base.
    func toggleStack(_ base: String) {
        guard openStacks.remove(base) != nil else {
            openStacks.insert(base)
            return
        }
        guard let key = selectedItem, Self.section(ofItem: key) == .pullRequests,
              !sectionRoutes(.pullRequests).contains(where: { $0.selectionKey == key }) else { return }
        selectedItem = ModalRoute.github(base).selectionKey
        scrollTarget = selectedItem
    }

    /// → opens the selected base's stack, ← folds it, from its base or a PR in it (T-961). False when there's none to
    /// change, so the key goes on.
    func foldSelectedStack(open: Bool) -> Bool {
        guard search.isEmpty, let key = selectedItem, Self.section(ofItem: key) == .pullRequests else { return false }
        let selected = { (item: GitHubItem) in ModalRoute.github(item.url).selectionKey == key }
        let stack = prInbox.values.joined().first { stack in
            guard stack.count > 1 else { return false }
            let isOpen = openStacks.contains(stack[0].url)
            return open ? !isOpen && selected(stack[0]) : isOpen && stack.contains(where: selected)
        }
        guard let stack else { return false }
        toggleStack(stack[0].url)
        return true
    }
}
