import AppKit
import HQKit
import SwiftUI

/// The page's cards and grid, and the modal: keys past a card's fifth row, the modal's own selection, New File… and
/// Import Artifact… as sheets, the grid under a filtered or busy drag, a PR page a poll drops, Escape in forms over a modal,
/// ⇧⌘B on a subtask in its task's window.
extension UITest {
    static func pageFixes(_ model: AppModel, _ ui: Driver) async {
        await stackPastFive(model, ui)
        await scenario(model, ui)
        await waitingFoldLine(model, ui)
        await scenario(model, ui)
        await narrowRows(model, ui)
        await scenario(model, ui)
        // The date column, as wide windows draw it: under 900 pt a PR's date is in its byline (T-961).
        let wide = await ui.atLeast(width: Metric.narrowWindow + Space.section) { await dateColumns(model, ui) }
        if !wide { fail("a screen wider than 900 pt", "\(Int(ui.window.screen?.visibleFrame.width ?? 0)) pt") }
        await scenario(model, ui)
        await keysPastFive(model, ui)
        await scenario(model, ui)
        await capsAtTwenty(model, ui)
        await scenario(model, ui)
        await modalSelection(model, ui)
        await scenario(model, ui)
        await fileSheets(model, ui)
        await scenario(model, ui)
        await filteredGridDrag(model, ui)
        await scenario(model, ui)
        await gridHoldsUnderDrag(model, ui)
        await scenario(model, ui)
        await prPageStays(model, ui)
        await scenario(model, ui)
        await escapeInForms(model, ui)
        await scenario(model, ui)
        await subtaskToBacklog(model, ui)
        await scenario(model, ui)
        await zoomSteps(model, ui)
        await scenario(model, ui)
        await sheetsFollowZoom(model, ui)
        await scenario(model, ui)
        await linkRows(model, ui)
        await scenario(model, ui)
        await pinnedHeaders(model, ui)
    }

    /// Every header hand-over, a point at a time, in both of Sessions' places: from the window's top to half a header above
    /// the line, the window draws the same while the next header pushes the pinned one away, so nothing scrolled past
    /// shows there; the toolbar's glass draws over the same band throughout (T-980).
    static func headerHandOvers(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let scroll = outline.enclosingScrollView, let document = scroll.documentView else {
            return fail("the page scrolls")
        }
        let order = model.sectionOrder
        defer {
            model.sectionOrder = order
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        let line = ui.window.contentLayoutRect.maxY, header = Metric.sectionBar, height = ui.window.frame.height
        // The band's strip a pushed header never reaches, from the window's top (image coordinates, points).
        let strip = CGRect(x: 0, y: 0, width: ui.window.frame.width, height: (height - line - header / 2).rounded(.down))
        func move(by: CGFloat) {
            let origin = scroll.contentView.bounds.origin.y
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? origin + by : origin - by))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        let moved = PageSection.allCases.filter { $0 != .sessions }
        for sections in [PageSection.allCases, [moved[0], .sessions] + moved.dropFirst()] {
            model.sectionOrder = sections
            await Driver.holdStill(1, drawn: true)
            // Moved, only Sessions arriving: its leaving, drawn over the next one, is the first order's.
            for (from, to) in zip(sections, sections.dropFirst()) where sections == PageSection.allCases || to == .sessions {
                let name = "\(from.rawValue)'s pinned header handing over to \(to.rawValue)'s shows nothing scrolled past over them"
                // Its top a point before it meets the pinned header, then up a point at a time until it's pinned.
                guard let top = ui.anchorFrame("page-section:\(to.rawValue)")?.maxY else { fail(name, "no section"); continue }
                move(by: line - header - 1 - top)
                await Driver.holdStill(1, drawn: true)
                // Who waits breathes on its own glass in the toolbar: left out.
                let faces = ui.anchorFrame("waiting").map { CGRect(x: $0.minX, y: height - $0.maxY, width: $0.width, height: $0.height).insetBy(dx: -2, dy: -2) }
                guard !UITest.skipHidden(name) else { continue }
                guard let capture = await Snapshot.Strip(ui.window, strip), let base = await capture.pixels(except: faces) else {
                    if !UITest.skipHidden(name) { fail(name, "no capture: \(Snapshot.whyNoCapture(ui.window))") }
                    continue
                }
                var worst = (count: 0, at: 0, pixels: base), missed = 0
                var locked = false
                let steps = Int(header) + 3
                for step in 1...steps {
                    move(by: 1)
                    await Driver.holdStill(0.2, drawn: true)
                    locked = locked || Snapshot.screenHidden
                    guard let pixels = await capture.pixels(except: faces) else { missed += 1; continue }
                    let count = base.differing(pixels)
                    if count > worst.count { worst = (count, step, pixels) }
                }
                if UITest.skipHidden(name, wasHidden: locked) { continue }
                let reached = (ui.anchorFrame("page-section:\(to.rawValue)")?.maxY ?? 0) - line
                // Where it changed, and both captures beside the run's store.
                var changed = ""
                if worst.count > 0 {
                    let path = (ProcessInfo.processInfo.environment["APP_STORE"] ?? "/tmp/HQ-ui") + "-handover-\(from.rawValue)-\(to.rawValue)"
                    _ = Snapshot.encode(base.image, to: path + "-before.png")
                    _ = Snapshot.encode(worst.pixels.image, to: path + "-at-\(worst.at).png")
                    changed = " in \(base.box(differingFrom: worst.pixels).integral) of the \(Int(strip.width))×\(Int(strip.height)) strip, captures in \(path)-*.png"
                }
                await check(name, worst.count == 0 && missed == 0 && reached > 0,
                            "\(worst.count) pixels changed at \(worst.at) of \(steps) points\(changed), \(missed) not captured, its top \(Int(reached)) pt past the line")
            }
        }
    }

    /// Every form sheet grows with the zoom: its header and its buttons stay inside it, at the user's 115% and at 150% (T-446),
    /// and it stays inside a half-laptop window, its fields scrolling (T-564).
    private static func sheetsFollowZoom(_ model: AppModel, _ ui: Driver) async {
        let forms: [(ModalRoute, String)] = [(.start, "start-button"), (.newTask(.todo), "new-task-add"), (.newReminder, "new-reminder-add"),
                                             (.newFile, "new-file-create"), (.importArtifact, "import-add")]
        let frame = ui.window.frame
        ui.window.setContentSize(NSSize(width: 756, height: 640)) // grid: ok a half-laptop window
        for zoom in [1.15, 1.5] as [CGFloat] {
            model.zoom = zoom
            for (route, button) in forms {
                if route == .start { model.beginStart() } else { model.open(route) }
                /// The parts of the sheet that run past its edges.
                func cut() -> [String] {
                    guard let sheet = ui.window.attachedSheet, let bounds = sheet.contentView?.bounds.insetBy(dx: -0.5, dy: -0.5) else { return ["no sheet"] }
                    let shown = [button, "\(button)-off"].first { ui.anchorFrame($0) != nil } ?? button
                    return ["modal-close", shown].filter { name in ui.anchorFrame(name).map { !bounds.contains($0) } ?? true }
                        .map { "\($0) at \(ui.anchorFrame($0)?.integral ?? .zero) in \(sheet.frame.size)" }
                        + (sheet.frame.width > ui.window.frame.width + 0.5 || sheet.frame.height > ui.window.frame.height + 0.5 ? ["the sheet, \(sheet.frame.size) in a \(ui.window.frame.size) window"] : [])
                }
                await ui.settle(0.3)
                await check("at \(Int((zoom * 100).rounded()))%, \(model.title(of: route)) shows its header and its buttons whole, inside the window", cut().isEmpty, cut().joined(separator: ", "))
                model.closeModal()
                await ui.until { ui.window.attachedSheet == nil }
            }
        }
        ui.window.setFrame(frame, display: true)
        model.zoom = 1
    }

    /// View › Zoom In, Zoom Out and Actual Size, as choosing them does. An inactive app's menu bar keeps the state it had,
    /// so a background run takes their actions; `MenuState`, which turns them on and off, is checked at each step.
    private static func chooseView(_ model: AppModel, _ title: String) {
        if NSApp.isActive, let view = NSApp.mainMenu?.items.first(where: { $0.title == "View" })?.submenu,
           let item = view.items.first(where: { $0.title == title && $0.isEnabled }) {
            return view.performActionForItem(at: view.index(of: item))
        }
        switch title {
        case "Zoom In": model.zoom(by: 1)
        case "Zoom Out": model.zoom(by: -1)
        default: model.zoom = 1
        }
    }

    /// Each zoom step lays the page out at once, as a launch at that zoom does: the column, the sky over it, the problem
    /// banner, the section bar and Quick Open take the step's sizes.
    private static func zoomSteps(_ model: AppModel, _ ui: Driver) async {
        model.problem = .githubSignedOut
        await ui.settle(0.4)
        func probe(_ name: String) -> NSView? { UITest.anchors[name, default: []].compactMap(\.view).last { $0.window === ui.window } }
        func gap(_ found: CGFloat?, _ wanted: CGFloat) -> String { found.map { abs($0 - wanted) < 1 ? "" : "\($0) for \(wanted)" } ?? "none for \(wanted)" }
        /// What's off at this zoom, or nothing.
        func off() -> [String] {
            ui.window.layoutIfNeeded()
            guard let column = probe("page-column"), let visible = column.enclosingScrollView?.contentView.bounds.width else { return ["no column"] }
            let wanted = CockpitView.column(visible)
            let sky = ui.find(SkyLayerView.self, in: ui.window.contentView)
            let bar = probe("section-bar").map { $0.convert($0.bounds, to: nil).height }
            let shows = model.windowSize.width >= Metric.sectionBarWindow
            var off = [
                "column " + gap(column.bounds.width, wanted.width),
                "inset " + gap(column.convert(column.bounds, to: column.enclosingScrollView?.contentView).minX, wanted.inset),
                "banner " + gap(probe("problem-banner")?.bounds.width, wanted.width),
                "sky " + gap(sky?.bounds.height, Metric.skyHeight),
                "section bar " + (shows ? gap(bar, Metric.sectionBarItem + Metric.lineGap * 2) : bar == nil ? "" : "shown below \(Metric.sectionBarWindow)"),
                // View's Zoom In, Zoom Out and Actual Size turn on and off by it.
                "menu " + (MenuState.shared.zoom == model.zoom ? "" : "at \(MenuState.shared.zoom)"),
            ]
            if let panel = AppDelegate.shared?.quickOpenPanel {
                off.append("Quick Open " + gap(panel.contentLayoutRect.width, Metric.quickOpenWidth))
            }
            return off.filter { !$0.hasSuffix(" ") }
        }
        // Scroll bars shown always, as with a mouse plugged in: the page shows none, its column keeps the whole width (T-974).
        let page = probe("page-column")?.enclosingScrollView, style = page?.scrollerStyle
        page?.scrollerStyle = .legacy
        defer { if let style { page?.scrollerStyle = style } }
        await check("with scroll bars shown always, the page shows none and its column keeps the whole width",
                    page.map { (!$0.hasVerticalScroller || $0.verticalScroller?.isHidden != false) && $0.contentView.bounds.width >= $0.bounds.width - 1 } == true && off().isEmpty, (off() + ["clip \(page?.contentView.bounds.width ?? 0) of \(page?.bounds.width ?? 0), document \(page?.documentView?.frame.width ?? 0), scroller \(page?.verticalScroller?.isHidden == false)"]).joined(separator: ", "))
        // Quick Open made at 100%, as the first ⌘K makes it.
        _ = AppDelegate.shared?.quickOpenPanel.frame
        for (title, zoom) in [("Zoom In", 1.15), ("Zoom In", 1.3), ("Zoom In", 1.5), ("Zoom Out", 1.3), ("Zoom Out", 1.15), ("Zoom Out", 1), ("Zoom Out", 0.85), ("Actual Size", 1)] as [(String, CGFloat)] {
            chooseView(model, title)
            AppDelegate.shared?.quickOpenPanel.fit()
            await check("View › \(title) to \(Int((zoom * 100).rounded()))%: the page's column, sky, banner, section bar and Quick Open follow at once",
                        model.zoom == zoom && off().isEmpty, "zoom \(model.zoom): \(off().joined(separator: ", "))")
        }
        model.problem = nil
    }

    /// A task's window lists every kind of link under one title, each with its kind's icon: a PR or an issue GitHub
    /// hasn't brought yet too.
    private static func linkRows(_ model: AppModel, _ ui: Driver) async {
        let pr = "https://github.com/acme/registry/pull/9001", issue = SeedData.unfetchedIssue
        guard let task = model.addTask(status: .todo, title: "Every kind of link"), let file = model.addFile(title: "Linked note"),
              let artifact = model.artifacts.first?.id, model.githubItem(pr) == nil, model.githubItem(issue) == nil else {
            return fail("a task, a file, an artifact and two GitHub links HQ hasn't fetched")
        }
        let routes: [ModalRoute] = [.github(pr), .github(issue), .file(file.id), .artifact(artifact), .slack(SlackService.fixtureLink), .web(SeedData.webLink)]
        for route in routes { model.link(route, to: task.id) }
        await endUndoGroup(model)
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.6)
        func missing() -> [String] {
            routes.filter { route in
                guard let icon = ui.anchorFrame("kind-icon:\(route.selectionKey)"), let row = ui.anchorFrame("row:\(route.selectionKey)") else { return true }
                return icon.width < 1 || !row.insetBy(dx: -0.5, dy: -0.5).contains(icon)
            }.map(\.selectionKey)
        }
        await check("each link's row in a task's window shows its kind's icon, a PR and an issue not fetched yet too", missing().isEmpty,
                    "no icon: \(missing())")
        await check("and their group's title names every kind: Links", ui.anchorFrame("group:Links") != nil)
        model.closeModal()
        await ui.until(2) { ui.window.attachedSheet == nil }
    }

    /// A key pressed in the sheet, as AppKit gives it to the key window: its key equivalents first (a button's shortcut),
    /// then its first responder. A background run's sheet is never key, so the window gets it directly.
    private static func sheetKey(_ ui: Driver, _ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16) async {
        guard let sheet = ui.window.attachedSheet,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: sheet.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
        if !sheet.performKeyEquivalent(with: event) { sheet.sendEvent(event) }
        await ui.settle(0.4)
    }

    /// Text typed into the field that has the sheet's keyboard, as its editor takes it.
    private static func typeInSheet(_ ui: Driver, _ text: String) async {
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.2)
    }

    /// PR, file and artifact rows show their date in one column (T-939): the same distance from their card's right edge.
    private static func dateColumns(_ model: AppModel, _ ui: Driver) async {
        model.search = ""
        if model.listedFiles.isEmpty { _ = model.addFile(title: "Dated note") }
        if model.listedArtifacts.isEmpty { _ = model.importArtifact(URL(string: "https://claude.ai/artifact/uitest-dated")!, title: "Dated page") }
        await ui.settle(0.5)
        let pr = model.sectionRoutes(.pullRequests).first, file = model.listedFiles.first, artifact = model.listedArtifacts.first
        guard let pr, let file, let artifact else {
            return fail("a PR, a file and an artifact", "\(model.sectionRoutes(.pullRequests).count) PRs, \(model.listedFiles.count) files, \(model.listedArtifacts.count) artifacts")
        }
        let keys = ["inbox": pr.selectionKey, "files": ModalRoute.file(file.id).selectionKey, "artifacts": ModalRoute.artifact(artifact.id).selectionKey]
        // How far each card's date column ends from the card's right edge.
        // Where each card's date column starts and ends, from the card's right edge.
        let column = { (card: String) -> String? in
            guard let date = ui.anchorFrame("date:\(keys[card]!)"), let frame = ui.anchorFrame("card:\(card)") else { return nil }
            return "\(Int((frame.maxX - date.minX).rounded()))–\(Int((frame.maxX - date.maxX).rounded()))"
        }
        await ui.until(3) { ["inbox", "files", "artifacts"].allSatisfy { column($0) != nil } }
        let columns = ["inbox", "files", "artifacts"].map(column)
        await check("PR, file and artifact rows show their date in one column, the same place in their cards",
                    columns.allSatisfy { $0 != nil } && Set(columns).count == 1, "\(columns.map { $0 ?? "none" })")
        // T-946: a review someone else approved says "Waiting for you" in the pill's column, never wider over the title.
        let approved = (model.prInbox[.review] ?? []).joined().first { $0.review == .approved && model.waitsForReview($0) }
        let widths = { model.prInbox.values.joined().joined().compactMap { ui.anchorFrame("pill:\($0.url)").map { Int($0.width.rounded()) } } }
        await ui.until(3) { approved.flatMap { ui.anchorFrame("pill:\($0.url)") } != nil }
        await check("every PR row's pill keeps its column, a review someone else approved too",
                    approved.flatMap { ui.anchorFrame("pill:\($0.url)") } != nil && !widths().isEmpty
                    && Set(widths()) == [Int(Metric.rowStatus.rounded())],
                    "approved \(approved.map { "#\($0.number)" } ?? "none"), widths \(widths()), column \(Metric.rowStatus)")
        // T-945: an open PR's pill starts with its review's seal, inside its column; a Replies row's has none.
        // Read again as the check waits: the rows drawn and their seals.
        func sealed() -> [GitHubItem] {
            model.prInbox.values.joined().joined().filter { ui.anchorFrame("pill:\($0.url)") != nil }
                .filter { $0.kind == .pullRequest && $0.state == .open && ($0.mine || $0.reviewRequested || $0.reviewedByMe) }
        }
        func wrong() -> [GitHubItem] {
            model.prInbox.values.joined().joined().filter { ui.anchorFrame("pill:\($0.url)") != nil }.filter { item in
                let seal = ui.anchorFrame("seal:\(item.url)"), pill = ui.anchorFrame("pill:\(item.url)")
                guard sealed().contains(item) else { return seal != nil }
                return seal.map { !(pill?.insetBy(dx: -0.5, dy: -0.5).contains($0) ?? false) } ?? true
            }
        }
        await check("every open PR row's pill starts with its review's seal, inside its 176 pt column; a reply's has none",
                    !sealed().isEmpty && wrong().isEmpty, "sealed \(sealed().map(\.number)), wrong \(wrong().map(\.number))")
    }

    /// A stack folds to its base's row (T-961): a click on "+5 stacked" opens it in place, cut at the group's fifth row
    /// (T-767), Show 4 More shows the rest; a click again folds it; → and ← do the same on the selected base.
    private static func stackPastFive(_ model: AppModel, _ ui: Driver) async {
        model.search = ""
        model.expandedCards = []
        model.openStacks = []
        await ui.until(3) { ui.anchorFrame("stack-toggle:80") != nil }
        let drawn = { (numbers: [Int]) in numbers.filter { ui.anchorFrame("pr:\($0)") != nil } }
        let stack = Array(80...85)
        await check("at rest the stack is its base's row, with its toggle", drawn(stack) == [80] && ui.anchorFrame("stack-toggle:80") != nil,
                    "\(drawn(stack))")
        await ui.click(await ui.steadyAnchor("stack-toggle:80"))
        await ui.until(2) { ui.anchorFrame("pr:83") != nil }
        let yours = model.drawnRows(model.prStacks(.fix)).map(\.number)
        await check("a click on it opens it in place; Fix draws its first five rows, the stack cut after #83",
                    model.openStacks.count == 1 && drawn(yours).count == PRCards.shown && drawn(stack) == [80, 81, 82, 83], "\(drawn(yours)) of \(yours)")
        await check("Review draws five rows at most", drawn(model.drawnRows(model.prStacks(.review)).map(\.number)).count <= PRCards.shown)
        let rail = { ui.anchorFrame("stack-rail:80") }
        await check("the cut stack's rail runs on to the bottom of its last row shown", {
            guard let rail = rail(), let last = ui.anchorFrame("pr:83") else { return false }
            // Window coordinates: the bottom edge is minY.
            return abs(rail.minY - last.minY) < 1
        }(), "rail \(String(describing: rail())), #83 \(String(describing: ui.anchorFrame("pr:83")))")
        await ui.click(await ui.steadyAnchor("show-more:fix"))
        await ui.until(2) { ui.anchorFrame("pr:85") != nil }
        await check("Show N More shows the rest of the stack and the rows after it", drawn(yours).count == yours.count,
                    "\(drawn(yours)) of \(yours)")
        await check("the whole stack's rail ends at its last tile's middle", {
            guard let rail = rail(), let last = ui.anchorFrame("pr:85") else { return false }
            return abs(rail.minY - last.midY) < 1
        }(), "rail \(String(describing: rail())), #85 \(String(describing: ui.anchorFrame("pr:85")))")
        await ui.click(await ui.steadyAnchor("show-more:fix"))
        await ui.until(2) { ui.anchorFrame("pr:84") == nil }
        await check("Show Fewer cuts it at the fifth row again", drawn(yours).count == PRCards.shown, "\(drawn(yours))")
        await ui.click(await ui.steadyAnchor("stack-toggle:80"))
        await ui.until(2) { ui.anchorFrame("pr:81") == nil }
        await check("a click again folds it to its base's row, its rail gone", model.openStacks.isEmpty && drawn(stack) == [80] && rail() == nil,
                    "\(drawn(stack))")
        // The keys: → on the selected base opens it, ← from a PR in it folds it and selects the base.
        await ui.click(await ui.steadyAnchor("pr:80"))
        let base = ModalRoute.github("https://github.com/acme/image-sync/pull/80").selectionKey
        await check("a click selects the base", model.selectedItem == base, model.selectedItem ?? "none")
        await ui.key(.right)
        await ui.until(2) { ui.anchorFrame("pr:81") != nil }
        await check("→ opens its stack", !model.openStacks.isEmpty && drawn(stack).starts(with: [80, 81]), "\(drawn(stack))")
        await ui.key(.down)
        await ui.key(.left)
        await ui.until(2) { ui.anchorFrame("pr:81") == nil }
        await check("← from #81 folds it, the base selected", model.openStacks.isEmpty && model.selectedItem == base, model.selectedItem ?? "none")
        model.openStacks = []
    }

    /// The inbox's foot line (T-961): no To do line nor filter on the card; what waits on others folds into the line, Show
    /// and Hide, as drafts do.
    private static func waitingFoldLine(_ model: AppModel, _ ui: Driver) async {
        model.search = ""
        model.prFilter = .active
        await ui.until(3) { ui.anchorFrame("fold:waiting") != nil }
        let waiting = (model.prInbox[.waiting] ?? []).joined().map(\.url)
        let drawn = { waiting.filter { ui.anchorFrame("pill:\($0)") != nil } }
        await check("Active folds Waiting on others into the card's foot line", !waiting.isEmpty && ui.anchorFrame("group:waiting") == nil && drawn().isEmpty,
                    "\(waiting.count) waiting, \(drawn().count) drawn")
        await ui.click(await ui.steadyAnchor("fold:waiting"))
        await ui.until(2) { ui.anchorFrame("group:waiting") != nil }
        let above = { () -> Bool in
            guard let group = ui.anchorFrame("group:waiting"), let line = ui.anchorFrame("fold:waiting") else { return false }
            return group.minY > line.maxY
        }
        await check("Show shows them as a group above the line, which says Hide", model.prFilter == .all && !drawn().isEmpty && above(),
                    "\(model.prFilter), \(drawn().count) drawn")
        await ui.click(await ui.steadyAnchor("fold:waiting"))
        await ui.until(2) { ui.anchorFrame("group:waiting") == nil }
        await check("Hide folds them back into the line", model.prFilter == .active && drawn().isEmpty)
        // T-1039: a dismissed PR folds into a line of its own, apart from what waits on others.
        guard let review = model.reviewRequests.first(where: model.waitsForReview) else {
            fail("a review waits in the seed")
            return
        }
        model.dismissReview(review.url)
        await ui.until(3) { ui.anchorFrame("fold:dismissed") != nil }
        await check("a dismissed review folds into its own line, not into Waiting on others", ui.anchorFrame("pill:\(review.url)") == nil
                    && ui.anchorFrame("group:dismissed") == nil && !(model.prInbox[.waiting] ?? []).joined().contains { $0.url == review.url })
        await ui.click(await ui.steadyAnchor("fold:dismissed"))
        await ui.until(2) { ui.anchorFrame("group:dismissed") != nil }
        await check("its Show shows it as Dismissed above the line", ui.anchorFrame("pill:\(review.url)") != nil
                    && (ui.anchorFrame("group:dismissed")?.minY ?? 0) > (ui.anchorFrame("fold:dismissed")?.maxY ?? .infinity))
        await ui.click(await ui.steadyAnchor("fold:dismissed"))
        await ui.until(2) { ui.anchorFrame("group:dismissed") == nil }
        await check("Hide folds it back", ui.anchorFrame("pill:\(review.url)") == nil)
        model.bringBackReview(review.url)
    }

    /// Under 900 pt a PR row's date and task key end its byline, left of its pill (T-961); wider, the date has its column.
    private static func narrowRows(_ model: AppModel, _ ui: Driver) async {
        model.search = ""
        let frame = ui.window.frame
        // A row the card draws: a folded stack's PRs aren't.
        let drawnRows = [RowCard.review, .fix, .merge].flatMap { model.drawnRows(model.prStacks($0)) }
        let row = drawnRows.first { !model.tasks(linking: $0.url).isEmpty } ?? drawnRows.first
        guard let row else { return fail("a PR row") }
        let key = ModalRoute.github(row.url).selectionKey
        model.scrollTarget = key
        let placed = { () -> (date: NSRect, pill: NSRect)? in
            guard let date = ui.anchorFrame("date:\(key)"), let pill = ui.anchorFrame("pill:\(row.url)") else { return nil }
            return (date, pill)
        }
        ui.window.setContentSize(NSSize(width: 756, height: frame.height))
        await ui.until(2) { model.narrowWindow }
        await ui.until(2) { placed().map { $0.date.maxX < $0.pill.minX } == true }
        await check("at 756 pt a PR row's date ends its byline, left of its pill", placed().map { $0.date.maxX < $0.pill.minX } == true,
                    "\(String(describing: placed()))")
        ui.window.setFrame(frame, display: true)
        await ui.settle(0.3)
        let ran = await ui.atLeast(width: Metric.narrowWindow + Space.section) {
            model.scrollTarget = key
            await ui.until(2) { placed().map { $0.date.minX > $0.pill.maxX } == true }
            await check("wider than 900 pt its date is in its column, right of its pill", placed().map { $0.date.minX > $0.pill.maxX } == true,
                        "\(String(describing: placed()))")
        }
        if !ran { fail("a screen wider than 900 pt", "\(Int(ui.window.screen?.visibleFrame.width ?? 0)) pt") }
    }

    /// Show N More: the arrows reach every row it shows, Return opens one past the fifth; a filter that shows every row
    /// never lets the arrows select one the card doesn't draw.
    private static func keysPastFive(_ model: AppModel, _ ui: Driver) async {
        let made = (1...7).compactMap { model.addFile(title: "Page note \($0)") }
        await ui.settle(0.5)
        let rows = model.listedFiles.map { ModalRoute.file($0.id).selectionKey }
        guard made.count == 7, rows.count == 7 else { return fail("seven files to walk", "\(rows.count)") }
        await ui.click(ui.anchor("show-more:files"))
        await check("Show 2 More shows every file", model.expandedCards.contains(.files) && ui.anchorFrame("item:\(rows[6])") != nil)
        await ui.click(ui.anchor("item:\(rows[0])"))
        await check("a click selects the first file", model.selectedItem == rows[0], model.selectedItem ?? "none")
        for _ in 0..<6 { await ui.key(.down) }
        await check("↓ walks past the fifth row once Show More shows them", model.selectedItem == rows[6], model.selectedItem ?? "none")
        await ui.key(.return)
        await ui.until(2) { model.modal != nil }
        await check("Return opens the seventh", model.modal?.selectionKey == rows[6], "\(String(describing: model.modal))")
        model.closeModal()
        await ui.until(2) { ui.window.attachedSheet == nil }
        await ui.settle(0.4)

        // Show Fewer, then Pinned Only: a filter shows every pinned row, and the arrows walk only those.
        await ui.click(await ui.steadyAnchor("show-more:files"))
        await check("Show Fewer folds the card back to five", !model.expandedCards.contains(.files))
        for file in made { model.setPinned(.file(file.id), true) }
        model.pinnedOnly = true
        // Pinning rewrites each note and the vault reads its time back from disk: the rows hold their order once every one is read.
        func listed() -> [String] { model.listedFiles.map { ModalRoute.file($0.id).selectionKey } }
        func readBack() -> Bool {
            made.allSatisfy { item in
                guard let file = model.file(item.id), file.pinned, let path = file.path,
                      let disk = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date else { return false }
                return abs(file.modified.timeIntervalSince(disk)) < 0.001
            }
        }
        await ui.until(5) { readBack() }
        await ui.settle(0.3)
        let pinned = listed()
        guard readBack(), pinned.count == made.count else { return fail("the pinned notes are read back from disk", "\(pinned)") }
        await ui.click(await ui.steadyAnchor("item:\(pinned[0])"))
        await check("with Pinned Only, a click selects the first pinned file", model.selectedItem == pinned.first, model.selectedItem ?? "none")
        var unshown: [String] = []
        var walk: [String] = []
        for _ in 0..<6 {
            await ui.key(.down)
            walk.append(String((model.selectedItem ?? "none").suffix(10)))
            if let key = model.selectedItem, await ui.found({ ui.anchorFrame("item:\(key)") }) == nil { unshown.append(key) }
        }
        await check("with Pinned Only, the card shows every pinned file and ↓ selects only rows it shows",
              unshown.isEmpty && model.selectedItem == pinned.last,
              "not shown: \(unshown), at \(model.selectedItem ?? "none"), \(model.listedFiles.count) listed of \(pinned.count) pinned, \(model.files.filter(\.pinned).count) pinned now, walk \(walk), pinned \(pinned.map { String($0.suffix(10)) }), listed now \(listed().map { String($0.suffix(10)) })")
    }

    /// Show N More past twenty rows (T-527): the card stops at twenty and scrolls inside, the card beside it keeps its own height (T-958);
    /// ↓ brings a row past the twentieth into view; a search with more matches scrolls too; Show Fewer folds it where it was.
    private static func capsAtTwenty(_ model: AppModel, _ ui: Driver) async {
        let made = (1...24).compactMap { model.addFile(title: "Long list \($0)") }
        await ui.settle(0.5)
        let rows = model.listedFiles.map { ModalRoute.file($0.id).selectionKey }
        guard made.count == 24, rows.count > PRCards.scrollsPast else { return fail("more than twenty files", "\(rows.count)") }
        let tall = CGFloat(PRCards.scrollsPast) * Metric.itemRow
        // The card's title line, twenty rows, Show Fewer and the foot's inset.
        let most = Metric.boxRow + Space.xs + tall + Metric.boxRow + Space.sm
        await ui.click(await ui.steadyAnchor("show-more:files"))
        await check("Show More past twenty rows scrolls them inside the card, twenty rows tall",
                    model.expandedCards.contains(.files) && abs((ui.anchorFrame("card-scroll:files")?.height ?? 0) - tall) < 1
                    && (ui.anchorFrame("card:files")?.height ?? .infinity) <= most + 1,
                    "scroll \(String(describing: ui.anchorFrame("card-scroll:files"))), card \(String(describing: ui.anchorFrame("card:files")))")
        await check("the card beside it takes its own height: no taller than its title, rows and foot, top-aligned (T-958)", {
            guard let files = ui.anchorFrame("card:files"), let artifacts = ui.anchorFrame("card:artifacts") else { return false }
            // Its foot line too, with archived ones (T-1040): its hairline, a box row and its insets.
            let foot = model.artifactLists.away.isEmpty ? 0 : 1 + Metric.boxRow + 2 * Space.xs
            let content = Metric.boxRow + Space.xs + CGFloat(min(model.listedArtifacts.count, PRCards.scrollsPast)) * Metric.itemRow + Metric.boxRow + Space.sm + foot
            let beside = abs(files.minX - artifacts.minX) > 1
            return artifacts.height <= content + 1 && (!beside || (artifacts.height < files.height - 1 && abs(files.maxY - artifacts.maxY) < 1))
        }(), "files \(String(describing: ui.anchorFrame("card:files"))), artifacts \(String(describing: ui.anchorFrame("card:artifacts")))")

        await ui.click(await ui.steadyAnchor("item:\(rows[0])"))
        for _ in 1..<rows.count { await ui.key(.down) }
        func shown(_ key: String) -> CGFloat { UITest.anchors["item:\(key)", default: []].compactMap(\.view).last { $0.window != nil }?.visibleRect.height ?? 0 }
        await check("↓ past the twentieth row scrolls the card to it", model.selectedItem == rows.last && shown(rows.last!) >= Metric.itemRow - 1,
                    "at \(model.selectedItem ?? "none"), \(shown(rows.last!)) pt of it shown")

        guard let fewer = await ui.steadyAnchor("show-more:files") else { return fail("Show Fewer under the rows") }
        let top = ui.anchorFrame("card:files")?.maxY ?? 0
        let page = UITest.anchors["card:files", default: []].compactMap(\.view).last { $0.window != nil }?.enclosingScrollView
        func scrolled() -> String { page.map { "offset \($0.contentView.bounds.minY) of \(($0.documentView?.frame.height ?? 0) - $0.contentView.bounds.height)" } ?? "no page" }
        let before = scrolled()
        let offset = page?.contentView.bounds.minY ?? 0
        // What the page lacks of its end: a card under this one (Artifacts, stacked, with its foot) leaves some.
        let short = page.map { ($0.documentView?.frame.height ?? 0) - $0.contentView.bounds.height - offset } ?? 0
        let button = ui.anchorFrame("show-more:files")
        await ui.click(fewer)
        // Files is the page's last section (T-873): at the page's end the page keeps its end, Show More under the pointer,
        // moved by what the page lacked of its end.
        func atEnd() -> Bool { (page?.contentView.bounds.minY ?? 0) < offset - 1 }
        await check("Show Fewer folds the long card back to five, its top where it was, or at the page's end Show More where Show Fewer was",
                    !model.expandedCards.contains(.files) && ui.anchorFrame("card-scroll:files") == nil
                    && (atEnd() ? abs((ui.anchorFrame("show-more:files")?.midY ?? 0) - (button?.midY ?? .infinity) - short) < 1
                              : abs((ui.anchorFrame("card:files")?.maxY ?? 0) - top) < 1),
                    "top \(top), now \(String(describing: ui.anchorFrame("card:files"))), button \(String(describing: button)) now \(String(describing: ui.anchorFrame("show-more:files"))); page before \(before), after \(scrolled()), \(short) short of its end")

        model.search = "Long list"
        await ui.settle(0.4)
        await check("a search with more than twenty matches scrolls them inside the card",
                    abs((ui.anchorFrame("card-scroll:files")?.height ?? 0) - tall) < 1)
        model.search = ""
    }

    /// A row clicked in the modal selects there: the page's selection is still the one thing selected once it closes.
    private static func modalSelection(_ model: AppModel, _ ui: Driver) async {
        guard let pr = model.reviewRequests.first ?? model.ownPullRequests.first, let file = model.addFile(title: "Linked note"),
              let task = model.addTask(status: .todo, title: "Has a note") else { return fail("a PR, a file and a task") }
        model.link(.file(file.id), to: task.id)
        await endUndoGroup(model)
        await ui.settle(0.4)
        let prKey = ModalRoute.github(pr.url).selectionKey
        let fileKey = ModalRoute.file(file.id).selectionKey
        await ui.click(ui.anchor("pr:\(pr.number)"))
        await check("a click selects the PR", model.selectedItem == prKey, model.selectedItem ?? "none")
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.6)
        // A background run's sheet takes no click on a row: the click's own path stands in.
        if ui.canClickTables {
            await ui.click(await ui.steadyAnchor("row:\(fileKey)"), inSheet: true)
        } else {
            model.select(fileKey, in: nil, inModal: true)
        }
        await check("a click on a link's row in the modal selects it there", model.modalSelection == fileKey, model.modalSelection ?? "none")
        await check("and leaves the page's selection as it was", model.selectedItem == prKey, model.selectedItem ?? "none")
        await ui.click(ui.anchor("modal-close"), inSheet: true)
        await ui.until(2) { ui.window.attachedSheet == nil }
        await check("closed, one thing is selected on the page, and the menus act on it: the PR",
              model.selectedItem == prKey && model.modalSelection == nil && model.menuRoute == .github(pr.url),
              "\(model.selectedItem ?? "none"), modal's \(model.modalSelection ?? "none")")
    }

    /// New File… and Import Artifact… are sheets: they work with Files folded, and over a task go back to it.
    private static func fileSheets(_ model: AppModel, _ ui: Driver) async {
        model.folded.insert(.files)
        await ui.settle(0.4)
        // File › New File… (⌃⌘N): the menu's action.
        model.beginNewFile()
        await ui.until(2) { ui.sheetIsTyping }
        await check("New File… with Files folded opens its sheet, the keyboard in its title", model.modal == .newFile && ui.sheetIsTyping,
              ui.sheetResponder)
        await typeInSheet(ui, "Sheet note")
        await ui.click(await ui.steadyAnchor("new-file-create"), inSheet: true)
        // Looked up again at each try: under load the note comes after the click.
        func note() -> FileItem? { model.files.first { $0.title == "Sheet note" } }
        await check("Create writes the note and opens it in its editor; Files unfolds with its row selected",
              note() != nil && model.modal == note().map { .file($0.id) } && model.editingFile == note()?.id && !model.folded.contains(.files)
              && model.selectedItem == note().map { ModalRoute.file($0.id).selectionKey }, "\(String(describing: model.modal)) \(model.selectedItem ?? "none")")
        model.editingFile = nil
        model.closeModal()
        await ui.until(2) { ui.window.attachedSheet == nil }

        // Import Artifact… with Files folded: a sheet; the artifact imported is selected on the page.
        model.folded.insert(.files)
        await ui.settle(0.4)
        model.beginImport()
        await ui.until(2) { ui.sheetIsTyping }
        await check("Import Artifact… with Files folded opens its sheet with the keyboard", model.modal == .importArtifact && ui.sheetIsTyping,
              ui.sheetResponder)
        let link = "https://claude.ai/artifact/0f0f0f0f-aaaa-4bbb-8ccc-0123456789ab"
        let fields = textFields(ui.window.attachedSheet?.contentView)
        let titleField = fields.first { ($0.placeholderString ?? $0.placeholderAttributedString?.string) == "HQ Notification Center" } ?? fields.last
        for (field, text) in [(fields.first { $0 !== titleField }, link), (titleField, "Imported page")] {
            guard let field else { continue }
            ui.window.attachedSheet?.makeFirstResponder(field)
            (ui.window.attachedSheet?.firstResponder as? NSTextView)?.selectAll(nil)
            await typeInSheet(ui, text)
        }
        await ui.click(await ui.steadyAnchor("import-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        let key = URL(string: link).map { ModalRoute.artifact($0).selectionKey }
        await check("Import adds it, the sheet goes and its row is selected in Files and Artifacts",
              model.artifacts.contains { $0.title == "Imported page" } && model.modal == nil && model.selectedItem == key
              && model.selectedSection == .files && !model.folded.contains(.files),
              "\(model.selectedItem ?? "none"), modal \(String(describing: model.modal)), fields \(fields.map { "\($0.placeholderString ?? "-")=\($0.stringValue)" })")

        // Over a task's window: Cancel (Escape) goes back to it.
        guard let task = require("a task under the sheet", model.addTask(status: .todo, title: "Under the sheet")) else { return }
        await endUndoGroup(model)
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.5)
        model.beginNewFile()
        await ui.until(2) { model.modal == .newFile && ui.sheetIsTyping }
        await sheetKey(ui, "\u{1b}", code: 53)
        await check("Escape in New File… over a task goes back to the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
        // New Task…'s title is an AppKit field (T-772): Escape in it goes back too.
        model.beginTask(.todo)
        await ui.until(2) { model.modal == .newTask(.todo) && ui.sheetIsTyping }
        await sheetKey(ui, "\u{1b}", code: 53)
        await check("Escape in New Task… over a task goes back to the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
        // Its title takes the keyboard as the sheet shows, unless a click put it in another field first (T-772).
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let other = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 40))
        window.contentView?.addSubview(other)
        window.makeFirstResponder(other)
        window.contentView?.addSubview(FirstField(frame: NSRect(x: 0, y: 60, width: 300, height: 24)))
        await ui.settle(0.2)
        let late = FirstField(frame: NSRect(x: 0, y: 90, width: 300, height: 24))
        let empty = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        empty.isReleasedWhenClosed = false
        empty.contentView?.addSubview(late)
        await ui.settle(0.2)
        await check("New Task…'s title takes the keyboard as it shows, never from a field typed in first", window.firstResponder === other
                    && (empty.firstResponder as? NSText)?.delegate as? FirstField === late,
                    "\(String(describing: window.firstResponder)) \(String(describing: empty.firstResponder))")
    }

    private static func textFields(_ view: NSView?) -> [NSTextField] {
        guard let view else { return [] }
        return ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(textFields)
    }

    /// A card dropped while the search filters the grid lands right before the card it was dropped before.
    private static func filteredGridDrag(_ model: AppModel, _ ui: Driver) async {
        guard let collection = ui.find(SessionGrid.CardCollection.self),
              let coordinator = collection.delegate as? SessionGrid.Coordinator else { return fail("the session grid") }
        // Two top-level cards say main; the first card doesn't.
        model.search = "main"
        await ui.until(2) { coordinator.ids == model.shownRoots.map(\.id) }
        let shown = model.shownRoots.map(\.id)
        let all = model.gridRoots.map(\.id)
        guard shown.count >= 2, let first = all.firstIndex(of: shown[0]), first > 0, let moving = shown.last else {
            return fail("a search that hides a card before the first one it shows", "\(shown.count) of \(all.count)")
        }
        let info = FakeDrag(session: moving, source: collection, at: cardEdge(0, after: false, collection, coordinator))
        _ = validate(coordinator, collection, info, item: 0, operation: .before)
        await endUndoGroup(model)
        _ = coordinator.collectionView(collection, acceptDrop: info, indexPath: IndexPath(item: 0, section: 0), dropOperation: .on)
        await endUndoGroup(model)
        coordinator.dragEnded()
        await ui.settle(0.4)
        var expected = all.filter { $0 != moving }
        expected.insert(moving, at: expected.firstIndex(of: shown[0]) ?? 0)
        await check("a card dropped on a filtered grid lands right before the card it was dropped before",
              model.gridRoots.map(\.id) == expected, "\(model.gridRoots.map { $0.id.suffix(2) }) for \(expected.map { $0.suffix(2) })")
        await check("and the grid shows the model's order", coordinator.ids == model.shownRoots.map(\.id))
    }

    /// The cards hold still under a drag: a session that ends mid-drag leaves once it's over, and a drop goes where AppKit
    /// said; an index past the cards puts the card last.
    private static func gridHoldsUnderDrag(_ model: AppModel, _ ui: Driver) async {
        guard let collection = ui.find(SessionGrid.CardCollection.self), let coordinator = collection.delegate as? SessionGrid.Coordinator,
              let task = model.addTask(status: .todo, title: "Drop me on a card") else { return fail("the grid and a task") }
        await endUndoGroup(model)
        await ui.settle(0.4)
        let before = coordinator.ids
        guard before.count >= 3 else { return fail("three cards") }
        let target = before[1], leaving = before[0]
        let drag = FakeDrag(tasks: [task.id], source: nil)
        _ = validate(coordinator, collection, drag, item: 1, operation: .before)
        model.sessions.removeAll { $0.id == leaving }
        await ui.settle(0.4)
        await check("the cards hold still while a drag is over the grid", coordinator.ids == before, "\(coordinator.ids.count) of \(before.count)")
        _ = coordinator.collectionView(collection, acceptDrop: drag, indexPath: IndexPath(item: 1, section: 0), dropOperation: .on)
        await endUndoGroup(model)
        await check("a task dropped on a card links the session it was over, not its new neighbour", model.task(task.id)?.sessions == [target],
              "\(model.task(task.id)?.sessions ?? [])")
        coordinator.dragEnded()
        await ui.until(2) { coordinator.ids == model.shownRoots.map(\.id) }
        await check("the drag over, the card whose session ended leaves", coordinator.ids == model.shownRoots.map(\.id) && !coordinator.ids.contains(leaving))

        // Let go past the last card, whatever index AppKit gives: the card goes last, nothing traps.
        let moving = coordinator.ids[0]
        let info = FakeDrag(session: moving, source: collection, at: cardEdge(coordinator.ids.count - 1, after: true, collection, coordinator))
        _ = validate(coordinator, collection, info, item: 0, operation: .before)
        _ = coordinator.collectionView(collection, acceptDrop: info, indexPath: IndexPath(item: coordinator.ids.count + 3, section: 0), dropOperation: .on)
        await endUndoGroup(model)
        coordinator.dragEnded()
        await ui.settle(0.4)
        await check("a card let go past the last one goes last", model.gridRoots.last?.id == moving && coordinator.ids.last == moving)
    }

    /// A PR's page in the modal stays when a poll no longer brings its item (a read notification's thread, a merge from HQ).
    private static func prPageStays(_ model: AppModel, _ ui: Driver) async {
        guard let pr = model.ownPullRequests.first ?? model.reviewRequests.first else { return fail("a PR") }
        model.open(.github(pr.url))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.6)
        let gone = Snapshot.goneShown
        await check("the PR's page shows with its actions", ui.anchor("reload") != nil)
        model.github?.items.removeAll { $0.url == pr.url }
        await ui.settle(0.6)
        await check("a poll that drops it leaves its page, never This Item Is Gone",
              Snapshot.goneShown == gone && ui.anchor("reload") != nil && model.modal == .github(pr.url), "gone \(Snapshot.goneShown - gone)")
        await check("and the next poll asks GitHub for what the modal shows", model.modalGitHubURLs == [pr.url])
    }

    /// A section's header pins under the toolbar while its section scrolls, over its cards, and its controls take clicks
    /// there (T-542): Sessions over its grid, Tasks over its outline, both AppKit.
    private static func pinnedHeaders(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let scroll = outline.enclosingScrollView, let document = scroll.documentView,
              let grid = ui.find(SessionGrid.GridView.self) else { return fail("the page scrolls") }
        let under = ui.window.contentLayoutRect.maxY
        // Its top `by` points above the page's visible top.
        func scrollPast(_ view: NSView, by: CGFloat) async {
            let frame = view.convert(view.bounds, to: document)
            let top = document.isFlipped ? frame.minY : document.frame.height - frame.maxY
            scroll.contentView.scroll(to: NSPoint(x: 0, y: top - scroll.contentView.contentInsets.top + by))
            scroll.reflectScrolledClipView(scroll.contentView)
            await ui.settle(0.4)
        }
        func pinned(_ name: String) -> NSRect? {
            ui.anchorFrame(name).flatMap { $0.maxY <= under + 1 && $0.minY >= under - Metric.sectionBar - 2 ? $0 : nil }
        }
        await scrollPast(grid, by: Metric.card)
        await check("Sessions' header pins over its grid", pinned("roles-button").flatMap { ui.hitView(NSPoint(x: $0.midX, y: $0.midY)) }
            .map { view in !sequence(first: view, next: \.superview).contains { $0 is SessionGrid.GridView } } ?? false,
            "\(String(describing: ui.anchorFrame("roles-button"))) under \(under)")
        // T-644: pinned, the header slims; on the page it's full size again.
        await check("a pinned header's controls are slimmer", abs((ui.anchorFrame("roles-button")?.height ?? 0) - Metric.pinnedControl) < 0.5,
                    "\(String(describing: ui.anchorFrame("roles-button")))")
        await scrollPast(grid, by: -Metric.skyHeight)
        await check("back on the page, its controls are full size", abs((ui.anchorFrame("roles-button")?.height ?? 0) - Metric.headerControl) < 0.5,
                    "\(String(describing: ui.anchorFrame("roles-button")))")
        if let lead = model.gridRoots.first(where: { !model.team(of: $0.id).isEmpty })?.id {
            model.openTeam = lead
            await ui.settle(0.3)
            await scrollPast(grid, by: grid.bounds.height + Metric.skyHeight / 2)
            await check("an open team folds once Pull Requests' header pins, never over it", model.openTeam == nil)
        } else {
            fail("a seed team to open")
        }
        await scrollPast(outline, by: outline.bounds.height / 3)
        let backlog = model.showBacklog
        await check("Tasks' header pins over its outline", pinned("toggle:backlog") != nil, "\(String(describing: ui.anchorFrame("toggle:backlog"))) under \(under)")
        await ui.click(pinned("toggle:backlog").map { NSPoint(x: $0.midX, y: $0.midY) })
        await check("its toggle takes a click there", model.showBacklog != backlog)
        model.showBacklog = backlog
    }

    /// Escape in a form over a modal goes back to what's under it; in the center's reminder editor it ends the edit.
    private static func escapeInForms(_ model: AppModel, _ ui: Driver) async {
        guard let task = require("a task to remind", model.addTask(status: .todo, title: "Remind me of this")) else { return }
        await endUndoGroup(model)
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.5)
        model.beginReminder(about: .task(task.id))
        await ui.until(2) { model.modal == .newReminder && ui.sheetIsTyping }
        await sheetKey(ui, "\u{1b}", code: 53)
        await check("Escape in Remind Me… over a task goes back to the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
    }

    /// ⇧⌘B in a task's window moves the selected subtask to the backlog, as B and ⌘⌫ act on it, not the window's task.
    private static func subtaskToBacklog(_ model: AppModel, _ ui: Driver) async {
        guard let parent = model.addTask(status: .todo, title: "Window's task"), let sub = model.addSubtask(to: parent.id, title: "Its subtask") else {
            return fail("a task with a subtask")
        }
        await endUndoGroup(model)
        model.open(.task(parent.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.8)
        guard let sheet = ui.window.attachedSheet, let scoped = OutlineCoordinator.scoped(parent.id) else { return fail("the task's window and its outline") }
        scoped.select(sub.id)
        await ui.settle(0.3)
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: sheet.windowNumber, context: nil, characters: "B", charactersIgnoringModifiers: "b",
                                           isARepeat: false, keyCode: 11) else { return }
        // As AppKit sends a key equivalent: the window's views first, then the menu bar.
        if !sheet.performKeyEquivalent(with: event) { _ = NSApp.mainMenu?.performKeyEquivalent(with: event) }
        await endUndoGroup(model)
        await ui.settle(0.4)
        await check("⇧⌘B on a selected subtask in its task's window moves the subtask to the backlog, not the window's task",
              model.task(sub.id)?.status == .backlog && model.task(parent.id)?.status == .todo && model.modal == .task(parent.id),
              "subtask \(String(describing: model.task(sub.id)?.status)), task \(String(describing: model.task(parent.id)?.status))")
        model.closeModal()
        await ui.until(2) { ui.window.attachedSheet == nil }
    }

    /// Settings › Appearance reaches the page's sky at once: where it shows, its strength, the day's mood (T-642, T-790).
    static func look(_ model: AppModel, _ ui: Driver) async {
        let look = Look.shared
        let (sky, strength) = (look.sky, look.skyStrength)
        defer { look.sky = sky; look.skyStrength = strength }
        func shown() -> [SkyLayerView.Sky?] { ui.findAll(SkyLayerView.self).map(\.shown) }
        func says() -> String { shown().map { $0.map { "\($0.part) \($0.mood) \($0.strength)" } ?? "nothing" }.joined(separator: ", ") }
        await check("the page shows the sky at its top and foot", shown().count == 2 && shown().allSatisfy { $0?.mood == model.skyMood }, says())
        look.skyStrength = 2
        await check("a stronger sky redraws the page's sky", shown().count == 2 && shown().allSatisfy { $0?.strength == 2 }, says())
        look.sky = .top
        await check("Top shows the sky at the top only", shown().count == 1 && shown().first??.part == .top, says())
        look.sky = .none
        await check("None shows no sky", shown().isEmpty, says())

        /// One pixel of the window as the window server draws it, at a point from its top left.
        func pixel(_ image: CGImage, x: CGFloat, y: CGFloat) -> [Int] {
            let scale = CGFloat(image.width) / ui.window.frame.width
            guard let crop = image.cropping(to: CGRect(x: Int(x * scale), y: Int(y * scale), width: 1, height: 1)),
                  let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
            return (0..<3).map { Int(data[$0]) }
        }

        // At rest the toolbar draws nothing of its own: just above and below its foot, the same sky (T-800).
        look.sky = .topAndBottom
        await Driver.holdStill(0.5, drawn: true)
        let foot = ui.window.frame.height - ui.window.contentLayoutRect.maxY
        let footName = "at rest the toolbar's foot shows no edge over the sky"
        let image = Snapshot.screenHidden ? nil : await Snapshot.grab(ui.window)
        if UITest.skipHidden(footName) {
            // Nothing to judge.
        } else if let image {
            let above = pixel(image, x: 4, y: foot - 4), below = pixel(image, x: 4, y: foot + 4)
            await check(footName, above.count == 3 && below.count == 3 && zip(above, below).allSatisfy { abs($0 - $1) <= 4 }, "above \(above), below \(below)")
        } else {
            fail("the window captures for the toolbar's foot", "no capture: \(Snapshot.whyNoCapture(ui.window))")
        }

        // AppKit cards (the task list's) follow the switches without a reload.
        let (frosted, lit) = (look.frosted, look.litCards)
        defer { look.frosted = frosted; look.litCards = lit }
        look.frosted = true
        let cardsView = CardsView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        ui.window.contentView?.addSubview(cardsView, positioned: .below, relativeTo: nil)
        defer { cardsView.removeFromSuperview() }
        cardsView.show([CardShape(rect: CGRect(x: 20, y: 20, width: 300, height: 80), radius: Radius.card)])
        func cards() -> [(alpha: CGFloat, rim: Bool)] { cardsView.raised }
        func tells() -> String { cards().map { "\(String(format: "%.2f", $0.alpha))\($0.rim ? " rim" : "")" }.joined(separator: ", ") }
        await check("AppKit cards are frosted and lit", !cards().isEmpty && cards().allSatisfy { $0.alpha < 1 && $0.rim }, tells())
        look.frosted = false
        look.litCards = false
        await check("switched off, they are solid and unlit at once", !cards().isEmpty && cards().allSatisfy { $0.alpha == 1 && !$0.rim }, tells())
        cardsView.show([CardShape(rect: CGRect(x: 20, y: 20, width: 300, height: 40), radius: Radius.card, kind: .flat),
                        CardShape(rect: CGRect(x: 20, y: 80, width: 300, height: 40), radius: Radius.card, dimmed: true)])
        await check("a done card and a faded one show the page through them, never the sky (T-1085)",
                    cardsView.shapes.count == 2 && cardsView.seeThrough.isEmpty, cardsView.seeThrough.joined(separator: ", "))
        await cardNamesWhole(model, ui)
    }

    /// On a half-laptop window, at 100% and the user's 115%, every card's name up to 200 pt shows whole beside its state
    /// capsule, whose time goes first (T-964).
    private static func cardNamesWhole(_ model: AppModel, _ ui: Driver) async {
        let frame = ui.window.frame
        defer { ui.window.setFrame(frame, display: true); model.zoom = 1 }
        ui.window.setContentSize(NSSize(width: 756, height: 640)) // grid: ok a half-laptop window
        for zoom in [1, 1.15] as [CGFloat] {
            model.zoom = zoom
            await ui.settle(0.3)
            /// The names cut: what they need and the room their line leaves them before the capsule.
            func cut() -> [String] {
                model.shownRoots.compactMap { session in
                    guard let shown = ui.anchorFrame("card-name:\(session.id)") else { return "\(session.name): no name" }
                    let font = session.isRunning ? KitType.titleStrong.nsFont
                        : NSFont.systemFont(ofSize: KitType.titleStrong.nsFont.pointSize, weight: .medium)
                    let needs = (session.name as NSString).size(withAttributes: [.font: font]).width
                    guard needs <= 200 * zoom else { return nil } // grid: ok the longest name a 756 pt card keeps whole
                    return shown.width + 1 < needs ? "\(session.name): \(Int(shown.width)) of \(Int(needs.rounded(.up))) pt" : nil
                }
            }
            await check("at \(Int((zoom * 100).rounded()))% and 756 pt, every card's name up to 200 pt shows whole beside its capsule",
                        !model.shownRoots.isEmpty && cut().isEmpty, cut().joined(separator: ", "))
        }
    }
}
