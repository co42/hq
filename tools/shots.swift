// The snapshots' own checks. tools/shots.sh compiles it once per version and runs it:
//   tools/shots.sh layout /tmp/HQ-shots/*-layout.json    the layout files snapshot mode writes next to each PNG
//   tools/shots.sh order <run>... <six passes>           each page drawn after the page before it, against the six passes
// Exits with 1 on any failure.

import CoreGraphics
import Foundation
import ImageIO

/// A snapshot's pixels in sRGB, RGBA.
struct Pixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init?(_ path: String) {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                          bytesPerRow: image.width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        (width, height, self.bytes) = (image.width, image.height, bytes)
    }

    /// The contrast of the rect's most common color, its fill, with the pixel farthest from it, its text.
    func textContrast(in rect: CGRect) -> Double? {
        let rect = rect.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !rect.isEmpty else { return nil }
        var counts: [UInt32: Int] = [:]
        var lums: [UInt32: Double] = [:]
        for row in Int(rect.minY)..<Int(rect.maxY) {
            for col in Int(rect.minX)..<Int(rect.maxX) {
                let i = (row * width + col) * 4
                let key = UInt32(bytes[i]) << 16 | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2])
                counts[key, default: 0] += 1
                if lums[key] == nil { lums[key] = Self.luminance(bytes[i], bytes[i + 1], bytes[i + 2]) }
            }
        }
        guard let fill = counts.max(by: { $0.value < $1.value }).flatMap({ lums[$0.key] }),
              let text = lums.values.max(by: { abs($0 - fill) < abs($1 - fill) }) else { return nil }
        return (max(fill, text) + 0.05) / (min(fill, text) + 0.05)
    }

    static func luminance(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
        func linear(_ c: UInt8) -> Double {
            let s = Double(c) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}

/// The layout rules, for views marked with .gridArea and .gridProbe (Probes/GridProbes.swift):
///   1. Every view starts on a whole or half point across, so edges stay sharp.
///      (Heights of text have fractions, so y is checked through the gaps in rule 5.)
///   2. A probe starts a multiple of the unit (4 pt) from its area's leading edge.
///   3. A probe stays at least the area's inset from both sides.
///   4. Probes with the same area and edge share one leading edge.
///   5. Stacked probes on one edge are a multiple of the unit apart. Text heights
///      have fractions and SwiftUI rounds positions, so gaps get 0.5 pt of room.
///   6. Probes in one area never overlap.
///   7. An area marked within another (a window's column in its window) never reaches past its sides,
///      at any zoom (a zoomed file is checked for this rule only).
///   8. Text on a fill marked with .contrastProbe reads at 4.5:1 at least on the PNG beside the file: its most
///      common color against the pixel farthest from it in luminance, inside the shape's rounded ends.
///   9. A page in Synthwave at 100% is as tall as the same page in Slate: its faces keep SF's lines.
/// What it guards is only what carries a probe: the modal column within its window at each zoom, the setup sheet's rows,
/// a story's padding, the sessions header and empty sections' lines on the page, and one contrast probe. Most pages have one probe or none.
/// Prints PASS or FAIL per file.
enum Layout {
    struct Probe: Decodable {
        var kind: String
        var name: String
        var area: String
        var edge: String?
        var inset: Double
        var within: String?
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var maxX: Double { x + width }
        var maxY: Double { y + height }
    }

    struct File: Decodable {
        var window: [String: Double]?
        var zoom: Double?
        var probes: [Probe]
    }

    static let tolerance = 0.26
    static let gapTolerance = 0.51
    static let pixelTolerance = 0.05
    /// The grid step of rules 2 and 5.
    static let unit = 4.0

    static func onGrid(_ value: Double, step: Double, within: Double = tolerance) -> Bool {
        let rest = value.truncatingRemainder(dividingBy: step)
        return abs(rest) < within || abs(abs(rest) - step) < within
    }

    static func fmt(_ value: Double) -> String { String(format: "%g", value) }

    /// True when every file passes.
    static func check(_ paths: [String]) -> Bool {
        var failedFiles = 0
        for path in paths {
            guard let data = FileManager.default.contents(atPath: path),
                  let file = try? JSONDecoder().decode(File.self, from: data) else {
                print("FAIL \(path): cannot read")
                failedFiles += 1
                continue
            }
            let problems = problems(file, path: path)
            let areas = Set(file.probes.filter { $0.kind == "area" }.map(\.area)).count
            let probes = (file.zoom ?? 1) == 1 ? file.probes.filter { $0.kind == "probe" }.count : 0
            let name = (path as NSString).lastPathComponent
            if problems.isEmpty {
                print("PASS \(name): \(probes) probes in \(areas) areas")
            } else {
                failedFiles += 1
                print("FAIL \(name)")
                for problem in problems { print("  - \(problem)") }
            }
        }
        return failedFiles == 0 && themesKeepHeights(paths)
    }

    /// Rule 9: a page in another theme, at 100%, is as tall as Slate's twin (its name without "-synthwave"): a theme's faces
    /// keep SF's lines. Zoomed, a line can wrap at another word in another face, so the self-test holds each role there.
    static func themesKeepHeights(_ paths: [String]) -> Bool {
        func page(_ path: String) -> Double? {
            guard let data = FileManager.default.contents(atPath: path), let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
            return file.probes.first { $0.kind == "area" && $0.name == "page" }?.height
        }
        var ok = true
        for path in paths where path.contains("-synthwave") && !path.contains("-synthwave-calm") && !path.contains("-zoom") {
            let twin = path.replacingOccurrences(of: "-synthwave-scanlines", with: "-synthwave")
                .replacingOccurrences(of: "-synthwave-plain", with: "-synthwave")
                .replacingOccurrences(of: "-synthwave", with: "")
            guard let theirs = page(twin), let mine = page(path) else { continue }
            let name = (path as NSString).lastPathComponent
            if abs(mine - theirs) > pixelTolerance {
                print("FAIL \(name)\n  - its page is \(fmt(mine)) pt tall, Slate's \(fmt(theirs)): a face drops SF's line (rule 9)")
                ok = false
            } else {
                print("PASS \(name): as tall as \((twin as NSString).lastPathComponent)")
            }
        }
        return ok
    }

    static func problems(_ file: File, path: String) -> [String] {
        var problems: [String] = []
        let areas = Dictionary(file.probes.filter { $0.kind == "area" }.map { ($0.area, $0) },
                               uniquingKeysWith: { first, _ in first })
        // Zoomed sizes leave the grid on purpose: only rule 7 holds there.
        let grid = (file.zoom ?? 1) == 1
        let probes = grid ? file.probes.filter { $0.kind == "probe" } : []

        for probe in file.probes where grid && probe.width > 0 {
            if !onGrid(probe.x, step: 0.5, within: pixelTolerance) {
                problems.append("\(probe.name): x \(fmt(probe.x)) is between pixels")
            }
        }

        for probe in probes {
            guard let area = areas[probe.area] else {
                problems.append("\(probe.name): area \"\(probe.area)\" has no .gridArea")
                continue
            }
            let lead = probe.x - area.x
            if !onGrid(lead, step: unit) {
                problems.append("\(probe.name): starts \(fmt(lead)) pt into \(area.name), not a multiple of \(fmt(unit))")
            }
            if lead < area.inset - tolerance {
                problems.append("\(probe.name): starts \(fmt(lead)) pt into \(area.name), inside its \(fmt(area.inset)) pt inset")
            }
            let trail = area.maxX - probe.maxX
            if trail < area.inset - tolerance {
                problems.append("\(probe.name): ends \(fmt(trail)) pt from the right of \(area.name), inside its \(fmt(area.inset)) pt inset")
            }
        }

        let edges = Dictionary(grouping: probes.filter { $0.edge != nil }) { "\($0.area)/\($0.edge!)" }
        for (key, group) in edges.sorted(by: { $0.key < $1.key }) {
            let xs = Set(group.map { ($0.x * 2).rounded() / 2 })
            if xs.count > 1 {
                let list = group.map { "\($0.name) \(fmt($0.x))" }.joined(separator: ", ")
                problems.append("edge \(key) has \(xs.count) leading edges: \(list)")
            }
            let stacked = group.sorted { $0.y < $1.y }
            for (above, below) in zip(stacked, stacked.dropFirst()) where below.y >= above.maxY - tolerance {
                let gap = below.y - above.maxY
                if !onGrid(gap, step: unit, within: min(gapTolerance, unit / 2 - 0.01)) {
                    problems.append("\(above.name) to \(below.name): gap \(fmt(gap)) pt, not a multiple of \(fmt(unit))")
                }
            }
        }

        for area in areas.values.sorted(by: { $0.name < $1.name }) {
            guard let name = area.within else { continue }
            guard let outer = areas[name] else {
                problems.append("\(area.name): area \"\(name)\" it sits within has no .gridArea")
                continue
            }
            if area.x < outer.x - tolerance || area.maxX > outer.maxX + tolerance {
                problems.append("\(area.name): \(fmt(area.x))...\(fmt(area.maxX)) reaches past \(outer.name) \(fmt(outer.x))...\(fmt(outer.maxX))")
            }
        }

        for (area, group) in Dictionary(grouping: probes, by: \.area) {
            for (index, first) in group.enumerated() {
                for second in group.dropFirst(index + 1) {
                    let overlapX = min(first.maxX, second.maxX) - max(first.x, second.x)
                    let overlapY = min(first.maxY, second.maxY) - max(first.y, second.y)
                    if overlapX > tolerance && overlapY > tolerance {
                        problems.append("\(first.name) and \(second.name) overlap in \(area)")
                    }
                }
            }
        }

        let contrasts = file.probes.filter { $0.kind == "contrast" }
        if !contrasts.isEmpty, let width = file.window?["width"], let height = file.window?["height"],
           let pixels = Pixels(path.replacingOccurrences(of: "-layout.json", with: ".png")) {
            let scale = Double(pixels.width) / width
            for probe in contrasts where probe.x >= 0 && probe.y >= 0 && probe.maxX <= width && probe.maxY <= height {
                let end = probe.height / 2
                let inner = CGRect(x: (probe.x + end) * scale, y: (probe.y + probe.height / 4) * scale,
                                   width: (probe.width - 2 * end) * scale, height: probe.height / 2 * scale).integral
                guard let ratio = pixels.textContrast(in: inner) else { continue }
                if ratio < 4.5 {
                    problems.append("\(probe.name): its text reads at \(String(format: "%.2f", ratio)):1 on its fill, under 4.5:1")
                }
            }
        }
        return problems
    }
}

/// Each page of one pass, drawn after the page before it, against the six passes side by side. It differs past 0.25% of
/// its pixels changed by over 32 in a channel: the glass over other test windows changes less.
enum Order {
    /// True when every page draws the same. A run after the first starts on the run before's last page, drawn only to be followed.
    static func check(runs: [String], passes: String) -> Bool {
        let files = FileManager.default
        // In the order they were captured: the page before is the one written before.
        func pages(_ run: String) -> [String] {
            ((try? files.contentsOfDirectory(at: URL(fileURLWithPath: run), includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension == "png" }
                .map { ($0.lastPathComponent, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
                .sorted { $0.1 < $1.1 }
                .map(\.0)
        }
        let jobs = runs.enumerated().flatMap { number, run in
            let pages = pages(run)
            return pages.indices.dropFirst(number > 0 ? 1 : 0).map { (run: run, pages: pages, index: $0) }
        }
        var results = [String?](repeating: nil, count: jobs.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { job in
            let result = compare(jobs[job].pages, jobs[job].index, one: jobs[job].run, passes: passes)
            lock.withLock { results[job] = result }
        }
        var failed = 0
        for (job, result) in zip(jobs, results) {
            guard let result else { continue }
            failed += 1
            print("SNAPSHOT FAIL \(job.pages[job.index].replacingOccurrences(of: ".png", with: "")) \(result)")
        }
        print("SNAPSHOT ORDER \(jobs.count - failed) of \(jobs.count) pages draw the same after the page before them")
        return failed == 0
    }

    /// Why the page differs, or nil when it draws the same.
    static func compare(_ pages: [String], _ index: Int, one: String, passes: String) -> String? {
        let name = pages[index], before = index > 0 ? "after " + pages[index - 1].replacingOccurrences(of: ".png", with: "") : "first in its pass"
        guard let a = Pixels("\(one)/\(name)") else { return "has an image in one pass that doesn't read" }
        guard let b = Pixels("\(passes)/\(name)") else { return "has no image in the six passes" }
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
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "layout":
    exit(Layout.check(Array(arguments.dropFirst())) ? 0 : 1)
case "order" where arguments.count >= 3:
    exit(Order.check(runs: Array(arguments.dropFirst().dropLast()), passes: arguments.last!) ? 0 : 1)
default:
    print("usage: tools/shots.sh layout <files…-layout.json> | order <run>... <six passes>")
    exit(2)
}
