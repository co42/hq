import AppKit

extension UITest {
    /// Quick Open's field has the keyboard from the first ⌘K after launch, and every one after it (T-684); typed, row 1 is
    /// the top hit, Tab shows all of the selected row's kind, and a closed session resumes on ⌘Return (T-966).
    static func quickOpenFocus(_ model: AppModel, _ ui: Driver) async {
        guard let app = AppDelegate.shared else { return await check("the app delegate", false) }
        app.freshQuickOpen()
        for round in ["the first", "a second"] {
            await ui.key("k", .command, code: 40)
            let panel = app.quickOpenPanel
            await check("\(round) Command-K opens Quick Open with its field taking the keyboard",
                        panel.isVisible && (panel.firstResponder as? NSTextView)?.delegate is QuickOpenField.Field,
                        String(describing: panel.firstResponder))
            panel.dismiss()
            await ui.settle(0.3)
        }

        // A closed session, typed: the top hit, Resume on ⌘Return.
        guard let closed = model.sessions.first(where: { $0.name == "CDN pull cron analysis" && $0.closedAt != nil }) else {
            return await check("the seed has a closed session", false)
        }
        await ui.key("k", .command, code: 40)
        await ui.type("cdn pull")
        await check("typed, row 1 is the top hit: the closed session", {
            let list = QuickOpen.list(model, query: model.quickOpenQuery)
            return list.headings[0]?.kind == nil && list.results.first?.route == .session(closed.id) && list.results.first?.kind == .closed
        }(), model.quickOpenQuery)
        await panelKey(ui, app.quickOpenPanel, "\r", code: 36, .command)
        await check("Command-Return resumes it and closes Quick Open", model.session(closed.id)?.closedAt == nil && !app.quickOpenPanel.isVisible,
                    "visible \(app.quickOpenPanel.isVisible), closed \(String(describing: model.session(closed.id)?.closedAt)), outline \(model.outlineKeyboard), "
                    + "responder \(String(describing: app.quickOpenPanel.firstResponder)), log \(model.ghosttyLog.suffix(2))")

        // Tab shows all of the selected row's kind, the selection kept; Tab again, the first three.
        await ui.key("k", .command, code: 40)
        await ui.type("re")
        let list = QuickOpen.list(model, query: model.quickOpenQuery)
        guard let row = list.results.indices.dropFirst().first(where: { at in
            list.headings.values.contains { $0.kind == list.results[at].kind && $0.more > 0 }
        }) else {
            app.quickOpenPanel.dismiss()
            return await check("“re” has a kind with more than three", false)
        }
        let picked = list.results[row]
        for _ in 0..<row { await ui.key(.down) }
        await ui.key(.tab)
        await check("Tab shows all of the selected row's kind and keeps the row", {
            let results = QuickOpen.results(model, query: model.quickOpenQuery, expanded: model.quickOpenExpanded)
            return model.quickOpenExpanded == picked.kind && results.indices.contains(model.quickOpenIndex)
                && results[model.quickOpenIndex].route == picked.route && results.filter { $0.kind == picked.kind }.count > QuickOpen.perKind
        }(), "\(String(describing: model.quickOpenExpanded)) at \(model.quickOpenIndex)")
        await ui.key(.tab)
        await check("Tab again shows its first three", model.quickOpenExpanded == nil && app.quickOpenPanel.isVisible)
        await ui.key(.tab)
        await check("and Tab all again", model.quickOpenExpanded == picked.kind)
        await ui.type("s")
        await check("a new query shows three again", model.quickOpenExpanded == nil && model.quickOpenQuery == "res", model.quickOpenQuery)
        app.quickOpenPanel.dismiss()
        await ui.settle(0.3)
    }

    /// A ⌘ key to the panel as an active app gives it, which a background copy doesn't (it has no key window): the panel's
    /// views, then the menu bar, then its field.
    private static func panelKey(_ ui: Driver, _ panel: NSPanel, _ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags) async {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: panel.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
        if !panel.performKeyEquivalent(with: event), NSApp.mainMenu?.performKeyEquivalent(with: event) != true {
            panel.firstResponder?.keyDown(with: event)
        }
        await ui.settle(0.2)
    }
}
