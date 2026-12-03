import CoreGraphics
import Foundation
import ImageIO

// swift -O tools/snap-order.swift <one pass> <six passes>: each page drawn after the page before it, against the six passes side by side.
// It differs past 0.25% of its pixels changed by over 32 in a channel: the glass over other test windows changes less.
let one = CommandLine.arguments[1], passes = CommandLine.arguments[2]
let files = FileManager.default
let url = URL(fileURLWithPath: one)
// In the order they were captured: the page before is the one written before.
let pages = ((try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
    .filter { $0.pathExtension == "png" }
    .map { ($0.lastPathComponent, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
    .sorted { $0.1 < $1.1 }
    .map(\.0)

func pixels(_ path: String) -> (width: Int, height: Int, bytes: [UInt8])? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let width = image.width, height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return (width, height, bytes)
}

/// Why the page differs, or nil when it draws the same.
func compare(_ index: Int) -> String? {
    let name = pages[index], before = index > 0 ? "after " + pages[index - 1].replacingOccurrences(of: ".png", with: "") : "first in its pass"
    guard let a = pixels("\(one)/\(name)") else { return "has an image in one pass that doesn't read" }
    guard let b = pixels("\(passes)/\(name)") else { return "has no image in the six passes" }
    guard a.width == b.width, a.height == b.height else { return "is \(a.width)x\(a.height) in one pass, \(b.width)x\(b.height) in the six" }
    var changed = 0, minX = a.width, minY = a.height, maxX = 0, maxY = 0
    for y in 0..<a.height {
        for x in 0..<a.width {
            let i = (y * a.width + x) * 4
            let most = max(abs(Int(a.bytes[i]) - Int(b.bytes[i])), abs(Int(a.bytes[i + 1]) - Int(b.bytes[i + 1])),
                           abs(Int(a.bytes[i + 2]) - Int(b.bytes[i + 2])))
            guard most > 32 else { continue }
            changed += 1
            minX = min(minX, x); minY = min(minY, y); maxX = max(maxX, x); maxY = max(maxY, y)
        }
    }
    let share = Double(changed) / Double(a.width * a.height) * 100
    guard share > 0.25 else { return nil }
    // Points, from the top left: the images are drawn at 2x.
    return String(format: "draws otherwise %@ than in the six passes: %.1f%% of its pixels, from %d,%d to %d,%d pt", before, share, minX / 2, minY / 2, maxX / 2, maxY / 2)
}

var results = [String?](repeating: nil, count: pages.count)
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: pages.count) { index in
    let result = compare(index)
    lock.withLock { results[index] = result }
}
var failed = 0
for (index, result) in results.enumerated() {
    guard let result else { continue }
    failed += 1
    let page = pages[index].replacingOccurrences(of: ".png", with: "")
    print("SNAPSHOT FAIL \(page) \(result)")
}
print("SNAPSHOT ORDER \(pages.count - failed) of \(pages.count) pages draw the same after the page before them")
exit(failed > 0 ? 1 : 0)
