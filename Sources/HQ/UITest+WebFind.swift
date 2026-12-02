import AppKit

/// Find in a web page (T-876): ⌘F opens the bar with the keyboard in it, typing marks every match and counts them, ⌘G and
/// ⇧⌘G move, Return moves on, Escape closes the bar and keeps the window. A PR's page has it too.
extension UITest {
    static func webFind(_ model: AppModel, _ ui: Driver) async {
        guard let artifact = model.artifacts.first else { return await check("an artifact to open", false) }
        model.open(.artifact(artifact.id))
        await ui.until(5) { model.webFind?.web.map { !$0.isLoading && $0.url != nil } == true }
        guard let find = model.webFind else { return await check("the artifact's page takes Find", false) }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping }
        await check("⌘F opens the find bar over the page, the keyboard in its field", find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping,
                    "\(find.shown) \(ui.sheetResponder)")
        // The stand-in says "upload" twice, in a frame of its own as claude.ai shows an artifact: "Upload p99", "Retries per upload".
        await ui.type("upload")
        await ui.until(2) { find.count >= 2 && find.index == 1 }
        let count = find.count
        await check("typing finds every match, the first shown: 1 of n", find.query == "upload" && find.index == 1 && count >= 2 && find.status == "1 of \(count)",
                    "\(find.query): \(find.status)")
        let marks = await find.marks()
        await check("every match is marked in the page, the one shown apart", marks.all == count && marks.current == 1, "\(marks)")
        await ui.key("g", .command, code: 5)
        await ui.until(2) { find.index == 2 }
        await check("⌘G goes to the next match", find.index == 2, find.status)
        await ui.key("g", [.command, .shift], code: 5)
        await ui.until(2) { find.index == 1 }
        await check("⇧⌘G goes back", find.index == 1, find.status)
        await ui.key(.return)
        await ui.until(2) { find.index == 2 }
        await check("Return in the field goes to the next one", find.index == 2, find.status)
        await ui.type("zqx")
        await ui.until(2) { find.count == 0 }
        await check("words the page doesn't hold: Not found", find.status == "Not found", find.status)
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        let left = await find.marks()
        await check("Escape closes the bar, its marks go, the window stays", !find.shown && ui.anchor("find-bar") == nil && left.all == 0
                    && model.modal == .artifact(artifact.id), "\(find.shown) \(left) \(String(describing: model.modal))")
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.sheetIsTyping }
        await check("⌘F again brings it back with the words typed", find.shown && find.query == "zqx" && ui.sheetIsTyping, find.query)
        if let web = find.web { web.window?.makeFirstResponder(web) }
        await ui.settle(0.2)
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        await check("Escape with the page's keyboard closes the bar too, the window stays", !find.shown && model.modal == .artifact(artifact.id),
                    "\(find.shown) \(String(describing: model.modal))")

        guard let pr = (model.github?.items ?? []).first(where: { $0.kind == .pullRequest }) else { return await check("a PR to open", false) }
        model.open(.github(pr.url))
        await ui.until(5) { model.webFind !== find && model.webFind?.web.map { !$0.isLoading && $0.url != nil } == true }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { model.webFind?.shown == true }
        await check("a PR's page has the same find bar", model.webFind !== find && model.webFind?.shown == true && ui.anchor("find-bar") != nil)
        await ui.key(.escape)
        await ui.until(2) { model.webFind?.shown == false }
        model.closeModal()
        await ui.settle(0.5)
    }
}
