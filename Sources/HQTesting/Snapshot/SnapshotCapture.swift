import AppKit
import HQKit
import IOKit.pwr_mgt
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
@testable import HQCore

extension Snapshot {
    /// Captures one window as on screen, so glass and sidebars look right.
    /// In the background (the default) the window stays behind the user's and looks inactive; HQ_FOREGROUND=1 captures it as the key window.
    static func capture(_ window: NSWindow, to path: String) async {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if Store.background {
            window.orderBack(nil)
        } else {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        writeLayout(window, path)
        await shoot(window, to: path)
    }

    /// Captures a sheet with its window, or the window's area of the screen to include Quick Open over it.
    /// In the background that area shows the user's windows, so it captures the panel or popover alone.
    static func captureRegion(of window: NSWindow, to path: String) async {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if let sheet = window.attachedSheet, sheet.frame.width > window.frame.width + 0.5 || sheet.frame.height > window.frame.height + 0.5 {
            fail("the sheet (\(Int(sheet.frame.width)) × \(Int(sheet.frame.height))) is bigger than its window (\(Int(window.frame.width)) × \(Int(window.frame.height)))", at: path)
        }
        if let sheet = window.attachedSheet, let root = sheet.contentView { logSheet(sheet, root, path) }
        if Store.background {
            // A window's capture includes its sheet.
            let overlay = window.attachedSheet != nil ? nil : NSApp.windows
                .filter { $0 !== window && $0.isVisible && $0.frame.intersects(window.frame) }
                .max { $0.level.rawValue < $1.level.rawValue }
            writeLayout(window, path)
            await shoot(overlay ?? window, to: path)
            return
        }
        writeLayout(window, path)
        let top = NSScreen.screens.first?.frame.height ?? 0
        let frame = window.frame
        let rect = "\(Int(frame.minX)),\(Int(top - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))"
        try? FileManager.default.removeItem(atPath: path)
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-R", rect, path]
        try? shot.run()
        shot.waitUntilExit()
        if FileManager.default.fileExists(atPath: path) { print("SNAPSHOT \(path)") } else { fail("the capture failed", at: path) }
    }

    /// A sheet's text fields and scroll views where they are, and its keyboard: snap.sh prints them for a page drawn otherwise (T-1043).
    private static func logSheet(_ sheet: NSWindow, _ root: NSView, _ path: String) {
        func box(_ view: NSView) -> String {
            let frame = view.convert(view.bounds, to: nil)
            return "\(frame.minX.formatted()),\(frame.minY.formatted()) \(frame.width.formatted())×\(frame.height.formatted())"
        }
        let fields = views(NSTextField.self, in: root).filter(\.isEditable).map { "field \(box($0))" }
        let scrolls = views(NSScrollView.self, in: root).map { "scroll \(box($0)) at \($0.contentView.bounds.minY.formatted()) of \(($0.documentView?.frame.height ?? 0).formatted())" }
        let keys = sheet.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
        let parts = fields + scrolls
        print("SNAPSHOT SHEET \(path): \(parts.isEmpty ? "no field or scroll view" : parts.joined(separator: ", ")), keys \(keys)")
    }

    /// The grid's probes; zoomed sizes leave the 4 pt grid on purpose, so a zoomed file is checked for areas within areas only.
    private static func writeLayout(_ window: NSWindow, _ path: String) {
        let layout = path.replacingOccurrences(of: ".png", with: "-layout.json")
        GridProbes.shared.write(to: layout, window: window.contentView?.bounds.size ?? .zero, zoom: Zoom.factor)
    }

    /// PNGs still being encoded: the run waits for them before it quits.
    static var writing: [(path: String, done: Task<Bool, Never>)] = []

    /// Grabs one window, its shadow left out, and encodes its PNG off the main thread while the next page gets ready.
    private static func shoot(_ window: NSWindow, to path: String) async {
        try? FileManager.default.removeItem(atPath: path)
        // An overlay scroll bar shows only for a moment after a scroll: its flash stays out of the picture.
        let flashes = window.contentView.map { views(NSScrollView.self, in: $0) }?.filter { $0.scrollerStyle == .overlay }
            .compactMap(\.verticalScroller).map { ($0, $0.alphaValue) } ?? []
        for (scroller, _) in flashes { scroller.alphaValue = 0 }
        CATransaction.flush()
        defer { for (scroller, alpha) in flashes { scroller.alphaValue = alpha } }
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            if let image = await grab(window) {
                writing.append((path, Task.detached { encode(image, to: path) }))
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        print("SNAPSHOT \(path): the capture failed: \(whyNoCapture(window))")
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            fail("the capture failed", at: path)
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: the capture failed, sidebars and glass are blank)")
        }
    }
}
