import AppKit
import HQKit
import IOKit.pwr_mgt
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
@testable import HQCore

/// Screenshot mode for agents and review.
///   APP_STORE=/tmp/HQ-test.store APP_SEED=1 APP_SNAPSHOT=/tmp/HQ-shots HQ
/// writes <page>-<width>-<mode>.png for every page at 1504 and 756 pt wide (the two
/// half screens), settings-<tab>-<mode>.png, and a -layout.json next to each, then quits.
/// APP_SNAPSHOT_PAGES=sessions,tasks limits the pages; add "settings" for Settings.
/// APP_KIT_GALLERY=1 captures gallery-<mode>.png instead.
enum Snapshot {
    /// Pages are being captured: the clock stays on the seed's.
    static var running: Bool { TestRun.snapshotting }
    /// The two half-screen sizes HQ is designed for (DESIGN.md §3).
    static let sizes: [CGSize] = [CGSize(width: 1504, height: 1662), CGSize(width: 756, height: 950)] // grid: ok real half-screen sizes
        .filter { size in widths.map { $0.contains(Int(size.width)) } ?? true } + (widths ?? []).filter { $0 != 1504 && $0 != 756 }.map { CGSize(width: $0, height: 950) } // grid: ok the 756 snapshot's height
    /// APP_SNAPSHOT_WIDTHS=1200,756: other widths, such as the user's own half screen.
    private static var widths: [Int]? {
        ProcessInfo.processInfo.environment["APP_SNAPSHOT_WIDTHS"].map { $0.split(separator: ",").compactMap { Int($0) } }
    }

    struct Page {
        enum Capture { case window, sheet, quickOpen, popover }
        let name: String
        var capture = Capture.window
        /// Set after the reset, before `configure`.
        var zoom: CGFloat?
        /// Set after the reset, before `configure`: the theme it draws in.
        var theme: Look.Theme?
        /// What the page adds to the seed after `reset`.
        var configure: (AppModel) async -> Void = { _ in }
    }

    /// The seed's clock, the same for every page of a run.
    static let seeded = Date.now

    /// A 14-day error table, 84 rows of ten columns, one note long enough to wrap: an expanded table's page (T-490).
    static let wideTable: String = {
        let regions = ["us-east-1", "eu-west-1", "ap-south-1"], buckets = ["blobs-01", "blobs-02"]
        var lines = ["| Region | Bucket | Day | Requests | 5xx | 503 on complete | Retries | Retry share | p95 complete | Notes |",
                     "|---|---|---|--:|--:|--:|--:|--:|--:|---|"]
        for day in 1...14 {
            for (index, (region, bucket)) in regions.flatMap({ region in buckets.map { (region, $0) } }).enumerated() {
                let requests = 12_000 + (day * 431 + index * 977) % 9_000
                let errors = 8 + (day * 7 + index * 13) % 40
                let note = day == 9 && index == 2 ? "Complete timed out behind a slow S3 shard; the budget held and the client saw one 503" : ""
                lines.append("| \(region) | \(bucket) | Nov \(day) | \(requests.formatted()) | \(errors) | \(errors / 3) | \(errors / 2) | "
                             + "\(String(format: "%.2f", Double(errors / 2) / Double(requests) * 100))% | \(900 + errors * 9) ms | \(note) |")
            }
        }
        return lines.joined(separator: "\n")
    }()

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Each line reaches the log at once: the watchdog judges a pass by it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        // APP_SNAPSHOT_THEME=synthwave: every page and Settings in that theme, to look at a change there.
        let forcedTheme = env["APP_SNAPSHOT_THEME"].flatMap(Look.Theme.init(rawValue:))
        // APP_SNAPSHOT_PART=2/3: every third page from the second, for passes side by side.
        let part: [Int] = (env["APP_SNAPSHOT_PART"] ?? "1/1").split(separator: "/").compactMap { Int($0) }
        let (first, every) = part.count == 2 && part[1] > 0 ? (part[0] - 1, part[1]) : (0, 1)
        TestRun.snapshotting = true
        Task {
            // A sleeping display gives a capture nothing.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            keepScreenAwake("Snapshots")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            await until(5) { mainWindow != nil }
            await ready()
            guard let main = mainWindow else {
                print("SNAPSHOT no window")
                NSApp.terminate(nil)
                return
            }

            if KitGallery.enabled {
                resize(main, to: CGSize(width: 1504, height: 1662)) // grid: ok real half-screen size
                let name = ["faces", "people", "animals", "props"].contains(KitGallery.mode ?? "") ? KitGallery.mode ?? "gallery" : "gallery"
                // A face gallery in each theme: faces-synthwave-dark.png beside faces-dark.png.
                let themes: [Look.Theme] = name == "gallery" ? [forcedTheme ?? .slate] : Look.Theme.allCases
                // The props gallery a page at a time: props-1-dark.png, props-2-dark.png…
                let sheets = name == "props" ? PropGallery.pages : 1
                for theme in themes {
                    Look.shared.theme = theme
                    for mode in ["light", "dark"] {
                        await appearance(mode, in: main)
                        for page in 0..<sheets {
                            PropGallery.page.index = page
                            await ready()
                            await holdRepeating()
                            let path = "\(dir)/\(name)\(sheets > 1 ? "-\(page + 1)" : "")\(theme == .slate ? "" : "-\(theme.rawValue)")-\(mode).png"
                            pages.append(path)
                            await capture(main, to: path)
                        }
                    }
                }
                Look.shared.theme = .slate
                await finish(dir)
                return
            }

            await settleLaunch(main, model)

            let modes = env["APP_SNAPSHOT_MODES"].map { $0.split(separator: ",").map(String.init) } ?? ["light", "dark"]
            for size in sizes {
                resize(main, to: size)
                for mode in modes {
                    await appearance(mode, in: main)
                    let chosen = pages(model).enumerated().filter { $0.offset % every == first && only?.contains($0.element.name) ?? true }.map(\.element)
                    let (run, leadIn) = span(chosen, env["APP_SNAPSHOT_SPAN"])
                    for (offset, page) in run.enumerated() {
                        // A page that showed the sidebar in a narrow window grew it: back to this size.
                        if main.frame.width != size.width { resize(main, to: size) }
                        // A page that zoomed made the page and its search field again: back to 1, settled before the next page's state.
                        if model.settings.zoom != 1 { model.settings.zoom = 1; await ready() }
                        let gone = goneShown
                        let path = "\(dir)/\(page.name)-\(Int(size.width))-\(mode).png"
                        // The lead-in is judged in the span before, where it follows its own page.
                        if !(leadIn && offset == 0) { pages.append(path) }
                        making = path
                        reset(model)
                        if let zoom = page.zoom { model.settings.zoom = zoom }
                        if let theme = page.theme ?? forcedTheme { Look.shared.theme = theme }
                        await page.configure(model)
                        making = nil
                        if page.capture == .sheet { await until { main.attachedSheet != nil } }
                        await ready()
                        await holdRepeating()
                        if page.capture == .sheet, main.attachedSheet == nil { fail("its sheet never opened", at: path) }
                        if goneShown != gone { fail("its sheet shows This Item Is Gone", at: path) }
                        if main.frame.width < size.width {
                            fail("its window is \(Int(main.frame.width)) pt wide, not \(Int(size.width)): it drew before its size held", at: path)
                        }
                        // WebKit draws nothing while the screen is locked or hidden: snap.sh ends with one WARN naming these.
                        if screenHidden, showsWeb(main) { print("SNAPSHOT BLANK \(path): the screen is locked or hidden, its web page drew nothing") }
                        switch page.capture {
                        case .window:
                            if env["APP_DEBUG_TOOLBAR"] == "1" { debugToolbar(main, "\(page.name) \(Int(size.width))") }
                            await capture(main, to: path)
                        case .sheet, .quickOpen, .popover: await captureRegion(of: main, to: path)
                        }
                        if page.capture == .quickOpen { AppDelegate.shared?.quickOpenPanel.dismiss() }
                        if page.capture == .popover { model.projectsOpen = false; model.remindersShown = false }
                        if page.capture == .sheet {
                            model.showSetup = false
                            model.closeModal()
                            await until { main.attachedSheet == nil }
                        }
                        // Reset, then held still: what the page still leaves, such as an edit's late scroll or a fold, fails it (T-1043).
                        TestReset.page(model, main)
                        await ready()
                        for leak in TestReset.leaks(model, main) { fail("\(path): its reset leaves \(leak)") }
                    }
                }
            }

            // APP_SNAPSHOT_SETTINGS=0: a pass that leaves Settings to another. Settings in this pass's modes.
            if only == nil && env["APP_SNAPSHOT_SETTINGS"] != "0" || only?.contains("settings") == true {
                if let forcedTheme { Look.shared.theme = forcedTheme }
                openSettings()
                await until { settingsWindow(besides: main) != nil }
                for mode in modes {
                    await appearance(mode, in: main)
                    for tab in SettingsTab.allCases {
                        model.settings.settingsTab = tab
                        await ready()
                        let path = "\(dir)/settings-\(tab.rawValue)-\(mode).png"
                        pages.append(path)
                        if let settings = settingsWindow(besides: main) { await capture(settings, to: path) } else { fail("no Settings window", at: path) }
                    }
                }
            }
            await finish(dir)
        }
    }

    /// APP_SNAPSHOT_SPAN=2/2: the second of two runs of pages in a row, from the first run's last page (its lead-in), so each page follows its own.
    private static func span(_ pages: [Page], _ spec: String?) -> (pages: ArraySlice<Page>, leadIn: Bool) {
        let n = (spec ?? "1/1").split(separator: "/").compactMap { Int($0) }
        guard n.count == 2, n[1] > 1, (1...n[1]).contains(n[0]) else { return (pages[...], false) }
        let size = (pages.count + n[1] - 1) / n[1], start = min((n[0] - 1) * size, pages.count), from = max(start - 1, 0)
        return (pages[from..<min(start + size, pages.count)], from < start)
    }

    /// APP_DEBUG_TOOLBAR=1: which toolbar items show, and which went to the overflow menu.
    private static func debugToolbar(_ window: NSWindow, _ name: String) {
        guard let toolbar = window.toolbar else { return }
        let visible = Set((toolbar.visibleItems ?? []).map(\.itemIdentifier))
        let items = toolbar.items.map { item in
            "\(item.itemIdentifier.rawValue) \(item.label)\(visible.contains(item.itemIdentifier) ? "" : " [hidden]")"
        }
        FileHandle.standardError.write(Data("TOOLBAR \(name): \(items.joined(separator: " | "))\n".utf8))
        // What's really drawn: every button in the title bar, left to right.
        func buttons(_ view: NSView) -> [NSView] {
            let name = String(describing: Swift.type(of: view))
            return (name.contains("ItemViewer") || name.contains("Overflow") || view is NSButton ? [view] : []) + view.subviews.flatMap(buttons)
        }
        let frame = window.contentView?.superview
        let drawn = frame.map(buttons)?.filter { !$0.isHiddenOrHasHiddenAncestor && $0.frame.height < 60 }
            .map { ($0.convert($0.bounds, to: nil).minX, "\(Swift.type(of: $0)) \($0.accessibilityLabel() ?? $0.accessibilityIdentifier())") }
            .sorted { $0.0 < $1.0 }
            .map { "\(Int($0.0)): \($0.1)" } ?? []
        FileHandle.standardError.write(Data("DRAWN \(name): \(drawn.joined(separator: " | "))\n".utf8))
    }

    static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.canBecomeMain && !$0.isSheet && !($0 is NSPanel) }
    }

    /// Pages that showed This Item Is Gone: a page that names an item the seed doesn't have.
    static var goneShown: Int { TestRun.goneShown }
    private static var failures = 0

    /// A page that isn't what it says, by its PNG: the run ends with exit code 1.
    static func fail(_ why: String, at path: String? = nil) {
        failures += 1
        let page = path ?? making
        if let page { failed.insert(page) }
        print("SNAPSHOT FAIL " + (page.map { "\($0): \(why)" } ?? why))
        TestResults.check("snapshot " + (page.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "pass"), false, why)
    }

    /// What a page's setup looks up: nothing found fails the page by name, never a page drawn without it.
    static func need<Value>(_ value: Value?, _ what: String) -> Value? {
        if value == nil { fail("its setup found no \(what)") }
        return value
    }

    /// Every PNG the run set out to make, and those that failed: the others pass at the end.
    private static var pages: [String] = []
    private static var failed: Set<String> = []

    /// The PNG of the page being set up: a failure its own lookups find names it, as the gate's tally reads them.
    private static var making: String?

    /// Waits until a page is ready to capture: no diagram drawing, no web view loading, and every window held still.
    static func ready() async {
        await until(4) { MermaidRenderer.shared.drawing == 0 && !NSApp.windows.contains { $0.isVisible && webLoading($0.contentView) } }
        await Driver.holdStill(2, drawn: true)
    }

    /// Animations that repeat for ever (a card's breath at its peak, a face's sway, a spinner) held at one point, then drawn:
    /// a page draws the same every run.
    private static func holdRepeating() async {
        var held = false
        func hold(_ layer: CALayer) {
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key), animation.repeatCount == .infinity else { continue }
                let end = animation.beginTime + animation.duration
                guard layer.speed != 0 || layer.timeOffset != end else { continue }
                layer.speed = 0
                layer.timeOffset = end
                held = true
            }
            layer.sublayers?.forEach(hold)
        }
        for window in NSApp.windows where window.isVisible {
            if let layer = window.contentView?.superview?.layer ?? window.contentView?.layer { hold(layer) }
        }
        // Drawn again only when an animation was held: else the page is as ready() left it.
        if held { await Driver.holdStill(2, drawn: true) }
    }

    static func until(_ seconds: Double = 2, _ done: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(seconds)
        while !done(), Date.now < deadline { try? await Task.sleep(for: .milliseconds(16)) }
    }

    private static func webLoading(_ view: NSView?) -> Bool {
        guard let view else { return false }
        if let web = view as? WKWebView { return web.isLoading }
        return view.subviews.contains { webLoading($0) }
    }

    private static func settingsWindow(besides main: NSWindow) -> NSWindow? {
        NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.canBecomeKey && !($0 is NSPanel) }
    }

    private static func finish(_ dir: String) async {
        for (path, done) in writing where !(await done.value) { fail("its PNG couldn't be written", at: path) }
        for path in pages where !failed.contains(path) { TestResults.check("snapshot " + URL(fileURLWithPath: path).lastPathComponent, true) }
        print(failures == 0 ? "SNAPSHOT done \(dir)" : "SNAPSHOT FAIL \(failures) pages in \(dir)")
        TestResults.end("snap")
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        if failures > 0 { Prefs.forget(); exit(1) }
        NSApp.terminate(nil)
    }

    /// The app in that look, once SwiftUI has followed it into the window.
    private static func appearance(_ mode: String, in window: NSWindow) async {
        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
        await until { TestReset.otherLook(in: window) == nil }
    }

    /// Puts the window at the given size on the top right of the second screen when there is one, no taller than it.
    private static func resize(_ window: NSWindow, to size: CGSize) {
        let screen = (Store.testScreen ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let height = min(size.height, screen.height)
        resizing = true
        defer { resizing = false }
        window.setFrame(NSRect(x: screen.maxX - size.width, y: screen.maxY - height, width: size.width, height: height), display: true)
    }

    /// The window is being sized here: any other resize during a pass prints who made it.
    private static var resizing = false

    /// Before the first page: the launch's tasks drawn and its vault read when it has one, then a resize by anyone else printed with its caller,
    /// as a page drawn at another width shows it (T-1101).
    private static func settleLaunch(_ main: NSWindow, _ model: AppModel) async {
        let steps = ["window", "tasks"] + (model.vault == nil ? [] : ["vault", "loaded"])
        await until(10) { steps.allSatisfy { LaunchLog.times[$0] != nil } }
        let missing = steps.filter { LaunchLog.times[$0] == nil }
        if !missing.isEmpty { fail("the launch never settled: no \(missing.joined(separator: ", ")) in 10 s") }
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: main, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard !resizing else { return }
                let callers = Thread.callStackSymbols.drop { !$0.contains("setFrame") }.prefix(6).map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).joined(separator: " ") }
                print("SNAPSHOT RESIZED \(making ?? pages.last ?? "before the first page") to \(Int(main.frame.width))×\(Int(main.frame.height)) by \(callers.joined(separator: " < "))")
            }
        }
        await ready()
    }

}
