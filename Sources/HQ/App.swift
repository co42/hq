import AppKit
import SwiftUI
import ServiceManagement

// HQ
//   HQ                       the app
//   hq <command>             the CLI (Agent/), talking to the running app
//   APP_STORE=<file> HQ      use another store and socket (tests, experiments)
//   APP_SNAPSHOT=<dir> HQ    save PNGs of every screen in light and dark, at 1504 and 756 pt wide, then quit
//   APP_SEED=1 HQ            fill a /tmp store with sample data (tools/snap.sh)
//   APP_KIT_GALLERY=1 HQ     show the parts gallery instead of the app
//   HQ --selftest            run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_GRID=1 HQ            draw the 8 pt grid and the layout probes over the window
//   APP_DEBUG_TOOLBAR=1      with APP_SNAPSHOT: print which toolbar items show and which went to the overflow menu

struct HQApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var menu = MenuState.shared

    var body: some Scene {
        Window("HQ", id: "main") {
            RootView()
            .environment(delegate.model)
            .overlay { if GridOverlay.enabled { GridOverlay() } }
            .frame(minWidth: Metric.windowMin.width, minHeight: Metric.windowMin.height)
            .noInitialFocus()
            .background(WindowAccessor { delegate.adopt($0) })
        }
        .defaultWindowPlacement { _, context in
            // First launch: the right half of the main display, full height.
            let screen = context.defaultDisplay.visibleRect
            return WindowPlacement(x: screen.midX, y: screen.minY, width: screen.width / 2, height: screen.height)
        }
        .windowToolbarStyle(.unified)
        .commands {
            HQCommands(model: delegate.model, menu: menu) { delegate.toggleQuickOpen() }
        }

        Settings {
            SettingsView()
                .environment(delegate.model)
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    /// SwiftUI owns NSApp.delegate, so reach this one here.
    private(set) static weak var shared: AppDelegate?
    private weak var mainWindow: NSWindow?
    private var madeQuickOpen: QuickOpenPanel?
    private var quickOpen: QuickOpenPanel {
        if let madeQuickOpen { return madeQuickOpen }
        let panel = QuickOpenPanel(model: model)
        madeQuickOpen = panel
        return panel
    }
    private var keyMonitor: Any?
    private var editorObserver: Any?

    /// The launch in launch.log: the build, and the app whose open event started it (the Dock, a banner, a login item…).
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !Store.isOverridden else { return }
        let sender = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        AppLog.write("launched \(Bundle.main.bundlePath) \(version), opened by \(sender.map(Main.process) ?? "no open event"), parent \(Main.process(getppid()))",
                     to: "launch.log")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchLog.mark("launched")
        Self.shared = self
        SessionFace.doubleClick = { [weak model] id in model?.openFace(id) }
        SessionFace.click = { [weak model] id, view in if let menu = model?.faceMenu(id) { FaceMenu.showUnder(view, menu, id) } }
        // The socket lives with the app, not the window: hooks reach HQ even while its window is closed.
        AgentRouter.model = model
        // A second HQ never takes the socket of one that answers on it: it leaves.
        guard AgentSocket.listen(prepare: AgentPrepare.run, handle: { AgentRouter.handle($0) }) else {
            AppLog.write("quit: another HQ answers on its socket", to: "launch.log")
            AppLog.flush()
            return NSApp.terminate(nil)
        }
        HangWatch.shared.start()
        // What sessions did while HQ was off; again a moment later for a hook that just missed the socket, by when the
        // prompts the last HQ held are back.
        model.replayPendingHooks()
        Task { [weak model] in
            try? await Task.sleep(for: .seconds(3))
            model?.replayPendingHooks()
            model?.awaitsHandOver = false
        }
        // The plugin, Ghostty access and the vault: the setup sheet until all three are ready.
        if !Store.isOverridden {
            model.checkSetup(showSheet: true)
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.model.checkSetup()
                    // The user came to HQ: who waits holds still (T-893).
                    self?.model.lookedAtWaits()
                }
            }
            MenuBarIcon.shared.show(menu: NSHostingMenu(rootView: MenuBarMenu().environment(model)))
            // HQ opens at login, once set; Settings › General turns it off for good.
            if !Prefs.defaults.bool(forKey: "login.registered") {
                Prefs.defaults.set(true, forKey: "login.registered")
                if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
            }
        }
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(Store.background ? .accessory : .regular)
        openTestWindowIfMissing()
        UITest.runIfRequested(model: model)
        if Store.background {
            Store.keepInBackground()
        } else {
            NSApp.activate()
        }
        model.syncMenu()
        editorObserver = NotificationCenter.default.addObserver(forName: .editorKeyboard, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.syncMenu() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let event = self?.handleKey(event) else { return nil }
            return Store.background ? Self.viewsFirst(event) : event
        }
    }

    /// The keys HQ takes before the views and the menu bar see them: nil for one it took.
    private func handleKey(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        // ⌃⌘A is Task › Archive or Unarchive, never Go › Archive (⇧⌘A), which AppKit falls to while the item is off.
        // The outline's rows and titles take it themselves.
        if flags == [.command, .control], key == "a" {
            if model.outlineKeyboard != .none, model.modal == nil { return event }
            model.archiveFromKeys()
            return nil
        }
        // A web page's find bar: ⌘G and ⇧⌘G, whatever state the menus were built in; Escape closes it, never the sheet,
        // the page or its field having the keyboard (T-876).
        if let find = model.pageFind, find.shown, let sheet = find.window,
           event.window === sheet || event.window === sheet.sheetParent {
            if key == "g", flags == .command || flags == [.command, .shift] {
                if flags.contains(.shift) { find.previous() } else { find.next() }
                return nil
            }
            if event.keyCode == 53, flags.isEmpty {
                find.close()
                return nil
            }
        }
        // A role's name or line, a session's name, an inline field's (a new project, a tag, a blocked reason): Escape drops the
        // edit before its field ends editing, which would keep it (T-535, T-912).
        if event.keyCode == 53, flags.isEmpty {
            if model.escapeDrops != nil {
                model.escapeDrops = nil
                return nil
            }
            if model.modal == .roles, let edit = model.roleEdit, edit.field != .text {
                model.escapeRoleEdit()
                return nil
            }
            if let id = model.renamingSession, model.modal == .session(id) {
                model.renamingSession = nil
                return nil
            }
        }
        // In a sheet, the AppKit view that ends its own edit on Escape takes it before SwiftUI's shortcuts, the header's Close (T-889).
        if event.keyCode == 53, flags.isEmpty, let window = event.window, let sheet = window.attachedSheet ?? (window.sheetParent != nil ? window : nil),
           let responder = sheet.firstResponder, ModalHost.takesEscape(responder) {
            responder.keyDown(with: event)
            return nil
        }
        // A question HQ holds, in its session's window: its keys, as the terminal's dialog takes them (T-976).
        if let keys = model.answerKeys, keys.takes(event, modal: model.modal) { return nil }
        guard flags == .command else { return event }
        // ⌘B, ⌘I and ⌘K mark a markdown editor's selection before the menus and the views see them (T-513).
        if let editor = model.keyboardEditor(), editor.format(key) { return nil }
        // An expanded diagram's zoom, whatever state the menus were built in (T-490).
        if model.diagramShown {
            let zoom = model.diagramZoom
            switch key {
            case "+", "=": zoom.step(1); return nil
            case "-": zoom.step(-1); return nil
            case "9": zoom.fit(); return nil
            default: break
            }
        }
        switch key {
        case "p": toggleQuickOpen()
        case "=": model.zoom(by: 1)
        default: return event
        }
        return nil
    }

    /// A background copy has no key window, so AppKit would offer a key to the menu bar before the window's views, whose
    /// items keep keys SwiftUI hasn't taken off yet: the views first, as in an active app (T-866).
    private static func viewsFirst(_ event: NSEvent) -> NSEvent? {
        guard NSApp.keyWindow == nil, let window = event.window else { return event }
        return (window.attachedSheet ?? window).performKeyEquivalent(with: event) ? nil : event
    }

    /// Beside a running HQ, SwiftUI doesn't open a test run's window at launch: Window › HQ does,
    /// so snapshots and tests run while the user's HQ stays open.
    private func openTestWindowIfMissing() {
        guard Store.isOverridden else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard model.window == nil else { return }
            let items = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] } ?? []
            if let item = items.first(where: { $0.title == "HQ" && $0.action != nil }), let action = item.action {
                NSApp.sendAction(action, to: item.target, from: item)
            }
        }
    }

    /// HQ stays alive when its window closes: the hook socket keeps listening.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Quit and Restart HQ write what an editor holds and what the last second changed first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.saveForQuit()
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        model.bringForward()
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let newTask = NSMenuItem(title: "New Task…", action: #selector(dockNewTask), keyEquivalent: "")
        newTask.target = self
        menu.addItem(newTask)
        let reminder = NSMenuItem(title: "New Reminder…", action: #selector(dockNewReminder), keyEquivalent: "")
        reminder.target = self
        menu.addItem(reminder)
        let reminders = NSMenuItem(title: "Reminders", action: #selector(dockReminders), keyEquivalent: "")
        reminders.target = self
        menu.addItem(reminders)
        return menu
    }

    @objc private func dockNewTask() {
        model.bringForward()
        model.beginTask(.todo)
    }

    @objc private func dockNewReminder() {
        model.bringForward()
        model.beginReminder()
    }

    @objc private func dockReminders() {
        model.showReminders()
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        model.settleActivity()
        model.saveSessionsNow()
        model.waitForSessionSave()
        model.flushNoteWrites()
        if !Store.isOverridden, let mainWindow { WindowFrame.save(mainWindow) }
        Prefs.forget()
        AppLog.flush()
        if SelfTest.requested || UITest.requested { exit(SelfTest.exitCode) }
    }

    func toggleQuickOpen() {
        quickOpen.toggle(over: mainWindow)
    }

    var quickOpenPanel: QuickOpenPanel { quickOpen }

    /// No panel yet, as at launch: the next ⌘K makes it. For the UI test.
    func freshQuickOpen() {
        madeQuickOpen?.dismiss()
        madeQuickOpen = nil
    }

    /// Hide the main window instead of closing it: closing and reopening a SwiftUI Window crashes AppKit on macOS 26.
    func adopt(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        LaunchLog.mark("window")
        model.window = window
        PerfOpen.start(model)
        window.delegate = self
        if Store.isOverridden {
            Store.moveToTestScreen(window)
        } else {
            WindowFrame.restore(window)
        }
    }

    func windowDidMove(_ notification: Notification) { keepFrame(notification) }
    func windowDidEndLiveResize(_ notification: Notification) { keepFrame(notification) }

    /// Where the user puts the window is where it reopens (T-373); test runs keep their own place.
    private func keepFrame(_ notification: Notification) {
        guard !Store.isOverridden, let window = notification.object as? NSWindow, window === mainWindow else { return }
        WindowFrame.save(window)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}

/// Hands the hosting NSWindow to a closure once the view is in it.
struct WindowAccessor: NSViewRepresentable {
    let found: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = Probe()
        view.found = found
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        var found: ((NSWindow) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { DispatchQueue.main.async { self.found?(window) } }
        }
    }
}

/// Where HQ keeps its data: ~/Library/Application Support/HQ/. APP_STORE moves it (tests, snapshots).
/// HQ's preferences. A test, snapshot or preview run keeps its own, emptied at launch: it never reads or writes the
/// user's, nor another run's. HQ_PREFS=copy starts it from a copy of the user's (tools/preview.sh).
enum Prefs {
    static let defaults: UserDefaults = {
        guard Store.isOverridden else { return .standard }
        let suite = suiteName
        guard let defaults = UserDefaults(suiteName: suite) else { return .standard }
        defaults.removePersistentDomain(forName: suite)
        if ProcessInfo.processInfo.environment["HQ_PREFS"] == "copy", let user = UserDefaults.standard.persistentDomain(forName: "io.github.co42.hq") {
            defaults.setPersistentDomain(user, forName: suite)
        }
        return defaults
    }()

    /// Removes a test run's preferences file as it quits.
    static func forget() {
        guard Store.isOverridden else { return }
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(atPath: suiteName + ".plist")
    }

    /// A test run's preferences file, beside its store in /tmp: none lands in ~/Library/Preferences.
    private static var suiteName: String { Store.url.deletingPathExtension().path + "-prefs" }
}

enum Store {
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    /// Test runs stay behind the user's windows, never take focus and have no Dock icon, unless HQ_FOREGROUND=1.
    static var background: Bool {
        isOverridden && ProcessInfo.processInfo.environment["HQ_FOREGROUND"] != "1"
    }

    /// How often a background run was activated anyway; each time it handed the focus straight back.
    static var stolenFocus = 0
    /// When each of those activations came: the UI test group that ran, the key window, the event.
    static var stolenFocusWhen: [String] = []

    /// Where test runs put their window: the user's second screen when there is one, else nil. HQ_ONE_SCREEN=1 acts as one screen.
    static var testScreen: NSScreen? {
        ProcessInfo.processInfo.environment["HQ_ONE_SCREEN"] == "1" ? nil : NSScreen.screens.dropFirst().first
    }

    /// A test run's window moves to the second screen when there is one, at its right edge, narrowed to fit it.
    static func moveToTestScreen(_ window: NSWindow) {
        guard let screen = testScreen?.visibleFrame else { return }
        let width = min(window.frame.width, screen.width)
        let height = min(window.frame.height, screen.height)
        window.setFrame(NSRect(x: screen.maxX - width, y: screen.maxY - height, width: width, height: height), display: false)
    }

    /// Windows go behind everyone else's as they appear and let clicks through, and an activation is undone at once.
    static func keepInBackground() {
        // The user's clicks go through a test window to their own, wherever it shows; the tests' events are posted in-process.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                for window in NSApp.windows where !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
            }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                stolenFocus += 1
                stolenFocusWhen.append("during \(UITest.group ?? "launch"), key \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "none"), event \(NSApp.currentEvent.map { "\($0.type)" } ?? "none")")
                NSApp.hide(nil)
                NSApp.unhideWithoutActivation()
                for window in NSApp.windows where window.isVisible { window.orderBack(nil) }
            }
        }
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { window?.orderBack(nil) }
        }
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return directory.appending(path: "HQ.store")
    }

    /// Where HQ keeps its files: Application Support, or beside a test store in /tmp.
    static var directory: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            let dir = URL(fileURLWithPath: path + ".d", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let dir = URL.applicationSupportDirectory.appending(path: "HQ", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The tasks' backup before the vault migration.
    static var backups: URL { directory.appending(path: "Backups", directoryHint: .isDirectory) }

    /// The one-list move's plan while it runs (v16, T-471): a quit mid-run finishes it at the next launch.
    static var oneListJournal: URL { directory.appending(path: "onelist-plan.json") }

    /// A file HQ can't read, renamed beside itself (`notifications.unreadable-20261111-0930.json`) so nothing writes
    /// over it; with its SQLite companions for the store. Nil when it couldn't be moved.
    static func moveAside(_ url: URL) -> URL? {
        let stamp = Date.now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
                                                 timeZone: .current, calendar: .current))
        let ext = url.pathExtension
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp)").appendingPathExtension(ext)
        guard (try? FileManager.default.moveItem(at: url, to: aside)) != nil else { return nil }
        for suffix in ["-shm", "-wal"] {
            try? FileManager.default.moveItem(atPath: url.path + suffix, toPath: aside.path + suffix)
        }
        AppLog.write("moved \(url.lastPathComponent) aside to \(aside.lastPathComponent): HQ couldn't read it", to: "store.log")
        return aside
    }
}

/// The main window's root: the app, or the parts gallery. Starts the socket, seed data, self-test and snapshots.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if KitGallery.enabled {
                KitGallery()
            } else {
                CockpitView()
            }
        }
        .task {
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }
}
