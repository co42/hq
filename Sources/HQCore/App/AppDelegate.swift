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
            .environment(\.openURL, World.links)
            .overlay { if GridOverlay.enabled { GridOverlay() } }
            .frame(minWidth: Metric.windowMin.width, minHeight: Metric.windowMin.height)
            .hqWindow()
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
                .environment(\.openURL, World.links)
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
        AppLog.write("launched \(Bundle.main.bundlePath) \(version), opened by \(sender.map(HQLaunch.process) ?? "no open event"), parent \(HQLaunch.process(getppid()))",
                     to: "launch.log")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchLog.mark("launched")
        Self.shared = self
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
        LaunchHooks.launched(model)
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
        if TestRun.selfTest || TestRun.uiTest { exit(LaunchHooks.exitCode()) }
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
        LaunchHooks.windowAdopted(model)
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
