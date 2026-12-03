import AppKit
import HQKit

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
            return await check("tasks to describe", false)
        }
        await endUndoGroup(model)
        defer { model.deleteTasks([longer.id, task.id]) }

        // Opened from its first line, as a double-click there does, the page scrolled off whole points: AppKit sets the text
        // view on pixels, a fraction of a point off its box.
        var wrong: [String] = []
        for zoom in [1, 1.15] as [CGFloat] {
            model.zoom = zoom
            await ui.settle(0.3)
            for nudge in [0.1, 0.3] as [CGFloat] {
                if let editor = await editRow(model, ui, longer.id, at: .zero, nudge: nudge), let box = editor.enclosingScrollView {
                    wrong += fits(editor, box, "zoom \(zoom), page \(nudge) pt off") + firstPass(box, "zoom \(zoom), page \(nudge) pt off")
                } else {
                    wrong.append("zoom \(zoom): no editor, \(ui.responder)")
                }
                await endRow(model, ui)
            }
        }
        await check("a task's row: a longer description opens whole in its editor, at 100% and 115%, at its height from the first pass (T-1034, T-1045)",
                    wrong.isEmpty, wrong.joined(separator: "; "))

        // Edit Description from the menu: the same box, from the first pass.
        if let editor = await editRow(model, ui, longer.id, fromMenu: true), let box = editor.enclosingScrollView {
            let menu = fits(editor, box, "from the menu") + firstPass(box, "from the menu")
            await check("a task's row: Edit Description opens the box at its text's height from the first pass (T-1045)", menu.isEmpty, menu.joined(separator: "; "))
        } else {
            await check("a task's row: Edit Description gives the editor the keyboard", false, ui.responder)
        }
        await endRow(model, ui)

        // Its last three lines deleted: the box goes down by their height, still holding the whole text.
        model.zoom = 1.15
        await ui.settle(0.3)
        if let editor = await editRow(model, ui, longer.id), let box = editor.enclosingScrollView, let layout = editor.layoutManager,
           let container = editor.textContainer {
            let text = editor.string as NSString
            let lastThree = text.range(of: "\n```\n\n>", options: .backwards)
            layout.ensureLayout(for: container)
            let kept = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: lastThree.location - 1), effectiveRange: nil).maxY
            let lines = layout.usedRect(for: container).maxY - kept
            let before = box.frame.height
            editor.setSelectedRange(NSRange(location: lastThree.location, length: text.length - lastThree.location))
            editor.deleteBackward(nil)
            await ui.settle(0.4)
            var shrunk = fits(editor, box, "three lines deleted")
            let drop = before - box.frame.height
            if abs(drop - lines) > 3 { shrunk.append("the box went from \(before) to \(box.frame.height) pt, \(drop) down for lines \(lines) pt tall") }
            await check("a task's row: its last three lines deleted, the box goes down by their height and still holds the text (T-1034)",
                        editor.string.hasSuffix("retry_budget = 3") && shrunk.isEmpty, shrunk.joined(separator: "; "))
        } else {
            await check("a task's row: the longer description's editor takes the keyboard", false, ui.responder)
        }
        await endRow(model, ui)

        await lastLine(ui, "a task's row", editor: await editRow(model, ui, task.id))
        await endRow(model, ui)

        model.open(.task(task.id))
        await ui.settle(0.6)
        model.editDescription(task.id)
        let sheetEditor = { ui.window.attachedSheet?.firstResponder as? MarkdownEditor.EditorTextView }
        await ui.until { sheetEditor() != nil }
        await lastLine(ui, "the task's window", editor: sheetEditor())
        model.closeModal()
        await ui.settle(0.3)
    }

    /// The description of task `id` in its row's editor, the caret under `point` or at the end, the page scrolled `nudge` more;
    /// or opened by Edit Description.
    private static func editRow(_ model: AppModel, _ ui: Driver, _ id: Int, at point: CGPoint? = nil, nudge: CGFloat = 0,
                                fromMenu: Bool = false) async -> MarkdownEditor.EditorTextView? {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else { return nil }
        model.shownDescriptions.insert(id)
        await ui.settle(0.4)
        ui.show(row: outline.row(forItem: coordinator.node(.task(id))), in: outline)
        if nudge != 0, let page = outline.enclosingScrollView {
            page.contentView.scroll(to: NSPoint(x: 0, y: page.contentView.bounds.origin.y.rounded() + nudge))
            page.reflectScrolledClipView(page.contentView)
            await ui.settle(0.2)
        }
        if fromMenu { model.editDescription(id) } else { coordinator.editDescription(id, at: point) }
        opened = model.descriptionEditorHeight
        await ui.inEditor()
        await ui.settle(0.4)
        return ui.window.firstResponder as? MarkdownEditor.EditorTextView
    }

    /// The row's box height as the edit began.
    private static var opened: CGFloat = 0

    /// From its first layout, the box held its text with no scroller, at the height it opened with.
    private static func firstPass(_ box: NSScrollView, _ step: String) -> [String] {
        guard let box = box as? MarkdownEditor.EditorScrollView else { return ["\(step): not the editor's box"] }
        var wrong: [String] = []
        if box.overran > 0.01 { wrong.append("\(step): the text ran \(box.overran) pt past its box in a pass") }
        if box.scrollerShown { wrong.append("\(step): a scroller showed in a pass") }
        if abs(opened - box.frame.height) > 0.5 { wrong.append("\(step): the box opened at \(opened), then took \(box.frame.height) pt") }
        return wrong
    }

    private static func endRow(_ model: AppModel, _ ui: Driver) async {
        (ui.window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        model.editingDescription = nil
        await ui.settle(0.3)
    }

    /// Return at the end, then the caret up a line and to the start: the box keeps the empty last line, never scrolls.
    private static func lastLine(_ ui: Driver, _ place: String, editor: MarkdownEditor.EditorTextView?) async {
        guard let editor, let box = editor.enclosingScrollView else { return await check("\(place): the description's editor takes the keyboard", false, ui.responder) }
        await ui.settle(0.3)
        var wrong = fits(editor, box, "opened, the caret at the end")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        press(editor, "\r", 36)
        await ui.settle(0.3)
        wrong += fits(editor, box, "Return at the end")
        let tall = box.frame.height
        press(editor, String(UnicodeScalar(NSUpArrowFunctionKey)!), 126)
        await ui.settle(0.3)
        wrong += fits(editor, box, "the caret up a line")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        await ui.settle(0.3)
        wrong += fits(editor, box, "the caret at the start")
        if abs(box.frame.height - tall) > 0.5 { wrong.append("the box went from \(tall) to \(box.frame.height) pt as the caret left the last line") }
        await check("\(place): a description ending in a line break keeps its empty last line in its box, wherever the caret is (T-1034)",
                    editor.string.hasSuffix("\n") && wrong.isEmpty, wrong.joined(separator: "; "))
    }

    /// The box holds the whole text view, unscrolled, with no scroller: else what is wrong.
    private static func fits(_ editor: NSTextView, _ box: NSScrollView, _ step: String) -> [String] {
        var wrong: [String] = []
        let shown = box.contentView.bounds
        if abs(shown.height - editor.frame.height) > 0.5 {
            wrong.append("\(step): box \(shown.height) (frame \(box.frame.height), told \((editor as? MarkdownEditor.EditorTextView)?.coordinator?.reported ?? -1)), text \(editor.frame.height) pt")
        }
        if editor.frame.maxY > shown.maxY + 0.01 { wrong.append("\(step): the text reaches \(editor.frame.maxY), past the box's \(shown.maxY) pt") }
        if abs(shown.origin.y) > 0.5 { wrong.append("\(step): scrolled \(shown.origin.y) pt") }
        if box.hasVerticalScroller, box.verticalScroller?.isHidden == false, box.scrollerStyle == .legacy { wrong.append("\(step): a scroller shows") }
        return wrong
    }

    private static func press(_ editor: NSTextView, _ characters: String, _ code: UInt16) {
        let arrow: NSEvent.ModifierFlags = code == 126 ? [.numericPad, .function] : []
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: arrow, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: editor.window?.windowNumber ?? 0, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
        editor.keyDown(with: event)
    }
}
