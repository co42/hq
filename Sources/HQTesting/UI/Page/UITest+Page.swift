import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// The page's cards and grid, and the modal: keys past a card's fifth row, the modal's own selection, New File… and
/// Import Artifact… as sheets, the grid under a filtered or busy drag, a PR page a poll drops, Escape in forms over a modal,
/// ⇧⌘B on a subtask in its task's window.
extension UITest {
    /// The date column, as wide windows draw it: under 900 pt a PR's date is in its byline (T-961).
    static func wideDateColumns(_ model: AppModel, _ ui: Driver) async {
        let wide = await ui.atLeast(width: Metric.narrowWindow + Space.section) { await dateColumns(model, ui) }
        if !wide { fail("a screen wider than 900 pt", "\(Int(ui.window.screen?.visibleFrame.width ?? 0)) pt") }
    }

    /// Every form sheet grows with the zoom: its header and its buttons stay inside it, at the user's 115% and at 150% (T-446),
    /// and it stays inside a half-laptop window, its fields scrolling (T-564).
    static func sheetsFollowZoom(_ model: AppModel, _ ui: Driver) async {
        let forms: [(ModalRoute, String)] = [(.start, "start-button"), (.newTask(.todo), "new-task-add"), (.newReminder, "new-reminder-add"),
                                             (.newFile, "new-file-create"), (.importArtifact, "import-add")]
        let frame = ui.window.frame
        // A story's window open while the window narrows to a half screen: its subtasks' column narrows with it (T-779).
        model.settings.zoom = 1.15
        ui.window.setContentSize(NSSize(width: 1200, height: 640)) // grid: ok the user's half screen
        if let story = model.addTask(status: .todo, title: "A story to narrow"), model.addSubtask(to: story.id, title: "Its step, long enough to fill the column it is given") != nil {
            model.open(.task(story.id))
            await ui.settle(0.3)
            ui.window.setContentSize(NSSize(width: 756, height: 640)) // grid: ok a half-laptop window
            await ui.settle(0.3)
            var seen = ""
            await check("a story's window open as the window narrows keeps its subtasks inside it", seen) {
                guard let sheet = ui.window.attachedSheet, let content = sheet.contentView, let list = ui.find(OutlineContainer.self, in: content) else { return false }
                let column = list.convert(list.bounds, to: content)
                seen = "subtasks \(column.minX)–\(column.maxX) in a \(content.bounds.width) pt sheet, in a \(ui.window.frame.width) pt window"
                return column.minX >= -0.5 && column.maxX <= content.bounds.maxX + 0.5 && sheet.frame.width <= ui.window.frame.width + 0.5
            }
            await ui.closeModal()
            model.deleteTasks(model.taskTree.subtree(of: story.id), tell: false)
        } else {
            fail("a story with a subtask")
        }
        ui.window.setContentSize(NSSize(width: 756, height: 640)) // grid: ok a half-laptop window
        for zoom in [1.15, 1.5] as [CGFloat] {
            model.settings.zoom = zoom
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
                await ui.closeModal()
            }
        }
        ui.window.setFrame(frame, display: true)
        model.settings.zoom = 1
        await ui.settle(0.4)
    }

    /// View › Zoom In, Zoom Out and Actual Size, as choosing them does. An inactive app's menu bar keeps the state it had,
    /// so a background run takes their actions; `MenuState`, which turns them on and off, is checked at each step.
    static func chooseView(_ model: AppModel, _ title: String) {
        if NSApp.isActive, let view = NSApp.mainMenu?.items.first(where: { $0.title == "View" })?.submenu,
           let item = view.items.first(where: { $0.title == title && $0.isEnabled }) {
            return view.performActionForItem(at: view.index(of: item))
        }
        switch title {
        case "Zoom In": model.zoom(by: 1)
        case "Zoom Out": model.zoom(by: -1)
        default: model.settings.zoom = 1
        }
    }

    /// Each zoom step lays the page out at once, as a launch at that zoom does: the column, the sky over it, the problem
    /// banner, the section bar and Quick Open take the step's sizes.
    static func zoomSteps(_ model: AppModel, _ ui: Driver) async {
        model.problem = .githubSignedOut
        await ui.settle(0.4)
        func gap(_ found: CGFloat?, _ wanted: CGFloat) -> String { found.map { abs($0 - wanted) < 1 ? "" : "\($0) for \(wanted)" } ?? "none for \(wanted)" }
        /// What's off at this zoom, or nothing.
        func off() -> [String] {
            ui.window.layoutIfNeeded()
            guard let column = ui.anchorView("page-column"), let visible = column.enclosingScrollView?.contentView.bounds.width else { return ["no column"] }
            let wanted = CockpitView.column(visible)
            let sky = ui.find(SkyLayerView.self)
            let bar = ui.anchorView("section-bar").map { $0.convert($0.bounds, to: nil).height }
            let shows = model.windowSize.width >= Metric.sectionBarWindow
            var off = [
                "column " + gap(column.bounds.width, wanted.width),
                "inset " + gap(column.convert(column.bounds, to: column.enclosingScrollView?.contentView).minX, wanted.inset),
                "banner " + gap(ui.anchorView("problem-banner")?.bounds.width, wanted.width),
                "sky " + gap(sky?.bounds.height, Metric.skyHeight),
                "section bar " + (shows ? gap(bar, Metric.sectionBarItem + Metric.lineGap * 2) : bar == nil ? "" : "shown below \(Metric.sectionBarWindow)"),
                // View's Zoom In, Zoom Out and Actual Size turn on and off by it.
                "menu " + (MenuState.shared.zoom == model.settings.zoom ? "" : "at \(MenuState.shared.zoom)"),
            ]
            if let panel = AppDelegate.shared?.quickOpenPanel {
                off.append("Quick Open " + gap(panel.contentLayoutRect.width, Metric.quickOpenWidth))
            }
            return off.filter { !$0.hasSuffix(" ") }
        }
        // Scroll bars shown always, as with a mouse plugged in: the page shows none, its column keeps the whole width (T-974).
        let page = ui.anchorView("page-column")?.enclosingScrollView, style = page?.scrollerStyle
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
                        model.settings.zoom == zoom && off().isEmpty, "zoom \(model.settings.zoom): \(off().joined(separator: ", "))")
        }
        model.problem = nil
        await zoomKeepsKeyboard(model, ui)
    }

    /// A zoom makes the page's views again: the task list's and the cards' keyboard state leave with the view that had it,
    /// so the Task and Session menus never both hold the ⇧ arrows (T-1140).
    private static func zoomKeepsKeyboard(_ model: AppModel, _ ui: Driver) async {
        let moves = ["Move Up", "Move Down", "Indent", "Outdent"]
        func state() -> String {
            "Task menu \(shiftArrows("Task")), Session menu \(shiftArrows("Session", opened: true)); list \(model.outlineKeyboard), cards \(model.cardsKeyboard), first responder \(ui.responder)"
        }
        /// The arrows are on the menu of the view with the keyboard: the cards' Session menu or the list's Task menu, never both.
        func arrows(on owner: String) -> Bool {
            let session = shiftArrows("Session", opened: true), task = shiftArrows("Task")
            return owner == "Session" ? Set(session).isSuperset(of: moves) && task.isEmpty : session.isEmpty && Set(task).isSuperset(of: moves.dropLast())
        }
        guard let outline = ui.outline else { return fail("the task list") }
        ui.window.makeFirstResponder(outline)
        await ui.until { model.outlineKeyboard == .rows }
        chooseView(model, "Zoom In")
        await ui.settle(0.4)
        guard let cards = ui.find(SessionGrid.CardCollection.self) else { return fail("the session cards") }
        ui.window.makeFirstResponder(cards)
        await check("View › Zoom In while the task list has the keyboard, then the cards take it: the Session menu has the ⇧ arrows, the Task menu none",
                    arrows(on: "Session"), state())
        chooseView(model, "Actual Size")
        await ui.settle(0.4)
        guard let list = ui.outline else { return fail("the task list after a zoom") }
        ui.window.makeFirstResponder(list)
        await check("View › Actual Size while the cards have the keyboard, then the task list takes it: the Task menu has the ⇧ arrows, the Session menu none",
                    arrows(on: "Task"), state())
    }

    /// The items of the menu titled `title` on ⇧ and an arrow; `opened`, brought up to date first, as when the user opens it.
    private static func shiftArrows(_ title: String, opened: Bool = false) -> [String] {
        guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == title })?.submenu else { return [] }
        if opened {
            menu.delegate?.menuNeedsUpdate?(menu)
            menu.update()
        }
        let arrows: Set<Int> = [NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSRightArrowFunctionKey, NSLeftArrowFunctionKey]
        return menu.items.filter { $0.keyEquivalentModifierMask == .shift && $0.keyEquivalent.unicodeScalars.first.map { arrows.contains(Int($0.value)) } == true }
            .map(\.title)
    }

    /// A task's window lists every kind of link under one title, each with its kind's icon: a PR or an issue GitHub
    /// hasn't brought yet too.
    static func linkRows(_ model: AppModel, _ ui: Driver) async {
        let pr = "https://github.com/acme/registry/pull/9001", issue = SeedData.unfetchedIssue
        guard let task = model.addTask(status: .todo, title: "Every kind of link"), let file = model.addFile(title: "Linked note"),
              let artifact = model.artifacts.first?.id, model.githubItem(pr) == nil, model.githubItem(issue) == nil else {
            return fail("a task, a file, an artifact and two GitHub links HQ hasn't fetched")
        }
        let routes: [ModalRoute] = [.github(pr), .github(issue), .file(file.id), .artifact(artifact), .slack(SlackService.fixtureLink), .web(SeedData.webLink)]
        for route in routes { model.link(route, to: task.id) }
        await endUndoGroup(model)
        await ui.open(.task(task.id))
        func missing() -> [String] {
            routes.filter { route in
                guard let icon = ui.anchorFrame("kind-icon:\(route.selectionKey)"), let row = ui.anchorFrame("row:\(route.selectionKey)") else { return true }
                return icon.width < 1 || !row.insetBy(dx: -0.5, dy: -0.5).contains(icon)
            }.map(\.selectionKey)
        }
        await check("each link's row in a task's window shows its kind's icon, a PR and an issue not fetched yet too", missing().isEmpty,
                    "no icon: \(missing())")
        await check("and their group's title names every kind: Links", ui.anchorFrame("group:Links") != nil)
        await ui.closeModal()

        // One Links group in every item window (T-1150): a note's lists its tasks, Link… finds one; a web page's window its
        // chips and the same Link….
        await ui.open(.file(file.id))
        await check("a note's window has a Links group with its task and Link…",
                    ui.anchorFrame("group:Links") != nil && ui.anchorFrame("linked-task:\(task.id)") != nil && ui.anchor("link-to-task") != nil)
        await ui.click(ui.anchor("link-to-task"), inSheet: true)
        let other = model.addTask(status: .todo, title: "Link target")
        await ui.until { ui.popoverWindow("task-finder")?.firstResponder is NSTextView }
        if let other, let finder = await ui.found({ ui.popoverWindow("task-finder") }), let search = finder.firstResponder as? NSTextView {
            search.insertText(other.key, replacementRange: NSRange(location: 0, length: 0))
            await ui.settle(0.3)
            await ui.key(.return, inPopover: "task-finder")
            await check("its Link… finds a task, and Return links the note to it", model.file(file.id)?.tasks.contains(other.id) == true
                        && ui.anchorFrame("linked-task:\(other.id)") != nil)
        } else {
            fail("a note's Link… opens the task finder with the keyboard in it", "other \(String(describing: other?.key)), finder \(ui.popoverWindow("task-finder") != nil), text \(ui.popoverWindow("task-finder")?.firstResponder is NSTextView), responder \(String(describing: ui.popoverWindow("task-finder")?.firstResponder))")
        }
        await ui.closeModal()
        for route in [ModalRoute.artifact(artifact), .github(pr)] {
            await ui.open(route)
            await check("\(route.selectionKey)'s window has Link… to a task", ui.anchor("link-to-task") != nil)
            await ui.closeModal()
        }
    }

    static func dateColumns(_ model: AppModel, _ ui: Driver) async {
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
        await check("every PR row's pill keeps its column, a review someone else approved too",
                    approved.flatMap { ui.anchorFrame("pill:\($0.url)") } != nil && !widths().isEmpty
                    && Set(widths()) == [Int(Metric.rowStatus.rounded())],
                    "approved \(approved.map { "#\($0.number)" } ?? "none"), widths \(widths()), column \(Metric.rowStatus)", within: 3)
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

    /// A stack folds to its base's row: a click on the base's kind tile opens it in place, cut at the group's fifth row
    /// (T-767), Show 2 More shows the rest; a click again folds it; → and ← do the same on the selected base. Which rows a
    /// card draws is SelfTest+Page's.
    static func stackPastFive(_ model: AppModel, _ ui: Driver) async {
        model.search = ""
        model.expandedCards = []
        model.openStacks = []
        let drawn = { (numbers: [Int]) in numbers.filter { ui.anchorFrame("pr:\($0)") != nil } }
        let stack = Array(80...85)
        // The base's kind tile is its toggle: it counts the stack's other PRs and reads open once clicked.
        await ui.click(ui.anchor("stack-tile:80"))
        await check("a click on the base's kind tile opens the stack, the tile drawn open", {
            guard let tile = ui.anchorFrame("stack-tile-open:80"), let row = ui.anchorFrame("pr:80") else { return false }
            return model.openStacks.count == 1 && ui.anchorFrame("stack-tile:80") == nil
                && abs(tile.midX - (row.minX + RowLead<EmptyView, EmptyView>.tileCenter)) < 1
        }(), "open \(model.openStacks), tile \(String(describing: ui.anchorFrame("stack-tile-open:80"))), row \(String(describing: ui.anchorFrame("pr:80")))")
        let yours = model.drawnRows(model.prStacks(.fix)).map(\.number)
        let rail = { ui.anchorFrame("stack-rail:80") }
        await check("the cut stack's rail runs on to the bottom of its last row shown", {
            guard let rail = rail(), let last = ui.anchorFrame("pr:83") else { return false }
            // Window coordinates: the bottom edge is minY.
            return abs(rail.minY - last.minY) < 1
        }(), "rail \(String(describing: rail())), #83 \(String(describing: ui.anchorFrame("pr:83")))")
        await ui.click(ui.anchor("show-more:fix"))
        await check("Show N More shows the rest of the stack and the rows after it", drawn(yours).count == yours.count,
                    "\(drawn(yours)) of \(yours)")
        await check("the whole stack's rail ends short of its last tile", {
            guard let rail = rail(), let last = ui.anchorFrame("pr:85") else { return false }
            return abs(rail.minY - (last.midY + Metric.kindTile / 2 + Metric.stackRailGap)) < 1
        }(), "rail \(String(describing: rail())), #85 \(String(describing: ui.anchorFrame("pr:85")))")
        await ui.click(ui.anchor("show-more:fix"))
        await check("Show Fewer cuts it at the fifth row again", drawn(yours).count == PRCards.shown, "\(drawn(yours))")
        await ui.click(ui.anchor("stack-tile-open:80"))
        await check("a click again folds it to its base's row, its rail gone, the tile drawn folded",
                    model.openStacks.isEmpty && drawn(stack) == [80] && rail() == nil && ui.anchorFrame("stack-tile:80") != nil,
                    "\(drawn(stack))")
        // The keys: → on the selected base opens it, ← from a PR in it folds it and selects the base.
        await ui.click(ui.anchor("pr:80"))
        let base = ModalRoute.github("https://github.com/acme/image-sync/pull/80").selectionKey
        await check("a click selects the base", model.selectedItem == base, model.selectedItem ?? "none")
        // → opens it: ↓ then reaches #81 in it.
        await ui.key(.right)
        await ui.until(2) { drawn(stack).starts(with: [80, 81]) }
        await ui.key(.down)
        await ui.key(.left)
        await ui.until(2) { ui.anchorFrame("pr:81") == nil }
        await check("← from #81 folds it, the base selected", model.openStacks.isEmpty && model.selectedItem == base, model.selectedItem ?? "none")
        model.openStacks = []
    }

    /// As the window server draws it, a PR group's label runs no line after its count, to the card's edge (T-1245).
    private static func groupLabelPlain(_ ui: Driver) async {
        let name = "a PR group's label runs no line after its count"
        guard let label = ui.anchorFrame("group:review") else { return fail(name, "the Review group's label") }
        await Driver.holdStill(0.5, drawn: true)
        let image = Snapshot.screenHidden ? nil : await Snapshot.grab(ui.window)
        if UITest.skipHidden(name) { return }
        guard let image else { return fail(name, "no capture: \(Snapshot.whyNoCapture(ui.window))") }
        let scale = CGFloat(image.width) / ui.window.frame.width
        // Its right half, where nothing but the card shows: window points from the bottom left, the capture's from the top.
        let strip = CGRect(x: label.midX * scale, y: (ui.window.frame.height - label.maxY) * scale,
                           width: label.width / 2 * scale, height: label.height * scale).integral
        guard let pixels = image.cropping(to: strip).flatMap({ Snapshot.Pixels($0, except: nil) }) else { return fail(name, "no pixels in its label") }
        let rows = pixels.bytes.count / (pixels.width * 4)
        let luma = (0..<rows).map { row in
            stride(from: row * pixels.width * 4, to: (row + 1) * pixels.width * 4, by: 4)
                .map { 0.2126 * Double(pixels.bytes[$0]) + 0.7152 * Double(pixels.bytes[$0 + 1]) + 0.0722 * Double(pixels.bytes[$0 + 2]) }
                .reduce(0, +) / Double(pixels.width)
        }
        // A line is a row that strays from its neighbors; the card's own fill moves less than a level per row.
        let strays = luma.indices.dropFirst().dropLast().map { abs(luma[$0] - (luma[$0 - 1] + luma[$0 + 1]) / 2) }
        await check(name, (strays.max() ?? 0) < 2, "rows' luminance \(luma.map { String(format: "%.1f", $0) }.joined(separator: ", "))")
    }

    /// The inbox's foot line (T-961): no To do line nor filter on the card; what waits on others folds into the line, Show
    /// and Hide, as drafts do.
    static func waitingFoldLine(_ model: AppModel, _ ui: Driver) async {
        model.search = ""
        model.settings.prFilter = .active
        await ui.until(3) { ui.anchorFrame("fold:waiting") != nil }
        let waiting = (model.prInbox[.waiting] ?? []).joined().map(\.url)
        let drawn = { waiting.filter { ui.anchorFrame("pill:\($0)") != nil } }
        await check("Active folds Waiting on others into the card's foot line", !waiting.isEmpty && ui.anchorFrame("group:waiting") == nil && drawn().isEmpty,
                    "\(waiting.count) waiting, \(drawn().count) drawn")
        await ui.click(ui.anchor("fold:waiting"))
        let above = { () -> Bool in
            guard let group = ui.anchorFrame("group:waiting"), let line = ui.anchorFrame("fold:waiting") else { return false }
            return group.minY > line.maxY
        }
        await check("Show shows them as a group above the line, which says Hide", model.settings.prFilter == .all && !drawn().isEmpty && above(),
                    "\(model.settings.prFilter), \(drawn().count) drawn")
        await ui.click(ui.anchor("fold:waiting"))
        await ui.until(2) { ui.anchorFrame("group:waiting") == nil }
        await check("Hide folds them back into the line", model.settings.prFilter == .active && drawn().isEmpty)
        await groupLabelPlain(ui)
        // T-1039: a dismissed PR folds into a line of its own, apart from what waits on others.
        guard let review = model.reviewRequests.first(where: model.waitsForReview) else {
            fail("a review waits in the seed")
            return
        }
        model.dismissReview(review.url)
        await ui.until(3) { ui.anchorFrame("fold:dismissed") != nil }
        await check("a dismissed review folds into its own line, not into Waiting on others", ui.anchorFrame("pill:\(review.url)") == nil
                    && ui.anchorFrame("group:dismissed") == nil && !(model.prInbox[.waiting] ?? []).joined().contains { $0.url == review.url })
        await ui.click(ui.anchor("fold:dismissed"))
        await check("its Show shows it as Dismissed above the line", ui.anchorFrame("pill:\(review.url)") != nil
                    && (ui.anchorFrame("group:dismissed")?.minY ?? 0) > (ui.anchorFrame("fold:dismissed")?.maxY ?? .infinity))
        await ui.click(ui.anchor("fold:dismissed"))
        await ui.until(2) { ui.anchorFrame("group:dismissed") == nil }
        await check("Hide folds it back", ui.anchorFrame("pill:\(review.url)") == nil)
        // A snoozed PR folds into a line of its own, beside the dismissed (2026-12-08, Co).
        // A PR alone, not in a stack: a stack stays in its base's group.
        let alone = model.prInbox(searched: false).values.joined().filter { $0.count == 1 }.map { $0[0] }
        guard let other = alone.first(where: { $0.url != review.url && model.standing($0).away == nil && model.inInbox($0) && model.prStackedOn($0) == nil }) else {
            model.bringBackReview(review.url)
            return fail("a second review in the seed")
        }
        let snooze = model.remind("Look later", at: model.now.addingTimeInterval(3600), links: [ModalRoute.github(other.url).selectionKey])
        await ui.until(3) { ui.anchorFrame("fold:snoozed") != nil }
        await check("a snoozed review folds into the snoozed line, apart from the dismissed", ui.anchorFrame("fold:snoozed") != nil
                    && ui.anchorFrame("fold:dismissed") != nil && ui.anchorFrame("pill:\(other.url)") == nil)
        await ui.click(ui.anchor("fold:snoozed"))
        await ui.until(3) { ui.anchorFrame("group:snoozed") != nil }
        model.scrollTarget = ModalRoute.github(other.url).selectionKey
        await ui.until(3) { ui.anchorFrame("pill:\(other.url)") != nil }
        await check("its Show shows it as Snoozed above the line, Dismissed still folded", ui.anchorFrame("pill:\(other.url)") != nil
                    && ui.anchorFrame("group:snoozed") != nil && ui.anchorFrame("group:dismissed") == nil,
                    "pill \(ui.anchorFrame("pill:\(other.url)") != nil), snoozed \(ui.anchorFrame("group:snoozed") != nil), dismissed \(ui.anchorFrame("group:dismissed") != nil), group \(model.prGroup(other)), shown \(model.expandedCards.map(\.rawValue).sorted())")
        await ui.click(ui.anchor("fold:snoozed"))
        model.removeNotice(snooze.id)
        model.bringBackReview(review.url)
        let snoozed = { (model.prInbox[.snoozed] ?? []).joined().count }
        await ui.until(2) { ui.anchorFrame("fold:dismissed") == nil && (snoozed() > 0) == (ui.anchorFrame("fold:snoozed") != nil) }
        await check("a line shows only while it counts one", ui.anchorFrame("fold:dismissed") == nil
                    && (snoozed() > 0) == (ui.anchorFrame("fold:snoozed") != nil), "\(snoozed()) snoozed")
    }

    /// Under 900 pt a PR row's date and task key end its byline, left of its pill (T-961); wider, the date has its column.
    static func narrowRows(_ model: AppModel, _ ui: Driver) async {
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
        await check("at 756 pt a PR row's date ends its byline, left of its pill", placed().map { $0.date.maxX < $0.pill.minX } == true,
                    "\(String(describing: placed()))")
        ui.window.setFrame(frame, display: true)
        await ui.settle(0.3)
        let ran = await ui.atLeast(width: Metric.narrowWindow + Space.section) {
            model.scrollTarget = key
            await check("wider than 900 pt its date is in its column, right of its pill", placed().map { $0.date.minX > $0.pill.maxX } == true,
                        "\(String(describing: placed()))")
        }
        if !ran { fail("a screen wider than 900 pt", "\(Int(ui.window.screen?.visibleFrame.width ?? 0)) pt") }
    }

    /// Show N More: the arrows reach every row it shows, Return opens one past the fifth; a filter that shows every row
    /// never lets the arrows select one the card doesn't draw.
    static func keysPastFive(_ model: AppModel, _ ui: Driver) async {
        let made = (1...7).compactMap { model.addFile(title: "Page note \($0)") }
        await ui.settle(0.5)
        let rows = model.listedFiles.map { ModalRoute.file($0.id).selectionKey }
        guard made.count == 7, rows.count == 7 else { return fail("seven files to walk", "\(rows.count)") }
        await ui.click(ui.anchor("show-more:files"))
        await check("Show 2 More shows every file", model.expandedCards.contains(.files) && ui.anchorFrame("item:\(rows[6])") != nil)
        await ui.click(ui.anchor("item:\(rows[0])"))
        await check("a click selects the first file", model.selectedItem == rows[0], model.selectedItem ?? "none")
        // ↓ past the fifth row: Return then opens the seventh.
        for _ in 0..<6 { await ui.key(.down) }
        await ui.until(2) { model.selectedItem == rows[6] }
        await ui.key(.return)
        await check("Return opens the seventh", model.modal?.selectionKey == rows[6], "\(String(describing: model.modal))")
        await ui.closeModal()

        // Show Fewer, then Pinned Only: a filter shows every pinned row, and the arrows walk only those.
        await ui.click(ui.anchor("show-more:files"))
        await check("Show Fewer folds the card back to five", !model.expandedCards.contains(.files))
        for file in made { model.setPinned(.file(file.id), true) }
        model.settings.pinnedOnly = true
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
        await ui.click(ui.anchor("item:\(pinned[0])"))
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
    static func capsAtTwenty(_ model: AppModel, _ ui: Driver) async {
        let made = (1...24).compactMap { model.addFile(title: "Long list \($0)") }
        await ui.settle(0.5)
        let rows = model.listedFiles.map { ModalRoute.file($0.id).selectionKey }
        guard made.count == 24, rows.count > PRCards.scrollsPast else { return fail("more than twenty files", "\(rows.count)") }
        let tall = CGFloat(PRCards.scrollsPast) * Metric.itemRow
        // The card's title line, twenty rows, Show Fewer and the foot's inset.
        let most = Metric.boxRow + Space.xs + tall + Metric.boxRow + Space.sm
        await ui.click(ui.anchor("show-more:files"))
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

        await ui.click(ui.anchor("item:\(rows[0])"))
        for _ in 1..<rows.count { await ui.key(.down) }
        func shown(_ key: String) -> CGFloat { ui.anchorView("item:\(key)")?.visibleRect.height ?? 0 }
        await check("↓ past the twentieth row scrolls the card to it", model.selectedItem == rows.last && shown(rows.last!) >= Metric.itemRow - 1,
                    "at \(model.selectedItem ?? "none"), \(shown(rows.last!)) pt of it shown")

        guard let fewer = await ui.steadyAnchor("show-more:files") else { return fail("Show Fewer under the rows") }
        let top = ui.anchorFrame("card:files")?.maxY ?? 0
        let page = ui.anchorView("card:files")?.enclosingScrollView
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
        await check("a search with more than twenty matches scrolls them inside the card",
                    abs((ui.anchorFrame("card-scroll:files")?.height ?? 0) - tall) < 1)
        model.search = ""
    }

    /// A PR's page in the modal stays when a poll no longer brings its item (a read notification's thread, a merge from HQ).
    static func prPageStays(_ model: AppModel, _ ui: Driver) async {
        guard let pr = model.ownPullRequests.first ?? model.reviewRequests.first else { return fail("a PR") }
        await ui.open(.github(pr.url))
        let gone = Snapshot.goneShown
        await check("the PR's page shows with its actions", ui.anchor("reload") != nil)
        await check("its window shows its row's pill (T-1150)", pr.kind != .pullRequest || ui.anchor("window-pill") != nil)
        model.github?.items.removeAll { $0.url == pr.url }
        await ui.settle(0.6)
        await check("a poll that drops it leaves its page, never This Item Is Gone",
              Snapshot.goneShown == gone && ui.anchor("reload") != nil && model.modal == .github(pr.url), "gone \(Snapshot.goneShown - gone)")
        await check("and the next poll asks GitHub for what the modal shows", model.modalGitHubURLs == [pr.url])

        // Remove from HQ in an artifact's window closes it: the sheet goes out as it was, never This Item Is Gone.
        guard let artifact = model.artifacts.first else { return fail("an artifact") }
        await ui.open(.artifact(artifact.id))
        await check("the artifact's page shows with its actions", ui.anchor("artifact-more") != nil)
        let before = Snapshot.goneShown
        model.removeArtifact(artifact.id)
        await ui.settle(0.8)
        await check("Remove from HQ closes its window without This Item Is Gone or its actions",
                    model.modal == nil && Snapshot.goneShown == before && ui.anchor("artifact-more") == nil,
                    "modal \(String(describing: model.modal)), gone \(Snapshot.goneShown - before)")
        await ui.undo()
    }

    /// A section's header pins under the toolbar while its section scrolls, over its cards, and its controls take clicks
    /// there (T-542): Sessions over its grid, Tasks over its outline, both AppKit.
    static func pinnedHeaders(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let scroll = outline.enclosingScrollView, let document = scroll.documentView,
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
        let backlog = model.settings.showBacklog
        await check("Tasks' header pins over its outline", pinned("toggle:backlog") != nil, "\(String(describing: ui.anchorFrame("toggle:backlog"))) under \(under)")
        await ui.click(pinned("toggle:backlog").map { NSPoint(x: $0.midX, y: $0.midY) })
        await check("its toggle takes a click there", model.settings.showBacklog != backlog)
        model.settings.showBacklog = backlog
    }

    /// ⇧⌘B in a task's window moves the selected subtask to the backlog, as B and ⌘⌫ act on it, not the window's task.
    static func subtaskToBacklog(_ model: AppModel, _ ui: Driver) async {
        guard let parent = model.addTask(status: .todo, title: "Window's task"), let sub = model.addSubtask(to: parent.id, title: "Its subtask") else {
            return fail("a task with a subtask")
        }
        await endUndoGroup(model)
        await ui.open(.task(parent.id))
        guard let sheet = ui.window.attachedSheet, let scoped = OutlineCoordinator.scoped(parent.id) else { return fail("the task's window and its outline") }
        scoped.select([sub.id])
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
        await ui.closeModal()
    }

}
