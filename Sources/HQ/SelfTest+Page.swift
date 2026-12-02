import AppKit
import HQKit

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
        let search = model.search
        model.search = ""
        let cards: [RowCard] = [.review, .fix, .merge, .waitingReview, .waiting, .files, .artifacts]
        let folded = cards.map { model.shown(model.cardRoutes($0), in: $0).count }
        model.expandedCards = Set(cards)
        let open = cards.map { model.shown(model.cardRoutes($0), in: $0).count }
        check("Show N More opens a card to all its rows, and the keys walk them",
              open == cards.map { model.cardRoutes($0).count } && folded == cards.map { min(PRCards.shown, model.cardRoutes($0).count) }
              && model.sectionRoutes(.pullRequests).count == open[0..<5].reduce(0, +) && model.sectionRoutes(.files).count == open[5] + open[6],
              "folded \(folded), open \(open)")
        model.expandedCards = []

        // Stacked PRs (T-570): image-sync #80 to #85, each on the one before, together where #82 sat, base first.
        let pr = { (n: Int) in ModalRoute.github("https://github.com/acme/image-sync/pull/\(n)").selectionKey }
        let yours = model.cardRoutes(.fix).map(\.selectionKey)
        check("a stack's PRs sit together in their base's group, Fix, its base first, where its newest PR was",
              Array(yours.dropFirst().prefix(6)) == (80...85).map(pr), "\(yours)")
        // T-767: five rows at rest, whatever the stacks; one cut at the fifth goes on behind Show N More.
        let drawn = { (card: RowCard) in model.shownStacks(model.prStacks(card), in: card) }
        check("a folded PR card shows its first five rows, a stack cut at the fifth",
              drawn(.fix).joined().count == PRCards.shown && drawn(.fix).last?.map(\.number) == [80, 81, 82, 83]
              && model.shown(yours, in: .fix).count == PRCards.shown && drawn(.review).joined().count <= PRCards.shown,
              "\(drawn(.fix).map { $0.map(\.number) }), \(model.shown(yours, in: .fix).count) of \(yours.count) rows walked")
        model.search = search
        sectionOrderChecks(model)
    }

    /// T-924: the page's section order, set in Settings: kept whole from what was saved, remembered, followed by Tab.
    private static func sectionOrderChecks(_ model: AppModel) {
        check("a saved order is made whole: unknown names dropped, a repeat once, a missing section at its default place",
              PageSection.ordered(["tasks", "nope", "tasks", "sessions"]) == [.tasks, .sessions, .pullRequests, .files] && PageSection.ordered(nil) == PageSection.allCases)
        let folded = model.folded
        defer { model.sectionOrder = PageSection.allCases; model.folded = folded; model.selectSection(nil); model.sectionFocus = nil }
        model.folded = []
        model.dropSection(.files, onto: .sessions)
        check("a section dragged first leads the order, and it's remembered", model.sectionOrder == [.files, .sessions, .pullRequests, .tasks]
              && Prefs.defaults.array(forKey: "page.order") as? [String] == ["files", "sessions", "pullRequests", "tasks"], "\(model.sectionOrder)")
        check("Tab follows the order, round the page", model.moveSection(from: .tasks, by: 1) == .files && model.moveSection(from: .files, by: -1) == .tasks,
              "\(String(describing: model.moveSection(from: .tasks, by: 1)))")
        model.sectionOrder = PageSection.allCases
        model.dropSection(.sessions, onto: .tasks)
        check("dropped onto a section further down, it takes that one's place", model.sectionOrder == [.pullRequests, .tasks, .sessions, .files], "\(model.sectionOrder)")
        check("dropped onto itself, nothing moves", !model.dropSection(.tasks, onto: .tasks))
        model.sectionOrder = PageSection.allCases
        check("Reset to Default brings the default order back", Prefs.defaults.array(forKey: "page.order") as? [String] == PageSection.allCases.map(\.rawValue))
    }
}
