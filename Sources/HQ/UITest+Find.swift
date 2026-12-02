import AppKit

/// Find in a web page (T-876): ⌘F opens the bar with the keyboard in it, typing marks every match and counts them, ⌘G and
/// ⇧⌘G move, Return moves on, Escape closes the bar and keeps the window. A PR's page has it too.
extension UITest {
    static func webFind(_ model: AppModel, _ ui: Driver) async {
        guard let artifact = model.artifacts.first else { return await check("an artifact to open", false) }
        model.open(.artifact(artifact.id))
        await ui.until(5) { model.pageFind?.web?.web.map { !$0.isLoading && $0.url != nil } == true }
        guard let find = model.pageFind else { return await check("the artifact's page takes Find", false) }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping }
        await check("⌘F opens the find bar over the page, the keyboard in its field", find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping,
                    "\(find.shown) \(ui.sheetResponder)")
        await check("the bar floats centered at the foot of the page", floatsAtFoot(ui, page: nil), floatPlace(ui, page: nil))
        // The stand-in says "upload" twice, in a frame of its own as claude.ai shows an artifact: "Upload p99", "Retries per upload".
        await ui.type("upload")
        await ui.until(2) { find.count >= 2 && find.index == 1 }
        let count = find.count
        await check("typing finds every match, the first shown: 1 of n", find.query == "upload" && find.index == 1 && count >= 2 && find.status == "1 of \(count)",
                    "\(find.query): \(find.status)")
        let marks = await find.searcher.marks()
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
        let left = await find.searcher.marks()
        await check("Escape closes the bar, its marks go, the window stays", !find.shown && ui.anchor("find-bar") == nil && left.all == 0
                    && model.modal == .artifact(artifact.id), "\(find.shown) \(left) \(String(describing: model.modal))")
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.sheetIsTyping }
        await check("⌘F again brings it back with the words typed", find.shown && find.query == "zqx" && ui.sheetIsTyping, find.query)
        if let web = find.web?.web { web.window?.makeFirstResponder(web) }
        await ui.settle(0.2)
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        await check("Escape with the page's keyboard closes the bar too, the window stays", !find.shown && model.modal == .artifact(artifact.id),
                    "\(find.shown) \(String(describing: model.modal))")

        guard let pr = (model.github?.items ?? []).first(where: { $0.kind == .pullRequest }) else { return await check("a PR to open", false) }
        model.open(.github(pr.url))
        await ui.until(5) { model.pageFind !== find && model.pageFind?.web?.web.map { !$0.isLoading && $0.url != nil } == true }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { model.pageFind?.shown == true }
        await check("a PR's page has the same find bar", model.pageFind !== find && model.pageFind?.shown == true && ui.anchor("find-bar") != nil)
        await ui.key(.escape)
        await ui.until(2) { model.pageFind?.shown == false }
        model.closeModal()
        await ui.settle(0.5)
    }

    /// Find in a file's window (T-922): the same bar and keys over the note as it shows; every match marked in its text,
    /// table cells and code included; the one shown scrolled to.
    static func fileFind(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        let filler = String(repeating: "Words to scroll past, nothing to find here.\n\n", count: 60)
        let body = "# Find in a note\n\nThe first needle is here.\n\n" + filler + "A paragraph near the end holds a needle.\n\n"
            + "| Part | Notes |\n|---|---|\n| one | a needle in a cell |\n\n```\nlet needle = 1\n```\n\n- an item with a Needle\n"
        guard let file = model.addFile(title: "Find in a note", body: body) else { return await check("a note to search", false) }
        model.open(.file(file.id))
        await ui.until(3) { ui.anchor("file-text") != nil }
        guard let find = model.pageFind, find.markdown != nil else { return await check("a file's window takes Find", false) }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping }
        await check("⌘F in a file's window opens the find bar, the keyboard in its field", find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping,
                    "\(find.shown) \(ui.sheetResponder)")
        await check("the bar floats centered at the foot, the page running on under it", floatsAtFoot(ui, page: "file-page"), floatPlace(ui, page: "file-page"))
        await ui.type("needle")
        await ui.until(2) { find.count == 5 && find.index == 1 }
        let marks = await find.searcher.marks()
        await check("every match in the note is found, in a paragraph, a table cell, code and a list item, without case: 1 of 5",
                    find.status == "1 of 5" && marks.all == 5 && marks.current == 1, "\(find.status) \(marks)")
        await check("the match shown is marked where it shows, in view", currentInView(), "\(String(describing: find.markdown?.current))")
        let top = model.pageOffsets[.file(file.id)] ?? 0
        await ui.key("g", .command, code: 5)
        await ui.until(2) { find.index == 2 && (model.pageOffsets[.file(file.id)] ?? 0) > top + 100 && currentInView() }
        await check("⌘G goes to the next match, far down, and the page scrolls to it", find.index == 2 && (model.pageOffsets[.file(file.id)] ?? 0) > top + 100 && currentInView(),
                    "\(find.status) at \(model.pageOffsets[.file(file.id)] ?? -1)")
        await ui.key("g", .command, code: 5)
        await ui.until(2) { find.index == 3 && find.markdown?.current?.unit.hasSuffix(".1.1") == true && currentInView() }
        await check("then the one in the table's cell, in view", find.index == 3 && find.markdown?.current?.unit.hasSuffix(".1.1") == true && currentInView(),
                    "\(String(describing: find.markdown?.current))")
        await ui.key("g", [.command, .shift], code: 5)
        await ui.until(2) { find.index == 2 }
        await check("⇧⌘G goes back", find.index == 2, find.status)
        await ui.key(.return)
        await ui.key(.return)
        await ui.key(.return)
        await ui.key(.return)
        await ui.until(2) { find.index == 1 && currentInView() }
        await check("Return goes on, around to the first, back up the page", find.index == 1 && currentInView(), "\(find.status) at \(model.pageOffsets[.file(file.id)] ?? -1)")
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        let left = await find.searcher.marks()
        await check("Escape closes the bar, its marks go, the note stays", !find.shown && ui.anchor("find-bar") == nil && left.all == 0 && model.modal == .file(file.id),
                    "\(find.shown) \(left) \(String(describing: model.modal))")
        model.closeModal()
        await ui.settle(0.5)

        /// The text holding the match shown is drawn and shows in the page.
        func currentInView() -> Bool {
            UITest.anchors["find-current", default: []].compactMap(\.view).contains { $0.window != nil && !$0.visibleRect.isEmpty }
        }
    }

    /// The find bar floats centered over the window, `Metric.findBarInset` above its foot (T-923); with `page`, that page
    /// runs on under it.
    private static func floatsAtFoot(_ ui: Driver, page: String?) -> Bool {
        guard let bar = ui.anchorFrame("find-bar"), let content = ui.window.attachedSheet?.contentView?.bounds else { return false }
        let centered = abs(bar.midX - content.midX) < 2
        let atFoot = abs(bar.minY - Metric.findBarInset) < 2
        guard let page else { return centered && atFoot }
        return centered && atFoot && (ui.anchorFrame(page).map { $0.minY < bar.minY } ?? false)
    }

    private static func floatPlace(_ ui: Driver, page: String?) -> String {
        "bar \(String(describing: ui.anchorFrame("find-bar"))) in \(String(describing: ui.window.attachedSheet?.contentView?.bounds)), page \(page.map { String(describing: ui.anchorFrame($0)) } ?? "-")"
    }
}
