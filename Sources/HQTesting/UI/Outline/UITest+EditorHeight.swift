import AppKit
import HQKit
@testable import HQCore

/// A description's editor holds its whole text (T-1034): a longer one opens whole at 100% and the user's zoom, and one
/// ending in a line break keeps its empty last line wherever the caret is, in a task's row and in its window.
extension UITest {
    static func editorHeight(_ model: AppModel, _ ui: Driver) async {
        let long = "Blob uploads retry with **no budget**: a slow multipart complete turns into minutes of retries.\n\n## Done when\n"
            + "- [x] At most 3 attempts per part, full jitter\n- [x] A `503` on complete retries once, then reaches the client\n"
            + "- [ ] The canary stays green for 30 minutes\n\n```toml\n[upload]\nretry_budget = 3\n```\n\n"
            + "> Keep the budget per upload: a push of 40 layers must not retry 40 x 3 times."
        guard let longer = model.addTask(status: .todo, title: "A longer description", body: long),
              let task = model.addTask(status: .todo, title: "Ends on a line break", body: "First line.\n\nSecond line.") else {
            return fail("tasks to describe")
        }
        await endUndoGroup(model)
        defer { model.deleteTasks([longer.id, task.id]) }

        // Opened from its first line, as a double-click there does, the page scrolled off whole points: AppKit sets the text
        // view on pixels, a fraction of a point off its box.
        var wrong: [String] = []
        for zoom in [1, 1.15] as [CGFloat] {
            model.settings.zoom = zoom
            await ui.settle(0.3)
            for nudge in [0.1, 0.3] as [CGFloat] {
                if let editor = await editRow(model, ui, longer.id, at: .zero, nudge: nudge), let box = editor.enclosingScrollView {
                    let off = fits(editor, box, "zoom \(zoom), page \(nudge) pt off")
                    // Late or stuck: whether the box comes to hold its text on its own.
                    if !off.isEmpty {
                        let start = Date.now
                        await ui.until(5) { fits(editor, box, "").isEmpty }
                        let late = Date.now.timeIntervalSince(start)
                        wrong += off + [fits(editor, box, "").isEmpty ? String(format: "it fit %.1f s later", late) : "still off 5 s later: \(fits(editor, box, "").joined(separator: ", "))"]
                    }
                } else {
                    wrong.append("zoom \(zoom): no editor, \(ui.responder)")
                }
                await endRow(model, ui)
            }
        }
        await check("a task's row: a longer description opens whole in its editor, at 100% and 115% (T-1034)", wrong.isEmpty, wrong.joined(separator: "; "))

        // Its last three lines deleted: the box goes down by their height, still holding the whole text.
        model.settings.zoom = 1.15
        await ui.settle(0.3)
        if let editor = await editRow(model, ui, longer.id), let box = editor.enclosingScrollView, let layout = editor.layoutManager,
           let container = editor.textContainer {
            let text = editor.string as NSString
            let lastThree = text.range(of: "\n```\n\n>", options: .backwards)
            guard lastThree.location != NSNotFound else { return record("a task's row: the longer description ends in a fence and a quote", false, "not in its editor") }
            layout.ensureLayout(for: container)
            let kept = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: lastThree.location - 1), effectiveRange: nil).maxY
            let lines = layout.usedRect(for: container).maxY - kept
            let before = box.frame.height
            editor.setSelectedRange(NSRange(location: lastThree.location, length: text.length - lastThree.location))
            editor.deleteBackward(nil)
            var shrunk = await held(ui, editor, box, "three lines deleted")
            let drop = before - box.frame.height
            if abs(drop - lines) > 3 { shrunk.append("the box went from \(before) to \(box.frame.height) pt, \(drop) down for lines \(lines) pt tall") }
            await check("a task's row: its last three lines deleted, the box goes down by their height and still holds the text (T-1034)",
                        editor.string.hasSuffix("retry_budget = 3") && shrunk.isEmpty, shrunk.joined(separator: "; "))
        } else {
            fail("a task's row: the longer description's editor takes the keyboard", ui.responder)
        }
        await endRow(model, ui)

        await lastLine(ui, "a task's row", editor: await editRow(model, ui, task.id))
        await endRow(model, ui)

        await ui.open(.task(task.id))
        model.editDescription(task.id)
        let sheetEditor = await ui.found { ui.window.attachedSheet?.firstResponder as? MarkdownEditor.EditorTextView }
        await lastLine(ui, "the task's window", editor: sheetEditor)
        await ui.closeModal()
    }

    /// The description of task `id` in its row's editor, the caret under `point` or at the end, the page scrolled `nudge` more.
    private static func editRow(_ model: AppModel, _ ui: Driver, _ id: Int, at point: CGPoint? = nil, nudge: CGFloat = 0) async -> MarkdownEditor.EditorTextView? {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return nil }
        model.shownDescriptions.insert(id)
        await ui.settle(0.4)
        ui.show(row: ui.row(id), in: outline)
        if nudge != 0, let page = outline.enclosingScrollView {
            page.contentView.scroll(to: NSPoint(x: 0, y: page.contentView.bounds.origin.y.rounded() + nudge))
            page.reflectScrolledClipView(page.contentView)
            await ui.settle(0.2)
        }
        coordinator.editDescription(id, at: point)
        await ui.inEditor()
        await ui.settle(0.4)
        // Its box takes the text's height a layout pass after the page stills, later under load.
        let editor = ui.window.firstResponder as? MarkdownEditor.EditorTextView
        if let editor, let box = editor.enclosingScrollView { await ui.until(1) { fits(editor, box, "").isEmpty } }
        return editor
    }

    private static func endRow(_ model: AppModel, _ ui: Driver) async {
        (ui.window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        model.editingDescription = nil
        await ui.settle(0.3)
    }

    /// Return at the end, then the caret up a line and to the start: the box keeps the empty last line, never scrolls.
    private static func lastLine(_ ui: Driver, _ place: String, editor: MarkdownEditor.EditorTextView?) async {
        guard let editor, let box = editor.enclosingScrollView else { return fail("\(place): the description's editor takes the keyboard", ui.responder) }
        var wrong = await held(ui, editor, box, "opened, the caret at the end")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        press(ui, editor, .return)
        wrong += await held(ui, editor, box, "Return at the end")
        let tall = box.frame.height
        press(ui, editor, .up)
        wrong += await held(ui, editor, box, "the caret up a line")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        wrong += await held(ui, editor, box, "the caret at the start")
        if abs(box.frame.height - tall) > 0.5 { wrong.append("the box went from \(tall) to \(box.frame.height) pt as the caret left the last line") }
        await check("\(place): a description ending in a line break keeps its empty last line in its box, wherever the caret is (T-1034)",
                    editor.string.hasSuffix("\n") && wrong.isEmpty, wrong.joined(separator: "; "))
    }

    /// What `fits` finds once the box had a second to take its text's height, after a layout pass that comes late under load.
    private static func held(_ ui: Driver, _ editor: NSTextView, _ box: NSScrollView, _ step: String) async -> [String] {
        await ui.settle(0.3)
        await ui.until(1) { fits(editor, box, "").isEmpty }
        return fits(editor, box, step)
    }

    /// The box holds the whole text view, unscrolled, with no scroller while its text fits (T-1045): else what is wrong.
    private static func fits(_ editor: NSTextView, _ box: NSScrollView, _ step: String) -> [String] {
        var wrong: [String] = []
        let shown = box.contentView.bounds
        if abs(shown.height - editor.frame.height) > 0.5 { wrong.append("\(step): box \(shown.height), text \(editor.frame.height) pt") }
        if editor.frame.maxY > shown.maxY + 0.01 { wrong.append("\(step): the text reaches \(editor.frame.maxY), past the box's \(shown.maxY) pt") }
        if abs(shown.origin.y) > 0.5 { wrong.append("\(step): scrolled \(shown.origin.y) pt") }
        if box.hasVerticalScroller { wrong.append("\(step): a scroller is on, which shows the moment the box is a fraction short") }
        return wrong
    }

    private static func press(_ ui: Driver, _ editor: NSTextView, _ key: Driver.Key) {
        if let event = ui.keyEvent(key, in: editor.window) { editor.keyDown(with: event) }
    }
}
