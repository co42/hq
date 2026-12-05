import AppKit
@testable import HQCore

/// The system's own mouse, through the window server, for what posted events never reach: the pointer that hover follows,
/// a toolbar popover's rows, AppKit's drag session. A front run only, with the test copy allowed to post mouse events.
@MainActor
struct RealMouse {
    /// The check it serves: what a SKIP names.
    let name: String

    /// Why real mouse events can't run now; nil when they can. Checked silently: posting untrusted makes macOS ask.
    static var blocked: String? {
        var reasons: [String] = []
        if !CGPreflightPostEventAccess() {
            let path = (Bundle.main.bundlePath as NSString).abbreviatingWithTildeInPath
            reasons.append("the test copy isn't allowed to post mouse events: System Settings › Privacy & Security › Device Control and Data Access, + then \(path), once")
        }
        if Store.background {
            reasons.append("a background run lets clicks through its window (HQ_FOREGROUND=1 runs it)")
        } else if !NSApp.isActive {
            reasons.append("HQ can't become the active app (is the screen locked?)")
        }
        return reasons.isEmpty ? nil : reasons.joined(separator: "; ")
    }

    /// The pointer to `point` (window coordinates), as a mouse moves it there. False, with a SKIP, when another window covers it.
    func move(to point: NSPoint, in window: NSWindow) async -> Bool {
        guard let to = onTop(point, in: window) else { return false }
        await Self.post([Step(.mouseMoved, to)])
        return true
    }

    /// A click at `point`, or a double-click: the pointer goes there first, as a hand does.
    func click(at point: NSPoint, in window: NSWindow, count: Int = 1) async -> Bool {
        guard let at = onTop(point, in: window) else { return false }
        var steps = [Step(.mouseMoved, at, pause: .milliseconds(60))]
        for click in 1...max(count, 1) {
            steps.append(Step(.leftMouseDown, at, clicks: click, pause: .milliseconds(40)))
            steps.append(Step(.leftMouseUp, at, clicks: click, pause: .milliseconds(60)))
        }
        await Self.post(steps)
        return true
    }

    /// Presses at `from`, moves to `to` at a steady pace, holds there and lets go: AppKit's drag session follows it.
    func drag(from: NSPoint, to: NSPoint, in window: NSWindow) async -> Bool {
        guard let start = onTop(from, in: window), let end = onTop(to, in: window) else { return false }
        var steps = [Step(.mouseMoved, start, pause: .milliseconds(60)), Step(.leftMouseDown, start, clicks: 1, pause: .milliseconds(120))]
        let distance = hypot(end.x - start.x, end.y - start.y)
        let count = max(Int(distance / 4), 8)
        for index in 1...count {
            let t = CGFloat(index) / CGFloat(count)
            steps.append(Step(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)))
        }
        // Held over the target: the outline proposes its drop on a move.
        steps.append(Step(.leftMouseDragged, CGPoint(x: end.x + 1, y: end.y), pause: .milliseconds(100)))
        steps.append(Step(.leftMouseDragged, end, pause: .milliseconds(200)))
        steps.append(Step(.leftMouseUp, end, clicks: 1, pause: .milliseconds(100)))
        await Self.post(steps)
        return true
    }

    /// The point in the window server's coordinates when `window` is what a click there hits; else nil, with a SKIP that
    /// says what covers it: real events land on whatever is under the point.
    private func onTop(_ point: NSPoint, in window: NSWindow) -> CGPoint? {
        let screen = window.convertPoint(toScreen: point)
        let top = NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0)
        guard top == window.windowNumber else {
            UITest.skip(name, because: "real events land on whatever is under the point, and at \(Int(screen.x)),\(Int(screen.y)) that is \(Self.owner(of: top)), not HQ's \(type(of: window))")
            return nil
        }
        return Self.global(screen)
    }

    /// Screen coordinates (origin at the bottom left of the main screen) in the window server's (top left).
    static func global(_ screen: NSPoint) -> CGPoint {
        CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
    }

    private static func owner(of number: Int) -> String {
        if let window = NSApp.window(withWindowNumber: number) { return "HQ's \(type(of: window))" }
        let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(number)) as? [[String: Any]])?.first
        return (info?[kCGWindowOwnerName as String] as? String).map { "\($0)'s window" } ?? "no window"
    }

    struct Step: Sendable {
        let type: CGEventType
        let point: CGPoint
        let clicks: Int
        let pause: Duration

        init(_ type: CGEventType, _ point: CGPoint, clicks: Int = 0, pause: Duration = .milliseconds(16)) {
            self.type = type
            self.point = point
            self.clicks = clicks
            self.pause = pause
        }
    }

    /// Posts at the HID tap off the main actor, each step after its pause: AppKit's tracking loops hold the main thread
    /// while they read them. The cursor typing hid shows first, as a hand on the mouse shows it: posted moves don't, and
    /// while it hides no window tracks the pointer.
    static func post(_ steps: [Step]) async {
        NSCursor.setHiddenUntilMouseMoves(false)
        await Task.detached {
            let source = CGEventSource(stateID: .hidSystemState)
            for step in steps {
                guard let event = CGEvent(mouseEventSource: source, mouseType: step.type, mouseCursorPosition: step.point, mouseButton: .left) else { continue }
                if step.clicks > 0 { event.setIntegerValueField(.mouseEventClickState, value: Int64(step.clicks)) }
                event.post(tap: .cghidEventTap) // lint: ok only once RealMouse.blocked found the grant, silently
                try? await Task.sleep(for: step.pause)
            }
        }.value
    }
}

extension Driver {
    /// Runs `body` with the real mouse and puts the pointer back where it was after; else SKIPs `name`, saying why.
    func withRealMouse(_ name: String, _ body: (RealMouse) async -> Void) async {
        if let reason = RealMouse.blocked { return UITest.skip(name, because: reason) }
        let home = RealMouse.global(NSEvent.mouseLocation)
        await body(RealMouse(name: name))
        await RealMouse.post([RealMouse.Step(.mouseMoved, home)])
    }

    /// An anchored view's middle in the popover that shows it, with that popover's window.
    func popoverPoint(_ name: String) -> (window: NSWindow, point: NSPoint)? {
        guard let view = UITest.anchors[name, default: []].compactMap(\.view)
            .last(where: { $0.window != nil && $0.window !== window && $0.window !== window.attachedSheet }),
            let popover = view.window else { return nil }
        popover.layoutIfNeeded()
        let frame = view.convert(view.bounds, to: nil)
        return (popover, NSPoint(x: frame.midX, y: frame.midY))
    }
}
