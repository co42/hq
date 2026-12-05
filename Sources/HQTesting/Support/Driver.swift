import AppKit
import HQKit
import SwiftUI
@testable import HQCore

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

    /// How much longer a wait and a clock bound may take than alone: shards run side by side (UITEST_SLOWDOWN, 1 by default).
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
        var seen = Seen(drawn: drawn)
        var why: String?
        var still = 0
        while Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(8))
            let now = Seen(drawn: drawn)
            if let change = now.moving ?? now.change(from: seen) {
                still = 0
                why = change
            } else {
                still += 1
                if still >= 3 { return }
            }
            seen = now
        }
        Driver.settledAtMost += 1
        Driver.settledAtMostSeconds += seconds
        print(String(format: "  settle at its limit, %.2f s: ", seconds) + (why ?? "nothing seen moving"))
    }

    /// Every visible window and layer, where each is: a settle waits until it stays the same three frames, and names what moved last when it hits its limit (T-993).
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

    /// The one wait for a condition: what `find` gives once it gives something, at most `seconds` (stretched by the
    /// slowdown); with `stable`, once it gives the same twice in a row, as a sheet still sliding in moves what it finds (T-518).
    static func poll<T>(within seconds: Double = 2, stable: ((T, T) -> Bool)? = nil, _ find: () async -> T?) async -> T? {
        let deadline = Date.now.addingTimeInterval(seconds * Driver.slowdown)
        var last: T?
        while true {
            let value = await find()
            if let value, stable.map({ same in last.map { same($0, value) } ?? false }) ?? true { return value }
            if Date.now >= deadline { return value ?? last }
            last = value
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// Waits until `done` holds, at most `seconds`.
    func until(_ seconds: Double = 2, _ done: () -> Bool) async {
        _ = await Driver.poll(within: seconds) { done() ? true : nil }
    }

    /// What `find` gives once it gives something, at most `seconds`: under load a control still being laid out (a card's
    /// line that switched for its width) shows a moment later (T-993).
    func found<T>(within seconds: Double = 2, _ find: () async -> T?) async -> T? {
        await Driver.poll(within: seconds, find)
    }

    /// The text view with a window's keyboard, once it has it: a field takes it a moment after its window opens.
    func keyboardText(in window: () -> NSWindow?) async -> NSTextView? {
        await found { window()?.firstResponder as? NSTextView }
    }

    /// An anchor once it shows and stops moving: a sheet that just opened still slides in.
    func steadyAnchor(_ name: String, within seconds: Double = 2) async -> NSPoint? {
        await Driver.poll(within: seconds, stable: ==) { anchor(name) }
    }

    /// The middle of an anchored view, in its window's coordinates (the main window's or its sheet's).
    func anchor(_ name: String) -> NSPoint? {
        let probes = UITest.anchors[name, default: []].compactMap(\.view)
        guard let view = probes.last(where: { $0.window === window.attachedSheet && $0.window != nil }) ?? probes.last(where: { $0.window === window }) else {
            return nil
        }
        // Clear of the toolbar and the section bar that float over the page, as the page lays out after a scroll.
        view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
        (view.window ?? window).layoutIfNeeded()
        let frame = view.convert(view.bounds, to: nil)
        return NSPoint(x: frame.midX, y: frame.midY)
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
    /// A background run presses a button through `performClick` and hands a table `mouseDown`, not the user's path: the release's front run checks that.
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

    /// The mouse-up waits in the queue while the window handles the mouse-down, as AppKit's tracking loops (tables, outlines)
    /// expect. In the background a table gets `mouseDown` directly, not the user's path: the release's front run checks that.
    func click(_ point: @autoclosure () async -> NSPoint?, count: Int = 1, flags: NSEvent.ModifierFlags = [], inSheet: Bool = false, line: Int = #line, file: String = #fileID) async {
        // Where it aims once that holds still: a sheet sliding in, or a layout settling under load, moves it (T-518).
        guard let point = await Driver.poll(stable: ==, point) else {
            return UITest.record("a click at \(file):\(line) finds what it clicks", false, "no anchor or point")
        }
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

    /// `held`: a repeat, as a key held down sends.
    func key(_ key: Key, _ flags: NSEvent.ModifierFlags = [], held: Bool = false) async {
        let arrows: NSEvent.ModifierFlags = [.up, .down, .left, .right].contains(key) ? [.numericPad, .function] : []
        // Shift-Tab types the backtab character.
        let characters = key == .tab && flags.contains(.shift) ? String(UnicodeScalar(UInt8(0x19))) : key.characters
        await self.key(characters, flags.union(arrows), code: key.code, held: held)
    }

    /// macOS's virtual key codes (kVK_ANSI_* and the keys that type a character) on a US layout, shifted characters included.
    static let keyCodes: [String: UInt16] = {
        let keys: [(String, UInt16)] = [
            ("aA", 0), ("sS", 1), ("dD", 2), ("fF", 3), ("hH", 4), ("gG", 5), ("zZ", 6), ("xX", 7), ("cC", 8), ("vV", 9),
            ("bB", 11), ("qQ", 12), ("wW", 13), ("eE", 14), ("rR", 15), ("yY", 16), ("tT", 17), ("1!", 18), ("2@", 19), ("3#", 20),
            ("4$", 21), ("6^", 22), ("5%", 23), ("=+", 24), ("9(", 25), ("7&", 26), ("-_", 27), ("8*", 28), ("0)", 29), ("]}", 30),
            ("oO", 31), ("uU", 32), ("[{", 33), ("iI", 34), ("pP", 35), ("\r", 36), ("lL", 37), ("jJ", 38), ("'\"", 39), ("kK", 40),
            (";:", 41), ("\\|", 42), (",<", 43), ("/?", 44), ("nN", 45), ("mM", 46), (".>", 47), ("\t", 48), (" ", 49), ("`~", 50),
            ("\u{7f}", 51), ("\u{1b}", 53),
        ]
        return Dictionary(uniqueKeysWithValues: keys.flatMap { characters, code in characters.map { (String($0), code) } })
    }()

    func key(_ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16? = nil, held: Bool = false, settles: Bool = true) async {
        let code = code ?? Driver.keyCodes[characters] ?? 0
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
    /// Why a background run skips a click: it hands a click to a table alone, which may still drop it.
    static let outsideTables = "a background click reaches only a table, and this spot is outside any (HQ_FOREGROUND=1 runs it)"
    static let onTitle = "AppKit's table tracking selects no row for a synthetic click on a title in an inactive app (HQ_FOREGROUND=1 runs it)"

    var isTyping: Bool { window.firstResponder is NSText }
    var responder: String { window.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "none" }
}
