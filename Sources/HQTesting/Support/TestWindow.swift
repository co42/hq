import AppKit

/// A window a test makes to host or probe a view: never one of HQ's, so the window check (`WindowSweep`) leaves it out.
final class TestWindow: NSWindow {
    init(_ size: NSSize = .zero, style: NSWindow.StyleMask = .titled) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }
}
