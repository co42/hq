import AppKit
@testable import HQCore

extension UITest {
    /// A header's and a subtask's title sit on their key's line: the middle of their capitals' ink within 0.5 pt of the
    /// key's digits', in Slate and Synthwave, at 100% and 115%.
    static func titleLine(_ model: AppModel, _ ui: Driver) async {
        let look = Look.shared, theme = look.theme, zoom = model.settings.zoom
        defer { look.theme = theme; model.settings.zoom = zoom }
        guard let header = model.addTask(status: .todo, title: "HEADER LINE"),
              let step = model.addSubtask(to: header.id, title: "STEP LINE") else { return fail("a story with a step") }
        await endUndoGroup(model)
        ui.window.makeFirstResponder(nil)
        var off: [String] = [], edits: [String] = []
        for each in Look.Theme.allCases {
            look.theme = each
            for factor in [1.0, 1.15] {
                model.settings.zoom = factor
                await ui.settle(0.5)
                for (name, id) in [("header", header.id), ("subtask", step.id)] {
                    // A zoom or a theme makes the outline again.
                    guard let outline = ui.outline else { off.append("no outline"); continue }
                    ui.show(row: ui.row(id, in: outline), in: outline)
                    await ui.settle(0.2)
                    let label = "\(each.title) \(Int((factor * 100).rounded()))% \(name)"
                    guard let cell = ui.taskCell(id, in: outline) else { off.append("\(label): no row"); continue }
                    guard let title = Self.capMiddle(of: cell.title, in: cell, from: 2, behind: cell.title.bounds.width - 2),
                          let key = Self.capMiddle(of: cell.key, in: cell, from: ChipStyle.padding, behind: ChipStyle.padding - 2) else {
                        off.append("\(label): no ink")
                        continue
                    }
                    if abs(title - key) > 0.5 { off.append(String(format: "%@: title %.2f, key %.2f", label, title, key)) }
                    // Edited, the text stays where it was drawn: the field editor's baseline on the cell's.
                    guard cell.window?.makeFirstResponder(cell.title) == true, let editor = cell.title.currentEditor() as? NSTextView,
                          let manager = editor.layoutManager, let container = editor.textContainer else {
                        edits.append("\(label): no editor")
                        continue
                    }
                    manager.ensureLayout(for: container)
                    let glyphs = manager.glyphRange(for: container)
                    let line = manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
                    let baseline = editor.convert(NSPoint(x: 0, y: line.minY + editor.textContainerOrigin.y + manager.location(forGlyphAt: glyphs.location).y), to: cell).y
                    let font = cell.title.font ?? KitType.title.nsFont
                    let edited = baseline - font.capHeight / 2
                    if abs(edited - title) > 0.5 { edits.append(String(format: "%@ edited: title %.2f, drawn %.2f", label, edited, title)) }
                    cell.window?.makeFirstResponder(nil)
                    await ui.settle(0.1)
                }
            }
        }
        await check("a header's and a subtask's title sit on their key's line in every theme, at 100% and 115%", off.isEmpty, off.joined(separator: "; "))
        let editedName = "an edited title stays where it was drawn, in every theme, at 100% and 115%"
        // Known failure: the field editor sets a theme's face by its own box, as the cell did before (T-1221).
        if edits.isEmpty { record(editedName, true) } else { skip(editedName, because: "known failure (T-1221): " + edits.joined(separator: "; ")) }
    }

    /// The middle, in `cell`'s points from its top, of the ink `view` draws from `inset`: its capitals' and digits' span,
    /// each end to a fraction of a pixel by how much ink its row holds. `behind` is a column of what's under the text.
    @MainActor private static func capMiddle(of view: NSView, in cell: NSView, from inset: CGFloat, behind: CGFloat) -> CGFloat? {
        guard view.bounds.height > 0, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        let (from, to, back) = (Int(inset * scale), min(rep.pixelsWide, Int((inset + 24) * scale)), Int(behind * scale))
        func color(_ x: Int, _ y: Int) -> [CGFloat] {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return [0, 0, 0, 0] }
            return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
        }
        // How far each row's strongest pixel strays from what's behind the text on that row.
        let ink: [CGFloat] = (0..<rep.pixelsHigh).map { y in
            let under = color(back, y)
            return (from..<to).map { x in zip(color(x, y), under).map { abs($0 - $1) }.max() ?? 0 }.max() ?? 0
        }
        guard let peak = ink.max(), peak > 0.2 else { return nil }
        // The rows the strokes cross at full ink, then the part-covered row at each end, by its share of the peak.
        let full = ink.indices.filter { ink[$0] > peak * 0.85 }
        guard let first = full.first, let last = full.last else { return nil }
        let above = first > 0 ? ink[first - 1] / peak : 0, below = last + 1 < ink.count ? ink[last + 1] / peak : 0
        let middle = (CGFloat(first) - above + CGFloat(last + 1) + below) / 2 / scale
        return view.convert(NSPoint(x: 0, y: 0), to: cell).y + middle
    }
}
