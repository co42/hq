import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// UI test: drives a test copy of HQ with key and mouse events posted to its own window, as a
/// person would, and checks what happened. Needs no Accessibility permission, and test runs
/// never reach Ghostty. Prints PASS or FAIL per check and quits with 0 or 1.
///   tools/uitest.sh   (APP_STORE and HQ_VAULT in /tmp, then HQ --uitest)
enum UITest {
    static var requested: Bool { TestRun.uiTest }
    /// The group running, for what a test copy logs.
    static var group: String? {
        get { TestRun.group }
        set { TestRun.group = newValue }
    }
    /// The views the test clicks, by name.
    static var anchors: [String: [WeakView]] { UIAnchors.anchors }
    static func ownProbes(in view: NSView) -> [String] { UIAnchors.ownProbes(in: view) }
    /// A group of checks: its name for UITEST_ONLY and the results, and how it runs.
    struct UIGroup {
        let name: String
        /// With motion, as the user sees it: cards slide and rows fade only then.
        var moving = false
        let run: @MainActor (AppModel, Driver) async -> Void

        init(_ name: String, moving: Bool = false, _ run: @escaping @MainActor (AppModel, Driver) async -> Void) {
            (self.name, self.moving, self.run) = (name, moving, run)
        }
    }

    /// Several groups run as one, on one reset.
    static func steps(_ runs: (@MainActor (AppModel, Driver) async -> Void)...) -> @MainActor (AppModel, Driver) async -> Void {
        { model, ui in for run in runs { await run(model, ui) } }
    }

    /// Every group, in the order a copy runs them. tools/uitest.sh reads their names here.
    @MainActor static let groups: [UIGroup] = [
        UIGroup("idle", idle), UIGroup("look", look), UIGroup("performance", performance), UIGroup("headerHandOvers", headerHandOvers),
        // The outline.
        UIGroup("outlineKeys", outlineKeys), UIGroup("outlineSections", outlineSections), UIGroup("outlineMoves", outlineMoves),
        UIGroup("outlineDrops", outlineDrops), UIGroup("outlineLooks", steps(outlineLooks, plateFills, titleLine)), UIGroup("lateChecks", lateChecks),
        UIGroup("foldedParentOpens", steps(foldedParentOpens, disclosures)), UIGroup("outlineHeight", outlineHeight), UIGroup("rowControls", rowControls),
        UIGroup("copyAndRemind", copyAndRemind), UIGroup("statusAge", statusAge), UIGroup("rowEnd", rowEnd), UIGroup("severalTasks", severalTasks),
        UIGroup("textInView", textInView), UIGroup("editorHeight", editorHeight), UIGroup("subtaskToBacklog", subtaskToBacklog),
        UIGroup("linksOnSelectedCards", linksOnSelectedCards), UIGroup("plusOnePicks", plusOnePicks), UIGroup("longDescriptionScroll", longDescriptionScroll),
        UIGroup("prChipMarks", prChipMarks), UIGroup("tipsWhileBehind", tipsWhileBehind), UIGroup("markdownEditing", markdownEditing), UIGroup("markdownWide", markdownWide),
        // The page and its cards.
        UIGroup("pageSelection", steps(pageSelection, singleSessionFace)), UIGroup("sectionOrder", steps(sectionOrder, settingsProjects)), UIGroup("prFaces", prFaces),
        UIGroup("waitingFaces", waitingFaces), UIGroup("stackPastFive", stackPastFive), UIGroup("waitingFoldLine", waitingFoldLine), UIGroup("narrowRows", narrowRows),
        UIGroup("wideDateColumns", wideDateColumns), UIGroup("keysPastFive", keysPastFive), UIGroup("capsAtTwenty", capsAtTwenty), UIGroup("prPageStays", prPageStays),
        UIGroup("zoomSteps", zoomSteps), UIGroup("linkRows", linkRows), UIGroup("pinnedHeaders", pinnedHeaders),
        // The toolbar and the menu bar.
        UIGroup("reminders", steps(reminders, newReminder)), UIGroup("projectsButton", projectsButton), UIGroup("menuBar", menuBar), UIGroup("quickOpenFocus", quickOpenFocus),
        // The modal and the sheets.
        UIGroup("modalEscape", modalEscape), UIGroup("tagLine", tagLine), UIGroup("modalSelection", modalSelection), UIGroup("fileSheets", fileSheets),
        UIGroup("sheetsFollowZoom", sheetsFollowZoom), UIGroup("slackLinks", slackLinks), UIGroup("archiveWindow", archiveWindow),
        UIGroup("webFind", webFind), UIGroup("fileFind", fileFind), UIGroup("webProcessEnds", webProcessEnds),
        // Sessions: the grid, teams, drags, forms and restarts.
        UIGroup("grid", grid), UIGroup("filteredGridDrag", filteredGridDrag), UIGroup("gridHoldsUnderDrag", gridHoldsUnderDrag),
        UIGroup("cardsFollowRoots", onTeam(cardsFollowRoots)), UIGroup("teamCard", onTeam(teamCard)),
        UIGroup("teamRowLadder", onTeam { model, ui, _, _, lead in await teamRowLadder(model, ui, lead) }),
        UIGroup("teamKeys", onTeam(teamKeys)),
        UIGroup("teamDrops", onTeam(teamDrops)), UIGroup("pinnedOverCards", onTeam { model, ui, collection, _, lead in await pinnedOverCards(model, ui, collection, lead) }),
        UIGroup("openAfterPin", onTeam(openAfterPin)), UIGroup("openCardFits", onTeam { model, ui, _, _, lead in await openCardFits(model, ui, lead) }),
        UIGroup("gridLines", onTeam(gridLines)), UIGroup("rowLines", onTeam(rowLines)), UIGroup("dropMenus", onTeam(dropMenus)), UIGroup("changedIDs", onTeam(changedIDs)),
        UIGroup("moveKeys", onTeam(moveKeys)), UIGroup("toggleClicks", onTeam(toggleClicks)), UIGroup("wholeRings", onTeam(wholeRings)),
        UIGroup("startForm", startForm), UIGroup("rolesModal", rolesModal), UIGroup("sessionTeam", sessionTeam), UIGroup("closedTeam", closedTeam),
        UIGroup("closedAfterClear", closedAfterClear), UIGroup("sessionRestarts", steps(sessionRestarts, reopenSessions)),
        UIGroup("answerForm", answerForm), UIGroup("answerScroll", answerScroll), UIGroup("answerFace", answerFace),
        UIGroup("answerEscape", answerEscape), UIGroup("answerNext", answerNext), UIGroup("answerOwn", answerOwn),
        // With motion, as the user sees it.
        UIGroup("rowsLand", moving: true, rowsLand), UIGroup("pointerPlates", pointerPlates), UIGroup("hoverPlates", hoverPlates),
        UIGroup("storyFlow", moving: true, storyFlow),
    ]
    /// UITEST_VERBOSE=1: where each click lands.
    static let verbose = ProcessInfo.processInfo.environment["UITEST_VERBOSE"] == "1"
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        let vault = ProcessInfo.processInfo.environment["HQ_VAULT"] ?? ""
        guard Store.isOverridden, vault.hasPrefix("/tmp/") || vault.hasPrefix("/private/tmp/") else {
            print("UITEST refused: set APP_STORE and HQ_VAULT to paths in /tmp")
            SelfTest.finish(code: 1)
            return
        }
        // No App Nap or timer coalescing while it runs: the timings measure HQ, not a napping app.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "UI test")
        Task {
            defer { ProcessInfo.processInfo.endActivity(activity) }
            // AppDelegate opens the window of a test run that has none.
            for _ in 0..<10 where model.window == nil {
                try? await Task.sleep(for: .seconds(0.5))
            }
            guard let window = model.window else {
                fail("the main window opened")
                SelfTest.finish(code: 1)
                return
            }
            // A launch on a slow vault: alone in its copy, on the notes tools/uitest.sh put in its vault.
            if ProcessInfo.processInfo.environment["UITEST_ONLY"] == "slowVault" {
                await slowVault(model, Driver(window: window, model: model))
                TestResults.end("uitest")
                SelfTest.finish(code: failures == 0 ? 0 : 1)
                return
            }
            try? await Task.sleep(for: .seconds(1))
            Driver.front(window)
            try? await Task.sleep(for: .seconds(0.5))
            // macOS turns down an activation while the user just typed in another app: asked again a few seconds, then the run
            // stops at once, naming that app, instead of judging every real click in a copy behind it.
            if !Store.background {
                for _ in 0..<10 where !NSApp.isActive {
                    Driver.front(window)
                    try? await Task.sleep(for: .seconds(0.5))
                }
                if !NSApp.isActive {
                    fail("a front run's copy becomes the active app", "\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "another app") kept it: run again once the Mac is left alone")
                    TestResults.end("uitest")
                    SelfTest.finish(code: 1)
                    return
                }
            }
            if verbose { print("  responder: \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"), active: \(NSApp.isActive), key: \(window.isKeyWindow), front: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")") }
            let ui = Driver(window: window, model: model)
            WindowSweep.start()
            // UITEST_ONLY=a,b runs those groups alone.
            // A drop on a task picks what it did before its menu: the grip's move a subtask, a carried task a link; a session nothing.
            DropMenu.pick = { menu, dropped in
                dropped == .session ? nil : menu.items.first { $0.title.hasPrefix(dropped == .movedTasks ? "Add as Subtask" : "Link to") }
            }
            // A menu shown for real runs a tracking loop a test copy never leaves: one no check captures fails by name instead.
            FaceMenu.show = { menu, id, _, _ in fail("a menu shows only where a check captures it", "\(group ?? "-"): \(id), \(menu.items.map(\.title))") }
            CompletionWatch.start()
            let only = ProcessInfo.processInfo.environment["UITEST_ONLY"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }
            // UITEST_EXCEPT=a,b runs every other group: the shard that takes what no other names.
            let except = Set((ProcessInfo.processInfo.environment["UITEST_EXCEPT"] ?? "").split(separator: ",").map(String.init))
            let still = Motion.still
            for entry in groups where only?.contains(entry.name) ?? !except.contains(entry.name) {
                let (name, run) = (entry.name, entry.run)
                let start = Date.now
                Motion.still = still && !entry.moving
                group = name
                await scenario(model, ui)
                let logged = AppLog.written["outline.log", default: 0]
                await run(model, ui)
                // What the group left for the next reset to clear.
                let left = TestReset.leaks(model, ui.window)
                if !left.isEmpty { print("LEFT \(name): \(left.joined(separator: ", "))") }
                hitSweep(ui, after: name)
                // A line in outline.log is a defect found at run time.
                await check("after \(name), the outline logged no defect", AppLog.written["outline.log", default: 0] == logged,
                            "\(AppLog.written["outline.log", default: 0] - logged) lines in outline.log")
                TestResults.group(name, seconds: Date.now.timeIntervalSince(start),
                                  note: String(format: "%d settles at their limit (%.1fs)", Driver.settledAtMost, Driver.settledAtMostSeconds))
                Driver.settledAtMost = 0
                Driver.settledAtMostSeconds = 0
            }
            if Store.background { await check("the test copy never took the focus", Store.stolenFocus == 0, "activated \(Store.stolenFocus) times: \(Store.stolenFocusWhen.joined(separator: "; "))") }
            print("  windows: \(WindowSweep.summary)")
            await check("every window HQ showed is set as .hqWindow() sets it: Quit never held back; its tooltips while HQ is behind, or in a copy behind none and the clicks let through",
                        WindowSweep.any && WindowSweep.misses.isEmpty, WindowSweep.summary)

            TestResults.end("uitest")
            SelfTest.finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// Each group starts on the same small seed whatever ran before it, so groups pass in any order, alone or in shards:
    /// no sheet, editor, search or selection; the seed's sessions, notifications and pull requests; no task or file notes.
    static func scenario(_ model: AppModel, _ ui: Driver) async {
        TestReset.page(model, ui.window)
        for folder in [model.vault?.tasksDirectory, model.vault?.filesDirectory].compactMap(\.self) {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        SeedData.fill(model, now: .now)
        model.tasks = []
        model.files = []
        // Links to the seed's tasks and notes go with them: no group lands on This Item Is Gone.
        model.fileDrafts = [:]
        model.notices = model.notices.map { notice in
            var kept = notice
            kept.links.removeAll { $0.hasPrefix("task:") || $0.hasPrefix("file:") }
            return kept
        }
        model.artifacts = model.artifacts.map { artifact in
            var kept = artifact
            kept.tasks = []
            return kept
        }
        // The seed filled the model again: its page state goes too.
        TestReset.page(model, ui.window)
        if let outline = ui.find(TaskOutlineView.self) { outline.deselectAll(nil) }
        await ui.settle(1)
        let left = TestReset.leaks(model, ui.window)
        await check("before \(group ?? "a group"), the reset left nothing behind", left.isEmpty, left.joined(separator: ", "), within: 0)
    }

    // MARK: Checks

    /// Passes as soon as `ok` holds: it's asked again until it does, at most `within` seconds, so a check needs no
    /// sleep before it. A check that something did *not* happen holds at once: `settle()` before it.
    static func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "", within seconds: Double = 2) async {
        let passed = await Driver.poll(within: seconds) { ok() ? true : nil } != nil
        record(name, passed, passed ? "" : detail())
    }

    /// `check` for a condition that awaits, such as a web page's answer.
    static func check(_ name: String, _ detail: @autoclosure () -> String = "", within seconds: Double = 2, _ ok: () async -> Bool) async {
        let passed = await Driver.poll(within: seconds) { await ok() ? true : nil } != nil
        record(name, passed, passed ? "" : detail())
    }

    /// A check whose fixture failed: no condition to wait for, it records at once.
    static func fail(_ name: String, _ detail: String = "") {
        record(name, false, detail)
    }

    /// A perf check: its measure goes in the results on a pass too, so the runs of a repeat can be compared.
    static func measured(_ name: String, _ ok: Bool, _ measure: String) {
        record(name, ok, measure)
    }

    /// What a check needs, found within `seconds`: a lookup that finds nothing records one FAIL naming it.
    static func require<T>(_ what: String, within seconds: Double, _ find: () -> T?) async -> T? {
        require(what, await Driver.poll(within: seconds, find))
    }

    /// What a check needs, already looked up: nil records one FAIL naming it.
    static func require<T>(_ what: String, _ value: T?) -> T? {
        if value == nil { record("\(group ?? "a group") finds \(what)", false, "not found") }
        return value
    }

    static func record(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        // UITEST_TIMES=1: how long since the last check, where it was over half a second.
        let gap = Date.now.timeIntervalSince(lastCheck)
        lastCheck = .now
        if showTimes, gap > 0.5 { print(String(format: "  %.1fs", gap)) }
        TestResults.check(name, ok, detail)
    }
    private static var lastCheck = Date.now
    private static let showTimes = ProcessInfo.processInfo.environment["UITEST_TIMES"] == "1"

    /// A click a background run can't make: judged in front, skipped in the background, saying why.
    static func tableCheck(_ ui: Driver, _ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "", because reason: String) async {
        if ui.canClickTables { await check(name, ok(), detail()) } else { skip(name, because: reason) }
    }

    /// Every clickable on screen sits inside each of its containers: one laid out past its container takes no clicks (T-207, T-255).
    static func hitSweep(_ ui: Driver, after group: String) {
        let windows = [ui.window, ui.window.attachedSheet].compactMap { $0 }
        var views: [(String, NSView)] = anchors.flatMap { name, probes in probes.compactMap(\.view).map { (name, $0) } }
        func collect(_ view: NSView) {
            if view is NSTableRowView || view is NSTableCellView || view is NSControl || view is SessionGrid.CardView {
                views.append((String(describing: type(of: view)), view))
            }
            view.subviews.forEach(collect)
        }
        windows.compactMap(\.contentView).forEach(collect)
        var outside: [String] = []
        var checked = 0
        for (name, view) in views where windows.contains(where: { $0 === view.window }) {
            guard !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 1, view.bounds.height > 1 else { continue }
            checked += 1
            let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
            var parent = view.superview
            while let container = parent, !(container is NSClipView || container is NSScrollView) {
                // SwiftUI's and AppKit's private hosts (`_NSGraphicsView`) may be smaller than what they host.
                let own = !String(describing: type(of: container)).hasPrefix("_")
                if own, !container.bounds.insetBy(dx: -1, dy: -1).contains(view.convert(center, to: container)) {
                    outside.append("\(name) outside its \(type(of: container))")
                    break
                }
                parent = container.superview
            }
        }
        // A row view a table no longer tracks stays where its row was (T-807).
        for table in Set(views.compactMap { $0.1.superview as? NSTableView }) where !table.untrackedRowViews.isEmpty {
            outside.append("a row view \(type(of: table)) no longer tracks")
        }
        record("after \(group), every clickable on screen sits inside its containers", outside.isEmpty,
              "\(checked) checked: " + Set(outside).sorted().prefix(6).joined(separator: "; "))
    }

    /// An item's menu as its builder makes it, for the right-click and the ⋯ alike.
    static func menu(_ view: some View, _ model: AppModel) -> NSMenu {
        let menu = NSHostingMenu(rootView: view.environment(model))
        menu.update()
        return menu
    }

    /// Picks the item at `path` ("Team", "Make Root"), as a click on it does. False when it isn't there or is off.
    @discardableResult
    static func perform(_ menu: NSMenu, _ path: String...) -> Bool {
        var current = menu
        for title in path.dropLast() {
            guard let next = current.items.first(where: { $0.title == title })?.submenu else { return false }
            current = next
        }
        guard let index = current.items.firstIndex(where: { $0.title == path.last }), current.items[index].isEnabled else { return false }
        current.performActionForItem(at: index)
        return true
    }

    static func skip(_ name: String, because reason: String? = nil) {
        TestResults.skip(name, because: reason ?? (Store.background ? "a background run is never the active app (HQ_FOREGROUND=1 runs it)" : "HQ can't become the active app (is the screen locked?)"))
    }

    /// A check of window pixels, skipped when the screen is hidden now or was while it captured: its captures then fail or
    /// show web pages blank, and judge nothing.
    static func skipHidden(_ name: String, wasHidden: Bool = false) -> Bool {
        guard wasHidden || Snapshot.screenHidden else { return false }
        skip(name, because: "the screen is locked, asleep or under its screen saver: window captures fail, and web pages draw nothing")
        return true
    }
}
