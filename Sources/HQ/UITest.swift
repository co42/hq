import AppKit
import HQKit
import SwiftUI

/// UI test: drives a test copy of HQ with key and mouse events posted to its own window, as a
/// person would, and checks what happened. Needs no Accessibility permission, and test runs
/// never reach Ghostty. Prints PASS or FAIL per check and quits with 0 or 1.
///   tools/uitest.sh   (APP_STORE and HQ_VAULT in /tmp, then HQ --uitest)
enum UITest {
    static let requested = CommandLine.arguments.contains("--uitest")
    /// The group running, for what a test copy logs.
    static var group: String?
    /// The groups that run with motion, as the user sees it: cards slide and rows fade only then.
    static let moving: Set<String> = ["storyFlow", "rowsLand"]
    /// The views the test clicks.
    /// Every probe by name: a sheet on its way out may still hold one beside the live window's.
    static var anchors: [String: [WeakView]] = [:]

    static func register(_ name: String, _ view: NSView) {
        register(name, WeakView(view: view), view)
    }
    static func register(_ name: String, _ group: AnchorGroup, _ token: AnchorGroup.Token) {
        register(name, WeakView(group: group, token: token), token)
    }
    /// The last one registered answers first: a probe SwiftUI just updated, a spot that just moved.
    private static func register(_ name: String, _ entry: WeakView, _ key: AnyObject) {
        var probes = anchors[name, default: []].filter { !$0.isGone && !$0.is(key) }
        probes.append(entry)
        anchors[name] = probes
    }
    /// The anchors under `view` with an AppKit view of their own.
    static func ownProbes(in view: NSView) -> [String] { AnchorView.own(in: view) }
    static func unregister(_ name: String, _ key: AnyObject) {
        anchors[name] = anchors[name]?.filter { !$0.isGone && !$0.is(key) }
    }
    /// UITEST_VERBOSE=1: where each click lands.
    static let verbose = ProcessInfo.processInfo.environment["UITEST_VERBOSE"] == "1"
    private static var failures = 0
    private static var count = 0
    private static var skipped = 0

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
                await check("the main window opened", false)
                SelfTest.finish(code: 1)
                return
            }
            // A launch on a slow vault: alone in its copy, on the notes tools/uitest.sh put in its vault.
            if ProcessInfo.processInfo.environment["UITEST_ONLY"] == "slowVault" {
                await slowVault(model, Driver(window: window, model: model))
                print(failures == 0 ? "UITEST PASS \(count) checks" : "UITEST FAIL \(failures) of \(count) checks")
                SelfTest.finish(code: failures == 0 ? 0 : 1)
                return
            }
            try? await Task.sleep(for: .seconds(1))
            Driver.front(window)
            try? await Task.sleep(for: .seconds(0.5))
            if verbose { print("  responder: \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"), active: \(NSApp.isActive), key: \(window.isKeyWindow), front: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")") }
            let ui = Driver(window: window, model: model)
            SeedData.fill(model, now: .now)
            // Seed tasks and files have no notes: each check makes its own in the test vault.
            model.tasks = []
            model.files = []
            await ui.settle(0.5)
            // UITEST_ONLY=a,b runs those groups alone.
            // A drop on a task picks what it did before its menu: the grip's move a subtask, a carried task a link.
            OutlineCoordinator.pickDropChoice = { menu, moved in menu.items.first { $0.title.hasPrefix(moved ? "Add as Subtask" : "Link to") } }
            let only = ProcessInfo.processInfo.environment["UITEST_ONLY"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }
            // UITEST_EXCEPT=a,b runs every other group: the shard that takes what no other names.
            let except = Set((ProcessInfo.processInfo.environment["UITEST_EXCEPT"] ?? "").split(separator: ",").map(String.init))
            let groups: [(String, @MainActor (AppModel, Driver) async -> Void)] = [
                ("idle", idle), ("grid", grid), ("pageSelection", pageSelection), ("outlineKeys", outlineKeys), ("outlineDrops", outlineDrops),
                ("outlineLooks", outlineLooks), ("modal", modal), ("performance", performance), ("lateChecks", lateChecks),
                ("foldedParentOpens", foldedParentOpens), ("outlineHeight", outlineHeight), ("disclosures", disclosures), ("singleSessionFace", singleSessionFace), ("prFaces", prFaces), ("newReminder", newReminder), ("reminders", reminders), ("waitingFaces", waitingFaces), ("projectsButton", projectsButton), ("rowControls", rowControls), ("typingKeepsRows", typingKeepsRows), ("menuBar", menuBar), ("copyAndRemind", copyAndRemind), ("markdownEditing", markdownEditing), ("markdownWide", markdownWide),
                ("slackLinks", slackLinks),
                ("pageFixes", pageFixes),
                ("look", look), ("headerHandOvers", headerHandOvers),
                ("rolesAndForms", rolesAndForms), ("modalEscape", modalEscape),
                ("teams", teams),
                ("sessionDrags", sessionDrags),
                ("taskLinks", taskLinks),
                ("doingDays", doingDays),
                ("archiveWindow", archiveWindow),
                ("quickOpenFocus", quickOpenFocus),
                ("answerForm", answerForm),
                ("answerScroll", answerScroll), ("answerFace", answerFace), ("answerQuit", answerQuit), ("answerEscape", answerEscape), ("answerNext", answerNext), ("answerOwn", answerOwn),
                ("webFind", webFind), ("fileFind", fileFind), ("webProcessEnds", webProcessEnds),
                ("sessionStarts", sessionStarts),
                ("sectionOrder", sectionOrder),
                ("sessionRestarts", sessionRestarts),
                ("reopenSessions", reopenSessions),
                // Last in its copy but for hoverPlates' last shard: under load, the groups after it found rows outside their outline (T-807).
                ("storyFlow", storyFlow),
                ("rowsLand", rowsLand),
                // Last in its copy: the drag session it starts through AppKit never ends in a test copy, and holds back alerts.
                ("hoverPlates", hoverPlates),
                ("pointerPlates", pointerPlates),
                ("severalTasks", severalTasks),
                ("textInView", textInView),
                ("editorHeight", editorHeight),
            ]
            let still = Motion.still
            for (name, run) in groups where only?.contains(name) ?? !except.contains(name) {
                let start = Date.now
                Motion.still = still && !UITest.moving.contains(name)
                group = name
                await scenario(model, ui)
                let logged = AppLog.written["outline.log", default: 0]
                await run(model, ui)
                hitSweep(ui, after: name)
                // A line in outline.log is a defect found at run time.
                await check("after \(name), the outline logged no defect", AppLog.written["outline.log", default: 0] == logged,
                            "\(AppLog.written["outline.log", default: 0] - logged) lines in outline.log")
                print(String(format: "GROUP %@ %.1fs, %d settles at their limit (%.1fs)", name, Date.now.timeIntervalSince(start), Driver.settledAtMost, Driver.settledAtMostSeconds))
                Driver.settledAtMost = 0
                Driver.settledAtMostSeconds = 0
            }
            if Store.background { await check("the test copy never took the focus", Store.stolenFocus == 0, "activated \(Store.stolenFocus) times: \(Store.stolenFocusWhen.joined(separator: "; "))") }

            let skips = skipped == 0 ? "" : ", \(skipped) skipped"
            print(failures == 0 ? "UITEST PASS \(count) checks\(skips)" : "UITEST FAIL \(failures) of \(count) checks\(skips)")
            SelfTest.finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// Each group starts on the same small seed whatever ran before it, so groups pass in any order, alone or in shards:
    /// no sheet, editor, search or selection; the seed's sessions, notifications and pull requests; no task or file notes.
    static func scenario(_ model: AppModel, _ ui: Driver) async {
        for window in [ui.window.attachedSheet, ui.window].compactMap(\.self) {
            (window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        }
        ui.window.makeFirstResponder(nil)
        AppDelegate.shared?.quickOpenPanel.dismiss()
        NSApp.windows.filter { $0 !== ui.window && $0.isVisible && $0.className.contains("Popover") }.forEach { $0.close() }
        model.closeModal()
        model.editingDescription = nil
        model.showSetup = false
        model.search = ""
        model.taskSearch = ""
        model.filesSearch = ""
        // A modal's search and an edit in progress stay in the model after the modal closes.
        model.closedQuery = ""
        model.archiveQuery = ""
        model.quickOpenQuery = ""
        model.renamingSession = nil
        model.roleEdit = nil
        model.escapeDrops = nil
        model.reopenOffer = nil
        model.problem = nil
        model.zoom = 1
        model.showBacklog = false
        model.showDone = false
        model.folded = []
        model.sectionOrder = PageSection.allCases
        model.pinnedOnly = false
        model.expandedCards = []
        model.openStacks = []
        model.prFilter = .active
        model.shownDescriptions = []
        model.selectSection(nil)
        for folder in [model.vault?.tasksDirectory, model.vault?.filesDirectory].compactMap(\.self) {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        SeedData.fill(model, now: .now)
        model.tasks = []
        // The seed's tasks go: so do their folds and filters.
        model.fold = [:]
        model.storyFilter = []
        model.files = []
        model.selectedTasks = []
        model.selectedSession = nil
        model.selectedItem = nil
        model.focusedTask = nil
        model.remindersShown = false
        model.reminderShown = nil
        SlackClipboard.testText = nil
        SlackClipboard.testChange += 1
        model.undoManager?.removeAllActions()
        if let outline = ui.find(TaskOutlineView.self) { outline.deselectAll(nil) }
        if let scroll = ui.find(TaskOutlineView.self)?.enclosingScrollView ?? ui.window.contentView.flatMap({ ui.find(NSScrollView.self, in: $0) }) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
        }
        await ui.settle(1)
    }

    // MARK: Checks

    /// Passes as soon as `ok` holds: it's asked again until it does, at most `within` seconds, so a check needs no
    /// sleep before it. A check that something did *not* happen holds at once: `settle()` before it.
    static func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "", within seconds: Double = 2) async {
        var passed = ok()
        let deadline = Date.now.addingTimeInterval(seconds * Driver.slowdown)
        while !passed && Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            passed = ok()
        }
        record(name, passed, passed ? "" : detail())
    }

    static func record(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        // UITEST_TIMES=1: how long since the last check, where it was over half a second.
        let gap = Date.now.timeIntervalSince(lastCheck)
        lastCheck = .now
        if showTimes, gap > 0.5 { print(String(format: "  %.1fs", gap)) }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }
    private static var lastCheck = Date.now
    private static let showTimes = ProcessInfo.processInfo.environment["UITEST_TIMES"] == "1"

    /// A click on an AppKit table: macOS hands it over only while HQ is the active app.
    static func tableCheck(_ ui: Driver, _ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") async {
        if ui.canClickTables { await check(name, ok(), detail()) } else { skip(name) }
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
        record("after \(group), every clickable on screen sits inside its containers (\(checked))", outside.isEmpty,
              Set(outside).sorted().prefix(6).joined(separator: "; "))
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
        skipped += 1
        print("SKIP \(name): " + (reason ?? (Store.background ? "a background run is never the active app (HQ_FOREGROUND=1 runs it)" : "HQ can't become the active app (is the screen locked?)")))
    }

    /// A check of window pixels, skipped when the screen is hidden now or was while it captured: its captures then fail or
    /// show web pages blank, and judge nothing.
    static func skipHidden(_ name: String, wasHidden: Bool = false) -> Bool {
        guard wasHidden || Snapshot.screenHidden else { return false }
        skip(name, because: "the screen is locked, asleep or under its screen saver: window captures fail, and web pages draw nothing")
        return true
    }
}

/// Posts events to the window as the system would, and finds what to click.
@MainActor
struct Driver {
    let window: NSWindow
    let model: AppModel
    /// Room kept above and below what a test clicks: the toolbar and the section bar float over the page.
    static let overlayClearance: CGFloat = 160

    /// The window HQ's events go to. In the background it stays behind the user's windows and HQ stays inactive.
    static func front(_ window: NSWindow) {
        if Store.background {
            window.makeKey()
            window.orderBack(nil)
        } else {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    enum Key {
        case `return`, escape, up, down, left, right, delete, tab, space

        var characters: String {
            switch self {
            case .return: "\r"
            case .escape: "\u{1b}"
            case .delete: "\u{7f}"
            case .tab: "\t"
            case .space: " "
            case .up: String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!)
            case .down: String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
            case .left: String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!)
            case .right: String(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!)
            }
        }

        var code: UInt16 {
            switch self {
            case .return: 36
            case .escape: 53
            case .delete: 51
            case .tab: 48
            case .space: 49
            case .up: 126
            case .down: 125
            case .left: 123
            case .right: 124
            }
        }
    }

    /// How much longer a wait may take than alone: shards run side by side (UITEST_SLOWDOWN, 1 by default).
    static let slowdown = ProcessInfo.processInfo.environment["UITEST_SLOWDOWN"].flatMap(Double.init) ?? 1
    /// Settles that reached their limit, and their seconds: something kept moving.
    static var settledAtMost = 0
    static var settledAtMostSeconds = 0.0

    /// Waits until HQ's windows hold still, at most `seconds`: no window, view or layer moved, appeared or faded for
    /// three frames in a row. Animations that repeat for ever (a face's sway, a card's breath) don't count.
    func settle(_ seconds: Double = 0.2) async {
        await Driver.holdStill(seconds)
    }

    /// `settle` for code with no driver: snapshots. `drawn`: still once each animation drew its last frame, its completion
    /// yet to run, which a capture doesn't see (T-993).
    static func holdStill(_ seconds: Double, drawn: Bool = false) async {
        let deadline = Date.now.addingTimeInterval(seconds * Driver.slowdown)
        var last = Driver.stillness(drawn: drawn)
        var seen = Seen(drawn: drawn)
        var why: String?
        var still = 0
        while Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(8))
            let next = Driver.stillness(drawn: drawn)
            if next == last, next != nil {
                still += 1
                if still >= 3 { return }
            } else {
                still = 0
                last = next
                let now = Seen(drawn: drawn)
                why = now.moving ?? now.change(from: seen) ?? why
                seen = now
            }
        }
        Driver.settledAtMost += 1
        Driver.settledAtMostSeconds += seconds
        print(String(format: "  settle at its limit, %.2f s: ", seconds) + (why ?? "nothing seen moving"))
    }

    /// What `stillness` reads, layer by layer, to name what moved last when a settle hits its limit (T-993).
    struct Seen {
        struct Place: Equatable {
            let position: CGPoint, size: CGSize, opacity: Float, hidden: Bool
        }
        private(set) var layers: [(layer: CALayer, place: Place)] = []
        private(set) var windows: [(number: Int, frame: NSRect, alpha: CGFloat, name: String)] = []
        /// The finite animation that runs, if one does.
        private(set) var moving: String?

        init(drawn: Bool) {
            var layers: [(layer: CALayer, place: Place)] = []
            var moving: String?
            func walk(_ layer: CALayer) -> Bool {
                if Driver.unwatched(layer, drawn: drawn) { return true }
                if let key = layer.animationKeys()?.first(where: { layer.animation(forKey: $0).map { Driver.moving($0, on: layer, drawn: drawn) } ?? false }) {
                    moving = "\(layer.animation(forKey: key).map { "\(Swift.type(of: $0))" } ?? "an animation") \"\(key)\" on \(Seen.name(of: layer))"
                    return false
                }
                layers.append((layer: layer, place: Place(position: layer.position, size: layer.bounds.size, opacity: layer.opacity, hidden: layer.isHidden)))
                for sublayer in layer.sublayers ?? [] where !walk(sublayer) { return false }
                return true
            }
            for window in NSApp.windows where window.isVisible {
                windows.append((number: window.windowNumber, frame: window.frame, alpha: window.alphaValue, name: "\(Swift.type(of: window))"))
                if let layer = (window.contentView?.superview ?? window.contentView)?.layer, !walk(layer) { break }
            }
            self.layers = layers
            self.moving = moving
        }

        /// The first window or layer that differs from `old`, and how.
        func change(from old: Seen) -> String? {
            for window in windows {
                guard let before = old.windows.first(where: { $0.number == window.number }) else { return "\(window.name) appeared" }
                if before.frame != window.frame { return "\(window.name) moved \(before.frame) → \(window.frame)" }
                if before.alpha != window.alpha { return "\(window.name) faded \(before.alpha) → \(window.alpha)" }
            }
            if let gone = old.windows.first(where: { window in !windows.contains { $0.number == window.number } }) { return "\(gone.name) went" }
            let before = Dictionary(old.layers.map { (ObjectIdentifier($0.layer), $0.place) }, uniquingKeysWith: { first, _ in first })
            for (layer, place) in layers {
                guard let was = before[ObjectIdentifier(layer)] else { return "\(Self.name(of: layer)) appeared" }
                guard was != place else { continue }
                if was.position != place.position { return "\(Self.name(of: layer)) moved \(was.position) → \(place.position)" }
                if was.size != place.size { return "\(Self.name(of: layer)) resized \(was.size) → \(place.size)" }
                if was.opacity != place.opacity { return "\(Self.name(of: layer)) faded \(was.opacity) → \(place.opacity)" }
                return "\(Self.name(of: layer)) \(place.hidden ? "hid" : "showed")"
            }
            let now = Set(layers.map { ObjectIdentifier($0.layer) })
            return old.layers.first { !now.contains(ObjectIdentifier($0.layer)) }.map { "\(Self.name(of: $0.layer)) went" }
        }

        /// The view a layer draws for, its generic parameters cut: "CAShapeLayer in TaskOutlineView".
        private static func name(of layer: CALayer) -> String {
            var owner: CALayer? = layer
            while let current = owner, !(current.delegate is NSView) { owner = current.superlayer }
            let view = (owner?.delegate as? NSView).map { "\(Swift.type(of: $0))".split(separator: "<").first.map(String.init) ?? "" } ?? "no view"
            return owner === layer ? view : "\(Swift.type(of: layer)) in \(view)"
        }
    }

    /// A fixed wait, for what is measured in time: a tooltip's delay, the main thread's rest.
    func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Whether a finite animation still runs: a spinner's never ends, its count the largest float rather than infinity; with
    /// `drawn`, one past its last frame doesn't either, though Core Animation hasn't taken it off yet (T-993).
    static func moving(_ animation: CAAnimation, on layer: CALayer, drawn: Bool) -> Bool {
        guard animation.repeatDuration == 0, animation.repeatCount < 1e6 else { return false }
        guard drawn, animation.beginTime > 0 else { return true }
        // A duration left at 0 takes its transaction's, 0.25 s unless set.
        let end = animation.beginTime + (animation.duration > 0 ? animation.duration : 0.25) * Double(max(animation.repeatCount, 1)) * (animation.autoreverses ? 2 : 1)
        return layer.convertTime(CACurrentMediaTime(), from: nil) < end + 0.017
    }

    /// A layer a settle doesn't wait for: a text view's caret, which blinks for as long as it's edited, and, unless `drawn`
    /// (a capture shows them), the scroll pocket's glass and the titlebar's edge, which AppKit fades as content passes under
    /// the toolbar (T-1037).
    static func unwatched(_ layer: CALayer, drawn: Bool) -> Bool {
        if layer.delegate is NSTextInsertionIndicator { return true }
        guard !drawn, let view = layer.delegate as? NSView else { return false }
        return ["NSScrollPocket", "_NSTitlebarDecorationView"].contains(NSStringFromClass(Swift.type(of: view)))
    }

    /// A print of every visible window's layers: nil while one runs a finite animation.
    static func stillness(drawn: Bool = false) -> Int? {
        var hasher = Hasher()
        func walk(_ layer: CALayer) -> Bool {
            if unwatched(layer, drawn: drawn) { return true }
            if let keys = layer.animationKeys(), keys.contains(where: { layer.animation(forKey: $0).map { moving($0, on: layer, drawn: drawn) } ?? false }) {
                return false
            }
            hasher.combine(layer.position.x)
            hasher.combine(layer.position.y)
            hasher.combine(layer.bounds.width)
            hasher.combine(layer.bounds.height)
            hasher.combine(layer.opacity)
            hasher.combine(layer.isHidden)
            for sublayer in layer.sublayers ?? [] where !walk(sublayer) { return false }
            return true
        }
        for window in NSApp.windows where window.isVisible {
            hasher.combine(window.windowNumber)
            hasher.combine(window.frame.minX)
            hasher.combine(window.frame.minY)
            hasher.combine(window.frame.width)
            hasher.combine(window.frame.height)
            hasher.combine(window.alphaValue)
            if let layer = (window.contentView?.superview ?? window.contentView)?.layer, !walk(layer) { return nil }
        }
        return hasher.finalize()
    }

    /// Waits until `done` holds, at most `seconds`.
    func until(_ seconds: Double = 2, _ done: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(seconds * Driver.slowdown)
        while !done() && Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The middle of an anchored view, in its window's coordinates (the main window's or its sheet's).
    func anchor(_ name: String) -> NSPoint? {
        let probes = UITest.anchors[name, default: []].compactMap(\.view)
        guard let view = probes.last(where: { $0.window === window.attachedSheet && $0.window != nil }) ?? probes.last(where: { $0.window === window }) else {
            if !Driver.polling { print("  (no anchor \(name))") }
            return nil
        }
        // Clear of the toolbar and the section bar that float over the page, as the page lays out after a scroll.
        view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
        (view.window ?? window).layoutIfNeeded()
        let frame = view.convert(view.bounds, to: nil)
        return NSPoint(x: frame.midX, y: frame.midY)
    }

    /// An anchor once it stops moving: a sheet that just opened still slides in.
    func steadyAnchor(_ name: String, within seconds: Double = 2) async -> NSPoint? {
        let deadline = Date.now.addingTimeInterval(seconds * Driver.slowdown)
        var last: NSPoint?
        while Date.now < deadline {
            Driver.polling = true
            let next = anchor(name)
            Driver.polling = false
            if let next, next == last { return next }
            last = next
            try? await Task.sleep(for: .milliseconds(16))
        }
        return anchor(name)
    }

    /// What `find` gives once it gives something, at most `seconds`: under load a control still being laid out (a card's
    /// line that switched for its width) shows a moment later (T-993).
    func found<T>(within seconds: Double = 2, _ find: () -> T?) async -> T? {
        let deadline = Date.now.addingTimeInterval(seconds * Driver.slowdown)
        while Date.now < deadline {
            Driver.polling = true
            let value = find()
            Driver.polling = false
            if let value { return value }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return find()
    }

    /// True while a wait asks for an anchor that may not be there yet.
    static var polling = false

    /// Where a click aims once it holds still, at most 1 s: a sheet still sliding in, or a layout still settling under load,
    /// moves what it aims at between the reading and the press (T-518).
    func steady(_ first: NSPoint, _ point: () async -> NSPoint?) async -> NSPoint {
        var last = first
        let deadline = Date.now.addingTimeInterval(Driver.slowdown)
        while Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(16))
            Driver.polling = true
            let next = await point()
            Driver.polling = false
            guard let next, next != last else { return last }
            last = next
        }
        return last
    }

    /// What `point` gives once it gives something, at most 2 s: a view that just appeared, a sheet still opening.
    func appearing(_ point: () async -> NSPoint?) async -> NSPoint? {
        let deadline = Date.now.addingTimeInterval(2 * Driver.slowdown)
        while true {
            Driver.polling = true
            let found = await point()
            Driver.polling = false
            if found != nil || Date.now >= deadline { return found }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// An anchored view's frame in its window.
    func anchorFrame(_ name: String) -> NSRect? {
        guard let view = UITest.anchors[name, default: []].compactMap(\.view).last(where: { $0.window != nil }) else { return nil }
        view.window?.layoutIfNeeded()
        return view.convert(view.bounds, to: nil)
    }

    /// The window of the popover that shows `name`.
    func popoverWindow(_ name: String) -> NSWindow? {
        UITest.anchors[name, default: []].compactMap(\.view)
            .last(where: { $0.window != nil && $0.window !== window && $0.window !== window.attachedSheet })?.window
    }

    /// A key typed in the popover that shows `name`, as its text field gets it.
    func key(_ key: Key, inPopover name: String) async {
        guard let popover = popoverWindow(name) else { return }
        let arrows: NSEvent.ModifierFlags = [.up, .down, .left, .right].contains(key) ? [.numericPad, .function] : []
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: arrows, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: popover.windowNumber, context: nil, characters: key.characters,
                                               charactersIgnoringModifiers: key.characters, isARepeat: false, keyCode: key.code) else { continue }
            popover.sendEvent(event)
        }
        await settle(0.2)
    }

    /// A click on an anchor in a popover's own window, as that window gets it. False when no popover shows it.
    func clickInPopover(_ name: String) async -> Bool {
        guard let (popover, point) = popoverPoint(name) else { return false }
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: popover.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                               pressure: type == .leftMouseDown ? 1 : 0)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return false }
        // Through the queue, as a real click: SwiftUI misses a press sent while it updates.
        NSApp.postEvent(down, atStart: false)
        NSApp.postEvent(up, atStart: false)
        await settle(0.4)
        return true
    }

    func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view else { return nil }
        if let match = view as? T { return match }
        for child in view.subviews { if let match = find(type, in: child) { return match } }
        return nil
    }

    /// The window at least `width` wide while `body` runs, whatever screen it opened on, then as it was. False, with
    /// nothing run, when its screen is narrower.
    func atLeast(width: CGFloat, _ body: () async -> Void) async -> Bool {
        let original = window.frame
        guard let screen = window.screen?.visibleFrame, screen.width >= width else { return false }
        if original.width < width {
            let x = max(screen.minX, min(original.minX, screen.maxX - width))
            window.setFrame(NSRect(x: x, y: original.minY, width: width, height: original.height), display: true)
            await until(2) { model.windowSize.width >= width }
            await settle(0.3)
        }
        await body()
        if window.frame != original {
            window.setFrame(original, display: true)
            await settle(0.3)
        }
        return true
    }

    /// A table's row in view, clear of the toolbar and the section bar that float over the page.
    func show(row: Int, in table: NSTableView) {
        guard row >= 0, row < table.numberOfRows else { return }
        table.scrollToVisible(table.rect(ofRow: row).insetBy(dx: 0, dy: -Driver.overlayClearance))
        window.layoutIfNeeded()
    }

    /// A click in the middle of a view, which must be what the window hits there: not a bar floating over it.
    /// In the background, where a table takes no synthetic click, a button is pressed in code once the hit is checked.
    func click(on view: NSView, line: Int = #line, file: String = #fileID) async {
        view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
        window.layoutIfNeeded()
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let hit = view.window === window ? hitView(point) : nil
        guard let hit, hit === view || hit.isDescendant(of: view) else {
            return UITest.record("a click at \(file):\(line) lands on what it aims at", false,
                                 "\(Swift.type(of: view)) under \(hit.map { String(describing: Swift.type(of: $0)) } ?? "nothing")")
        }
        if !canClickTables, let button = view as? NSButton { button.performClick(nil); return await settle(0.3) }
        await click(point, line: line, file: file)
    }

    /// The mouse-up waits in the queue while the window handles the mouse-down, as AppKit's
    /// tracking loops (tables, outlines) expect.
    func click(_ point: @autoclosure () async -> NSPoint?, count: Int = 1, flags: NSEvent.ModifierFlags = [], inSheet: Bool = false, line: Int = #line, file: String = #fileID) async {
        guard let found = await appearing(point) else { return UITest.record("a click at \(file):\(line) finds what it clicks", false, "no anchor or point") }
        let point = await steady(found, point)
        let target = inSheet ? window.attachedSheet ?? window : window
        if UITest.verbose {
            let hit = hitView(point, in: target)
            let probe = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: target.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            print("  click at \(Int(point.x)),\(Int(point.y)) on \(hit.map { String(describing: Swift.type(of: $0)) } ?? "nothing"), first mouse: \(hit?.acceptsFirstMouse(for: probe) ?? false), key: \(window.isKeyWindow)")
        }
        for click in 1...count {
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: target.windowNumber, context: nil, eventNumber: 0, clickCount: click,
                                   pressure: type == .leftMouseDown ? 1 : 0)
            }
            guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { continue }
            // The press and the release go through the queue as a real click does: views read it as the current event, and
            // SwiftUI misses a press sent while it updates. In the background, where HQ is never active, a table gets the press
            // directly: it takes no queued one in an inactive app.
            if !NSApp.isActive, let hit = hitView(point, in: target), hit.acceptsFirstMouse(for: down),
                      let table = sequence(first: hit, next: \.superview).first(where: { $0 is NSTableView }) {
                NSApp.postEvent(up, atStart: false)
                table.mouseDown(with: down)
            } else {
                NSApp.postEvent(down, atStart: false)
                NSApp.postEvent(up, atStart: false)
            }
            await drain()
        }
        await settle(0.3)
    }

    /// A right-click, as the window gets it.
    func rightClick(_ point: @autoclosure () async -> NSPoint?, line: Int = #line, file: String = #fileID) async {
        guard let found = await appearing(point) else { return UITest.record("a click at \(file):\(line) finds what it clicks", false, "no anchor or point") }
        let point = await steady(found, point)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                               pressure: type == .rightMouseDown ? 1 : 0)
        }
        guard let down = event(.rightMouseDown), let up = event(.rightMouseUp) else { return }
        NSApp.postEvent(down, atStart: false)
        NSApp.postEvent(up, atStart: false)
        await settle(0.3)
    }

    /// `held`: a repeat, as a key held down sends.
    func key(_ key: Key, _ flags: NSEvent.ModifierFlags = [], held: Bool = false) async {
        let arrows: NSEvent.ModifierFlags = [.up, .down, .left, .right].contains(key) ? [.numericPad, .function] : []
        // Shift-Tab types the backtab character.
        let characters = key == .tab && flags.contains(.shift) ? String(UnicodeScalar(UInt8(0x19))) : key.characters
        await self.key(characters, flags.union(arrows), code: key.code, held: held)
    }

    func key(_ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16? = nil, held: Bool = false, settles: Bool = true) async {
        let codes: [String: UInt16] = ["\r": 36, " ": 49, "n": 45, "[": 33]
        let code = code ?? codes[characters] ?? 0
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            post(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: window.windowNumber, context: nil, characters: characters,
                                  charactersIgnoringModifiers: characters, isARepeat: held, keyCode: code))
        }
        await drain()
        if settles { await settle(0.05) }
    }

    func type(_ text: String) async {
        for character in text { await key(String(character), settles: false) }
        await settle(0.1)
    }

    /// Waits until HQ has handled every event posted so far: a marker posted after them comes out of the queue.
    func drain() async {
        Driver.posted += 1
        let mark = Driver.posted
        Driver.watchMarks()
        guard let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                             context: nil, subtype: Driver.markSubtype, data1: mark, data2: 0) else { return }
        NSApp.postEvent(event, atStart: false)
        let deadline = Date.now.addingTimeInterval(2)
        while Driver.handled < mark, Date.now < deadline { try? await Task.sleep(for: .milliseconds(2)) }
    }

    private static let markSubtype: Int16 = 7
    private static var posted = 0
    private static var handled = 0
    private static var markMonitor: Any?
    private static func watchMarks() {
        guard markMonitor == nil else { return }
        markMonitor = NSEvent.addLocalMonitorForEvents(matching: .applicationDefined) { event in
            if event.subtype.rawValue == markSubtype { handled = max(handled, event.data1); return nil }
            return event
        }
    }

    /// Go › Back: ⌘[ in the key window; a background run's window is never key, so its menus are
    /// off, and the modal's Back button stands in.
    func back() async {
        if window.isKeyWindow {
            await key("[", .command)
        } else {
            await click(anchor("modal-back"), inSheet: true)
        }
    }

    /// A click into a text view; a text view in a window that isn't key ignores it, so a background
    /// run gives it the keyboard directly.
    func focusText(_ point: @autoclosure () async -> NSPoint?, line: Int = #line, file: String = #fileID) async {
        guard let point = await appearing(point) else { return UITest.record("a click at \(file):\(line) finds what it clicks", false, "no anchor or point") }
        if window.isKeyWindow && NSApp.isActive {
            await click(point)
        } else if let text = hitView(point) as? NSTextView {
            window.makeFirstResponder(text)
            await settle()
        } else if let field = hitView(point) as? NSTextField {
            window.makeFirstResponder(field)
            await settle()
        }
    }

    private func post(_ event: NSEvent?) {
        if let event { NSApp.postEvent(event, atStart: false) }
    }

    /// A text field or text view is taking the keys.
    /// The view a click at `point` (window coordinates) lands on.
    /// The view under a point of `target` (the window by default): a click meant for a sheet tests the sheet, never the
    /// window under it.
    func hitView(_ point: NSPoint, in target: NSWindow? = nil) -> NSView? {
        (target ?? window).contentView?.superview?.hitTest(point)
    }

    /// The pointer the window shows at a point: AppKit sends the update to the view it hits, which passes it up its
    /// responder chain unless it sets one (T-453).
    func cursorShown(at point: NSPoint, in target: NSWindow? = nil) -> NSCursor? {
        guard let hit = hitView(point, in: target),
              let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: (target ?? window).windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return nil }
        NSCursor.arrow.set()
        hit.cursorUpdate(with: event)
        return NSCursor.current
    }

    /// True when the view under the anchor takes the click that activates the window.
    func takesFirstClick(_ point: NSPoint?) -> Bool {
        guard let point, let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                        clickCount: 1, pressure: 1) else { return false }
        return hitView(point)?.acceptsFirstMouse(for: event) ?? false
    }

    /// AppKit tables take synthetic clicks only in the active app.
    var canClickTables: Bool { NSApp.isActive }

    var isTyping: Bool { window.firstResponder is NSText }
    var responder: String { window.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "none" }
}

extension View {
    /// Where the UI test clicks: the view's frame, recorded only in a --uitest run.
    func uiTestAnchor(_ name: String) -> some View {
        modifier(UITestAnchor(name: name))
    }

    /// Where the anchors inside record their frames, in a --uitest run: one view for a root AppKit hosts or a scroll view's content.
    func uiTestAnchors() -> some View {
        modifier(UITestAnchors())
    }
}

private struct UITestAnchor: ViewModifier {
    let name: String

    func body(content: Content) -> some View {
        if UITest.requested {
            content.modifier(SpotAnchor(name: name))
        } else {
            content
        }
    }
}

private struct UITestAnchors: ViewModifier {
    func body(content: Content) -> some View {
        if UITest.requested {
            content.modifier(AnchorGroup.Root())
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    @Entry var anchorGroup: AnchorGroup?
}

/// An anchor in a group records its frame there; one the group doesn't reach (a popover, a row's own
/// hosting view) has a probe of its own.
private struct SpotAnchor: ViewModifier {
    let name: String
    @Environment(\.anchorGroup) private var group
    @State private var token = AnchorGroup.Token()
    @State private var stray = false

    func body(content: Content) -> some View {
        if let group, !stray {
            let space = group.space
            content
                .onGeometryChange(for: AnchorGroup.Spot?.self) { proxy in
                    proxy.bounds(of: .named(space)) == nil ? nil : AnchorGroup.Spot(name: name, frame: proxy.frame(in: .named(space)))
                } action: { spot in
                    if let spot { group.put(token, spot) } else { group.drop(token); stray = true }
                }
                // Shown again where it was (a ViewThatFits' other line, back), it reports no new geometry: its last spot.
                .onAppear { if let spot = token.last { group.put(token, spot) } }
                .onDisappear { group.drop(token) }
        } else {
            content.background(AnchorView(name: name))
        }
    }
}

/// The frames of the anchors under a root or a scroll view's content, kept with one AppKit view for them all: a check
/// that looks one up gets a view placed at its frame, made then.
final class AnchorGroup {
    /// An anchor's key in its group, with the spot it last reported.
    final class Token {
        fileprivate(set) var last: Spot?
    }

    nonisolated struct Spot: Equatable, Sendable {
        let name: String
        let frame: CGRect
    }

    private static var made = 0
    let space: Int
    fileprivate weak var host: NSView?
    private var spots: [ObjectIdentifier: Spot] = [:]
    private var views: [ObjectIdentifier: NSView] = [:]

    init() {
        Self.made += 1
        space = Self.made
    }

    func put(_ token: Token, _ spot: Spot) {
        let key = ObjectIdentifier(token)
        if let old = spots[key], old.name != spot.name { UITest.unregister(old.name, token) }
        spots[key] = spot
        token.last = spot
        views[key]?.frame = spot.frame
        UITest.register(spot.name, self, token)
    }

    func drop(_ token: Token) {
        let key = ObjectIdentifier(token)
        guard let spot = spots.removeValue(forKey: key) else { return }
        views.removeValue(forKey: key)?.removeFromSuperview()
        UITest.unregister(spot.name, token)
    }

    func holds(_ token: Token) -> Bool { spots[ObjectIdentifier(token)] != nil }

    /// A view at the spot's frame, in the host's window.
    func view(_ token: Token) -> NSView? {
        let key = ObjectIdentifier(token)
        guard let spot = spots[key], let host else { return nil }
        let view = views[key] ?? Probe()
        if view.superview !== host { host.addSubview(view) }
        view.frame = spot.frame
        views[key] = view
        return view
    }

    fileprivate struct Root: ViewModifier {
        @State private var group = AnchorGroup()

        func body(content: Content) -> some View {
            content
                .environment(\.anchorGroup, group)
                .coordinateSpace(.named(group.space))
                .background(Host(group: group))
        }
    }

    private struct Host: NSViewRepresentable {
        let group: AnchorGroup

        func makeNSView(context: Context) -> Probe {
            let view = Probe()
            group.host = view
            return view
        }

        func updateNSView(_ view: Probe, context: Context) { group.host = view }
    }

    /// Flipped as SwiftUI's frames are, and never hit.
    final class Probe: NSView {
        nonisolated override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// An AppKit view behind the anchored one, measured when the test clicks: it works in rows that
/// an AppKit table hosts, and after scrolling.
private struct AnchorView: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
        // A row reused for another item: its probe answers only to the new name.
        if view.name != name { UITest.unregister(view.name, view) }
        view.name = name
        UITest.register(name, view)
    }

    /// The anchors under `view` that made an AppKit view of their own: none under a group.
    static func own(in view: NSView) -> [String] {
        view.subviews.flatMap { ($0 as? Probe).map { [$0.name] } ?? own(in: $0) }
    }

    final class Probe: NSView {
        var name = ""
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { UITest.register(name, self) }
        }
    }
}

/// An anchor in the registry: a probe of its own, or a spot in a group.
struct WeakView {
    private weak var probe: NSView?
    private weak var group: AnchorGroup?
    private weak var token: AnchorGroup.Token?

    init(view: NSView) { probe = view }
    init(group: AnchorGroup, token: AnchorGroup.Token) {
        self.group = group
        self.token = token
    }

    /// The anchored view: its probe, or one its group places at the spot.
    var view: NSView? {
        if let probe { return probe }
        guard let token else { return nil }
        return group?.view(token)
    }

    var isGone: Bool {
        if probe != nil { return false }
        guard let token, let group else { return true }
        return !group.holds(token)
    }

    func `is`(_ other: AnyObject) -> Bool { probe === other || token === other }
}
