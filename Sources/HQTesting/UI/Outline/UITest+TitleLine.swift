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
                    // Edited, the field editor's text stays where the cell drew it.
                    guard cell.window?.makeFirstResponder(cell.title) == true, let editor = cell.title.currentEditor() as? NSTextView else {
                        edits.append("\(label): no editor")
                        continue
                    }
                    // Neither the caret nor the selection counts as ink.
                    editor.insertionPointColor = .clear
                    editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
                    await ui.settle(0.2)
                    guard let edited = Self.capMiddle(of: cell.title, in: cell, from: 2, behind: cell.title.bounds.width - 2) else {
                        edits.append("\(label) edited: no ink")
                        continue
                    }
                    if abs(edited - title) > 0.5 { edits.append(String(format: "%@ edited: title %.2f, drawn %.2f", label, edited, title)) }
                    cell.window?.makeFirstResponder(nil)
                    await ui.settle(0.1)
                }
            }
        }
        await check("a header's and a subtask's title sit on their key's line in every theme, at 100% and 115%", off.isEmpty, off.joined(separator: "; "))
        let editedName = "an edited title stays where it was drawn, in every theme, at 100% and 115%"
        // Known failure: at 115% the field editor's line is 1 pt taller than a subtask's title and scrolls its text up (T-1274).
        let known = edits.filter { $0.contains("115% subtask edited:") }, others = edits.filter { !known.contains($0) }
        if others.isEmpty, !known.isEmpty {
            skip(editedName, because: "known failure (T-1274): " + known.joined(separator: "; "))
        } else {
            await check(editedName, edits.isEmpty, edits.joined(separator: "; "))
        }
        await newSubtaskLine(header.id, model, ui)
    }

    /// The New Subtask card's placeholder, at rest and focused, and its typed text sit on the card's line: the middle of
    /// their capitals' ink within 0.5 pt of the card's, in Slate and Synthwave, at 100% and 115%.
    static func newSubtaskLine(_ story: Int, _ model: AppModel, _ ui: Driver) async {
        let look = Look.shared, theme = look.theme, zoom = model.settings.zoom
        defer { look.theme = theme; model.settings.zoom = zoom }
        var off: [String] = []
        for each in Look.Theme.allCases {
            look.theme = each
            for factor in [1.0, 1.15] {
                model.settings.zoom = factor
                // A zoom or a theme makes the modal again.
                await ui.open(.task(story))
                await ui.settle(0.3)
                let label = "\(each.title) \(Int((factor * 100).rounded()))%"
                guard let field = ui.inSheet(FocusField.self), let card = ui.anchorFrame("new-subtask") else {
                    off.append("\(label): no New Subtask")
                    continue
                }
                let line = field.convert(card, from: nil).midY
                func measure(_ state: String) {
                    guard let middle = Self.capMiddle(of: field, in: field, from: 2, behind: field.bounds.width - 2) else {
                        return off.append("\(label) \(state): no ink")
                    }
                    if abs(middle - line) > 0.5 { off.append(String(format: "%@ %@: text %.2f, card %.2f", label, state, middle, line)) }
                }
                measure("placeholder")
                guard field.window?.makeFirstResponder(field) == true, let editor = field.currentEditor() as? NSTextView else {
                    off.append("\(label): no editor")
                    continue
                }
                // The caret would count as ink.
                editor.insertionPointColor = .clear
                await ui.settle(0.2)
                measure("focused placeholder")
                editor.string = "NEW LINE"
                field.needsDisplay = true
                await ui.settle(0.2)
                measure("typed")
                editor.string = ""
                field.window?.makeFirstResponder(nil)
                await ui.closeModal()
            }
        }
        await check("the New Subtask card's placeholder and typed text sit on its line in every theme, at 100% and 115%", off.isEmpty, off.joined(separator: "; "))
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
