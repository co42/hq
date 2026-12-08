import AppKit
import HQKit
@testable import HQCore

extension SelfTest {
    /// Settings › Keys lists what the Task menu binds while the outline's rows have the keyboard (B, ⇧B, A and the others
    /// that are text keys too); the cards' rows the keys walk are the rows the cards show.
    static func pageFixChecks(_ model: AppModel) async {
        let keyboard = model.outlineKeyboard
        model.closeModal()
        model.outlineKeyboard = .rows
        let listed = Set(KeysSettings.all.flatMap { $0.1.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init) })
        func taskMenu() -> [NSMenuItem] {
            guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Task" })?.submenu else { return [] }
            // As when the user opens it: SwiftUI brings its items up to date then.
            menu.delegate?.menuNeedsUpdate?(menu)
            menu.delegate?.menuWillOpen?(menu)
            menu.update()
            menu.delegate?.menuDidClose?(menu)
            return menu.items
        }
        // The menus follow the model on SwiftUI's next update.
        for _ in 0..<40 where !taskMenu().contains(where: { $0.keyEquivalent == "b" && $0.keyEquivalentModifierMask.isEmpty }) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let keys = taskMenu().compactMap { item -> String? in
            guard !item.keyEquivalent.isEmpty else { return nil }
            let names: [String: String] = ["\r": "Return", "\u{7f}": "⌫", "\u{8}": "⌫",
                                           String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!): "↑",
                                           String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!): "↓",
                                           String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!): "←",
                                           String(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!): "→"]
            var flags = item.keyEquivalentModifierMask
            let key = item.keyEquivalent
            if key.count == 1, key.uppercased() == key, key.lowercased() != key { flags.insert(.shift) }
            let mods = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { flags.contains($0.0) }.map(\.1).joined()
            return mods + (names[key] ?? key.uppercased())
        }
        let unlisted = keys.filter { !listed.contains($0) }
        check("Settings › Keys lists every key the Task menu binds while the rows have the keyboard (\(keys.count))",
              keys.contains("B") && unlisted.isEmpty, "bound: \(keys.joined(separator: " ")); unlisted: \(unlisted.joined(separator: ", "))")
        model.outlineKeyboard = keyboard

        // Show N More: the rows the keys walk are the rows the card shows, past the fifth too.
        for item in model.prReplies { model.markGitHubRead(item.url) }
        let search = model.search
        model.search = ""
        let cards: [RowCard] = [.review, .fix, .merge, .waitingReview, .waiting, .files, .artifacts]
        // Waiting on others shown, as All shows it (T-961).
        let filter = model.settings.prFilter
        model.settings.prFilter = .all
        defer { model.settings.prFilter = filter }
        let folded = cards.map { model.shown(model.cardRoutes($0), in: $0).count }
        model.expandedCards = Set(cards)
        let open = cards.map { model.shown(model.cardRoutes($0), in: $0).count }
        check("Show N More opens a card to all its rows, and the keys walk them",
              open == cards.map { model.cardRoutes($0).count } && folded == cards.map { min(PRCards.shown, model.cardRoutes($0).count) }
              && model.sectionRoutes(.pullRequests).count == open[0..<5].reduce(0, +) && model.sectionRoutes(.files).count == open[5] + open[6],
              "folded \(folded), open \(open), all \(cards.map { model.cardRoutes($0).count }), PR rows \(model.sectionRoutes(.pullRequests).count), file rows \(model.sectionRoutes(.files).count)")
        model.expandedCards = []
        // T-972: drafts and Waiting on others open whole from the card's foot, so they offer no Show N More.
        check("Waiting on others, drafts, the dismissed and the archived, opened from the foot, offer no Show N More; the other groups do",
              !model.foldsAtFive(.waiting) && !model.foldsAtFive(.drafts) && !model.foldsAtFive(.dismissed) && !model.foldsAtFive(.archivedArtifacts) && model.foldsAtFive(.review) && model.foldsAtFive(.fix))

        // Stacked PRs (T-570): image-sync #80 to #85, each on the one before, together where #82 sat, base first.
        let pr = { (n: Int) in ModalRoute.github("https://github.com/acme/image-sync/pull/\(n)").selectionKey }
        let openStacks = model.openStacks
        model.openStacks = ["https://github.com/acme/image-sync/pull/80"]
        let yours = model.cardRoutes(.fix).map(\.selectionKey)
        check("an open stack's PRs sit together in their base's group, Fix, its base first, where its newest PR was",
              Array(yours.dropFirst().prefix(6)) == (80...85).map(pr), "\(yours)")
        // T-767: five rows at rest, whatever the stacks; one open and cut at the fifth goes on behind Show N More.
        let drawn = { (card: RowCard) in model.shownStacks(model.prStacks(card), in: card) }
        let rows = { (card: RowCard) in drawn(card).reduce(0) { $0 + $1.rows.count } }
        check("a PR card shows its first five rows, an open stack cut at the fifth",
              rows(.fix) == PRCards.shown && drawn(.fix).last?.rows.map(\.number) == [80, 81, 82, 83]
              && model.shown(yours, in: .fix).count == PRCards.shown && rows(.review) <= PRCards.shown,
              "\(drawn(.fix).map { $0.rows.map(\.number) }), \(model.shown(yours, in: .fix).count) of \(yours.count) rows walked")
        // T-955: a search folds a group at five rows too; every match a search brought back cost each keystroke.
        model.search = "image-sync"
        let matches = model.cardRoutes(.fix).count
        check("a search folds a PR group at its fifth row too, Show N More for the rest",
              matches > PRCards.shown && rows(.fix) == PRCards.shown, "\(rows(.fix)) drawn of \(matches) matches")
        model.openStacks = openStacks
        model.search = search
        sectionOrderChecks(model)
    }

    /// T-961: a stack folds to its base's row, → and ← open and fold it; a stacked PR that needs the user shows alone in its
    /// group too, "on #81", and once where its open stack is in the same group.
    static func stackFoldChecks(_ model: AppModel) {
        let search = model.search, openStacks = model.openStacks, selected = model.selectedItem, saved = model.github
        defer { model.search = search; model.openStacks = openStacks; model.selectedItem = selected; model.github = saved }
        model.search = ""
        model.openStacks = []
        let url = { (n: Int) in "https://github.com/acme/image-sync/pull/\(n)" }
        let key = { (n: Int) in ModalRoute.github(url(n)).selectionKey }
        let rows = { model.drawnRows(model.prStacks(.fix)).map(\.number) }
        check("a folded stack is its base's row: Fix draws #80 alone, its stack of six behind it",
              rows().contains(80) && !rows().contains(81) && model.prStacks(.fix).contains { $0.count == 6 && $0[0].number == 80 }, "\(rows())")
        model.selectedItem = key(80)
        check("← on a folded stack's base lets the key go on", !model.foldSelectedStack(open: false))
        let opened = model.foldSelectedStack(open: true)
        let open = rows()
        check("→ on its base opens it in place, each PR its own row", opened && open.firstIndex(of: 80).map { Array(open[$0...].prefix(6)) } == Array(80...85), "\(open)")
        model.selectedItem = key(83)
        let folded = model.foldSelectedStack(open: false)
        check("← from a PR in it folds it and selects its base", folded && model.openStacks.isEmpty && model.selectedItem == key(80),
              "\(folded), \(model.openStacks), \(model.selectedItem ?? "none")")
        model.search = "bench"
        check("a search shows a stack open", model.drawnRows(model.prStacks(.fix)).map(\.number).contains(83))
        model.search = ""
        // #82 with changes requested: in Fix on its own too, "on #81".
        guard var changed = saved, let index = changed.items.firstIndex(where: { $0.url == url(82) }) else {
            return check("the seed has image-sync #82", false)
        }
        changed.items[index].review = .changesRequested
        model.github = changed
        let entries = model.prStacks(.fix)
        let alone = entries.first { $0.count == 1 && $0[0].number == 82 }?[0]
        check("a stacked PR that needs the user shows alone in its group too, on #81, its stack whole",
              alone.flatMap(model.prStackedOn) == 81 && entries.contains { $0.count == 6 } && rows().filter { $0 == 82 }.count == 1, "\(rows())")
        model.openStacks = [url(80)]
        check("while its stack is open in the same group it shows there only", rows().filter { $0 == 82 }.count == 1, "\(rows())")
        check("the keys walk it once; hq ls prs lists it once, in Fix",
              model.sectionRoutes(.pullRequests).filter { $0.selectionKey == key(82) }.count == 1
              && AppModel.prListed(model.prInbox, under: .active).filter { $0.item.number == 82 }.map(\.group) == [.fix])
        model.openStacks = []
        // A stacked PR snoozed or dismissed shows alone under Snoozed or Dismissed, its stack whole (2026-12-08).
        model.github = saved
        model.dismissReview(url(83))
        let dismissed = model.prInbox[.dismissed] ?? []
        let aloneThere = dismissed.contains { $0.count == 1 && $0[0].number == 83 }
        let stackWhole = model.prStacks(.fix).contains { $0.count == 6 }
        let listedIn = AppModel.prListed(model.prInbox, under: .all).filter { $0.item.number == 83 }.map(\.group)
        check("a dismissed PR in a stack shows alone under Dismissed, its stack whole in Fix", aloneThere && stackWhole && listedIn == [.dismissed],
              "\(dismissed.map { $0.map(\.number) }) \(listedIn)")
        model.bringBackReview(url(83))
        let snooze = model.remind("Later", at: model.now.addingTimeInterval(3600), links: [key(84)])
        let snoozed: [[GitHubItem]] = model.prInbox[.snoozed] ?? []
        let snoozedAlone = snoozed.contains { $0.count == 1 && $0[0].number == 84 }
        check("a snoozed PR in a stack shows alone under Snoozed", snoozedAlone, "\(snoozed.map { $0.map(\.number) })")
        model.removeNotice(snooze.id)
    }

    /// T-924: the page's section order, set in Settings: kept whole from what was saved, remembered, followed by Tab.
    private static func sectionOrderChecks(_ model: AppModel) {
        check("a saved order is made whole: unknown names dropped, a repeat once, a missing section at its default place",
              PageSection.ordered(["tasks", "nope", "tasks", "sessions"]) == [.tasks, .sessions, .pullRequests, .files] && PageSection.ordered(nil) == PageSection.allCases)
        let folded = model.settings.folded
        defer { model.settings.sectionOrder = PageSection.allCases; model.settings.folded = folded; model.selectSection(nil); model.sectionFocus = nil }
        model.settings.folded = []
        model.dropSection(.files, onto: .sessions)
        check("a section dragged first leads the order, and it's remembered", model.settings.sectionOrder == [.files, .sessions, .pullRequests, .tasks]
              && Prefs.settings.value?.sectionOrder == [.files, .sessions, .pullRequests, .tasks], "\(model.settings.sectionOrder)")
        check("Tab follows the order, round the page", model.moveSection(from: .tasks, by: 1) == .files && model.moveSection(from: .files, by: -1) == .tasks,
              "\(String(describing: model.moveSection(from: .tasks, by: 1)))")
        model.settings.sectionOrder = PageSection.allCases
        model.dropSection(.sessions, onto: .tasks)
        check("dropped onto a section further down, it takes that one's place", model.settings.sectionOrder == [.pullRequests, .tasks, .sessions, .files], "\(model.settings.sectionOrder)")
        check("dropped onto itself, nothing moves", !model.dropSection(.tasks, onto: .tasks))
        model.settings.sectionOrder = PageSection.allCases
        check("Reset to Default brings the default order back", Prefs.settings.value?.sectionOrder == PageSection.allCases)
    }
}
