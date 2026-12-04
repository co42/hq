import AppKit
import HQKit
import IOKit.pwr_mgt
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
@testable import HQCore

extension Snapshot {
    /// The user's screen is locked, asleep or under its screen saver: a window capture fails, or shows its web pages blank,
    /// WebKit hiding them (T-1041).
    static var screenHidden: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
            || CGDisplayIsAsleep(CGMainDisplayID()) != 0
            // The test window's own display, often the second screen (T-1041).
            || NSApp.windows.contains { $0.isVisible && ($0.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsAsleep($0) != 0 } == true }
            || !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty
    }

    /// Keeps the display awake and its screen saver off while a test copy captures windows: a sleeping display gives a capture nothing.
    static func keepScreenAwake(_ reason: String) {
        var awake: IOPMAssertionID = 0
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &awake)
    }

    /// A web page shows in the window or its sheet.
    static func showsWeb(_ window: NSWindow) -> Bool {
        [window.contentView, window.attachedSheet?.contentView].compactMap(\.self).contains { root in
            views(WKWebView.self, in: root).contains { !$0.isHiddenOrHasHiddenAncestor && !$0.bounds.isEmpty }
        }
    }

    /// What a failed capture saw of the window, for the log.
    static func whyNoCapture(_ window: NSWindow) -> String {
        let screen = window.screen.map { "\(Int($0.frame.width))×\(Int($0.frame.height))" } ?? "none"
        return "on the active Space \(window.isOnActiveSpace), visible \(window.isVisible), occluded \(!window.occlusionState.contains(.visible)), "
            + "screen \(screen), frame \(Int(window.frame.minX)),\(Int(window.frame.minY)) \(Int(window.frame.width))×\(Int(window.frame.height)), sheet \(window.attachedSheet != nil)"
    }

    /// The apps whose windows lie over the window, front to back: what hides it when it isn't on screen.
    static func coveredBy(_ window: NSWindow) -> String {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = CGRect(x: window.frame.minX, y: top - window.frame.maxY, width: window.frame.width, height: window.frame.height)
        let above = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow, .excludeDesktopElements], CGWindowID(window.windowNumber)) as? [[String: Any]] ?? []
        var owners: [String] = []
        for info in above where (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  bounds.intersects(frame), let pid = info[kCGWindowOwnerPID as String] as? Int32 else { continue }
            let owner = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Bundle.main.bundleIdentifier
                ? "a test copy (\(pid))" : info[kCGWindowOwnerName as String] as? String ?? "pid \(pid)"
            if !owners.contains(owner) { owners.append(owner) }
        }
        return owners.isEmpty ? "nothing" : owners.joined(separator: ", ")
    }

    /// The window and its sheet as the window server draws them, at the screen's pixel scale. In the background the
    /// window is ordered back first, which brings it to the active Space: on one screen the user may be on another.
    static func grab(_ window: NSWindow) async -> CGImage? {
        if Store.background { window.orderBack(nil) }
        guard let content = try? await SCShareableContent.currentProcess,
              let shared = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: shared)
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// One strip of a window (points from its top left), captured again and again as the window server draws it, a pixel a point.
    struct Strip {
        let filter: SCContentFilter
        let config: SCStreamConfiguration

        init?(_ window: NSWindow, _ strip: CGRect) async {
            if Store.background { window.orderBack(nil) }
            guard let content = try? await SCShareableContent.currentProcess,
                  let shared = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return nil }
            filter = SCContentFilter(desktopIndependentWindow: shared)
            config = SCStreamConfiguration()
            config.sourceRect = strip
            config.width = Int(strip.width)
            config.height = Int(strip.height)
            config.ignoreShadowsSingleWindow = true
            config.showsCursor = false
        }

        /// Its pixels now, those in `except` (strip points) blanked.
        func pixels(except: CGRect?) async -> Pixels? {
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
            return Pixels(image, except: except)
        }
    }

    /// A capture's pixels, to compare.
    struct Pixels {
        let bytes: [UInt8]
        let image: CGImage
        let width: Int

        init?(_ image: CGImage, except: CGRect?) {
            let (width, height) = (image.width, image.height)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer in
                CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    .map { $0.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height)); return true } ?? false
            }
            guard drawn else { return nil }
            if let blank = except?.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height)), !blank.isEmpty {
                for y in Int(blank.minY)..<Int(blank.maxY) { bytes.replaceSubrange((y * width + Int(blank.minX)) * 4..<(y * width + Int(blank.maxX)) * 4, with: repeatElement(0, count: Int(blank.width) * 4)) }
            }
            self.bytes = bytes
            self.image = image
            self.width = width
        }

        /// The box around the pixels whose color moved more than a rounding's worth, in pixels from the top left.
        func box(differingFrom other: Pixels) -> CGRect {
            guard other.bytes.count == bytes.count, width > 0 else { return .null }
            var box = CGRect.null
            for index in stride(from: 0, to: bytes.count, by: 4) where (0..<3).contains(where: { abs(Int(bytes[index + $0]) - Int(other.bytes[index + $0])) > 16 }) {
                box = box.union(CGRect(x: index / 4 % width, y: index / 4 / width, width: 1, height: 1))
            }
            return box
        }

        /// The pixels whose color moved more than a rounding's worth.
        func differing(_ other: Pixels) -> Int {
            guard other.bytes.count == bytes.count else { return bytes.count / 4 }
            guard other.bytes != bytes else { return 0 }
            return bytes.withUnsafeBufferPointer { mine in
                other.bytes.withUnsafeBufferPointer { theirs in
                    stride(from: 0, to: mine.count, by: 4).reduce(0) { count, index in
                        let moved = abs(Int(mine[index]) - Int(theirs[index])) > 16 || abs(Int(mine[index + 1]) - Int(theirs[index + 1])) > 16
                            || abs(Int(mine[index + 2]) - Int(theirs[index + 2])) > 16
                        return moved ? count + 1 : count
                    }
                }
            }
        }
    }

    nonisolated static func encode(_ image: CGImage, to path: String) -> Bool {
        guard let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { return false }
        print("SNAPSHOT \(path)")
        return true
    }
}
