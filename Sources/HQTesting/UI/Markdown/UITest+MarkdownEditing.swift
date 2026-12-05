import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// T-368: the editor looks like the rendered text and grows with it, continues lists, marks words, ticks checkboxes; a
    /// double-click edits at the spot, in the outline, the task's window and a note.
    static func markdownEditing(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        model.closeModal()
        model.settings.folded = []
        model.search = ""
        let body = "# Plan\n\nFirst line.\n\nSecond line.\n\n- one\n- [ ] two\n\n```\ncode\n```\n\nLast line."
        guard let task = model.addTask(status: .todo, title: "Write it down", body: body) else { return fail("a task to describe") }
        await endUndoGroup(model)
        model.shownDescriptions.insert(task.id)
        await ui.settle(0.6)
        ui.show(row: ui.row(task.id), in: outline)
        let rowAtRest = outline.rect(ofRow: ui.row(task.id)).height
        coordinator.editDescription(task.id)
        await ui.inEditor()
        guard let editor = ui.window.firstResponder as? MarkdownEditor.EditorTextView, let storage = editor.textStorage else {
            return fail("the description's editor takes the keyboard", ui.responder)
        }
        // The window clearing its first focus as it shows, before any key or click, keeps the edit open (T-535).
        let takenBack = editor.focusTakenBack
        ui.window.makeFirstResponder(nil)
        await check("an editor whose window clears its first focus takes the keyboard back and stays open",
                    ui.window.firstResponder === editor && model.editingDescription == task.id && editor.focusTakenBack == takenBack + 1,
                    "\(ui.responder), editing \(String(describing: model.editingDescription)), taken back \(editor.focusTakenBack)")
        func at(_ needle: String) -> Int { (editor.string as NSString).range(of: needle).location }
        func font(_ needle: String) -> NSFont? { at(needle) == NSNotFound ? nil : storage.attribute(.font, at: at(needle), effectiveRange: nil) as? NSFont }
        let plain = font("First line")
        await check("the editor writes in the rendered text's font and size, headings at theirs, mono only in code, marks dimmed",
              plain?.isFixedPitch == false && plain?.pointSize == KitType.body.nsFont.pointSize
                && font("Plan")?.pointSize == KitType.heading1.nsFont.pointSize && font("code")?.isFixedPitch == true
                && storage.attribute(.foregroundColor, at: at("# Plan"), effectiveRange: nil) as? NSColor == Ink.quietMark.ns,
              "\(plain?.fontName ?? "-") \(font("Plan")?.pointSize ?? 0) \(font("code")?.fontName ?? "-")")
        // The rendered text sat at the description's top-left, below its top padding.
        var editorOrigin: CGPoint?
        if let scroll = editor.enclosingScrollView, let host = ui.taskCell(task.id, make: false)?.descriptionHost {
            let frame = scroll.convert(scroll.bounds, to: host)
            editorOrigin = CGPoint(x: frame.minX, y: host.isFlipped ? frame.minY : host.bounds.height - frame.maxY)
        }
        await check("the editor opens where the rendered text was, as tall: its row doesn't move (T-368)", abs(outline.rect(ofRow: ui.row(task.id)).height - rowAtRest) <= 1
              && editorOrigin.map { abs($0.x) <= 0.5 && abs($0.y - Space.xs) <= 0.5 } == true,
              "row \(rowAtRest) → \(outline.rect(ofRow: ui.row(task.id)).height), editor at \(String(describing: editorOrigin))")
        // It grows with its text, and its row with it.
        let box = { editor.enclosingScrollView?.frame.height ?? 0 }
        let boxBefore = box(), rowBefore = outline.rect(ofRow: ui.row(task.id)).height
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        for line in ["More.", "And more.", "And more again."] {
            await ui.key(.return)
            await ui.key(.return)
            await ui.type(line)
        }
        await check("once the user types, the editor no longer holds the keyboard", !editor.holdsFocus)
        await check("the box grows with its text, and its row with it", box() > boxBefore + Space.lg && outline.rect(ofRow: ui.row(task.id)).height > rowBefore + Space.lg,
              "box \(boxBefore) → \(box()), row \(rowBefore) → \(outline.rect(ofRow: ui.row(task.id)).height)")
        // ⌘B, ⌘I, ⌘K, a pasted address; the menus show whose keys they are (T-513).
        let editing = "Bold [b] on, Italic [i] on, Add Link [k] on, Quick Open… [] on, Open [] off"
        await check("while an editor has the keyboard, Format's items are on with ⌘B ⌘I ⌘K, which Quick Open and Open give up",
                    ui.menuKeys("Bold", "Italic", "Add Link", "Quick Open…", "Open") == editing, ui.menuKeys("Bold", "Italic", "Add Link", "Quick Open…", "Open"))
        editor.setSelectedRange((editor.string as NSString).range(of: "Second"))
        await ui.key("b", .command, code: 11)
        await check("Command-B marks the selection bold", editor.string.contains("**Second** line."), editor.string)
        await ui.key("b", .command, code: 11)
        await check("Command-B again takes the marks off", editor.string.contains("\nSecond line."), editor.string)
        await ui.key("i", .command, code: 34)
        await check("Command-I marks it italic, and doesn't open the task", editor.string.contains("_Second_ line.") && model.modal == nil, editor.string)
        await ui.key("i", .command, code: 34)
        Pasteboard.copy("https://example.com/plan")
        editor.setSelectedRange((editor.string as NSString).range(of: "Second"))
        await ui.key("k", .command, code: 40)
        await check("Command-K links the selection to a copied address, Quick Open staying shut",
                    editor.string.contains("[Second](https://example.com/plan) line.") && AppDelegate.shared?.quickOpenPanel.isVisible != true, editor.string)
        AppDelegate.shared?.quickOpenPanel.dismiss()
        // `T-` and `[[` complete: the list's rows, and what a pick puts in (T-368 item 6).
        if let coordinator = require("the description editor's coordinator", editor.delegate as? MarkdownEditor.Coordinator) {
            func rows() -> [String] { coordinator.textView(editor, completions: [], forPartialWordRange: editor.rangeForUserCompletion, indexOfSelectedItem: nil) }
            editor.setSelectedRange(NSRange(location: at("Last line.") + 10, length: 0))
            editor.insertText(" T-", replacementRange: editor.selectedRange())
            await check("`T-` starting a word opens the list", editor.justOpenedCompletion && editor.completionContext()?.0 == .task)
            // A list open here would hold the main thread until a key no background copy gets.
            await ui.settle(0.3)
            func listShows() -> Bool { NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Completion") } }
            if ui.window.isKeyWindow {
                // In front, the list shows as the user sees it, and Escape closes it, the text kept.
                await check("in a key window, `T-` shows the list", listShows())
                await ui.key(.escape)
                await check("Escape closes the list and keeps what was typed", !listShows() && editor.string.contains(" T-"), editor.string)
            } else {
                await check("a window that isn't key opens no list, which nothing could answer (T-1107)", !listShows())
                // The list opened as T-1107 found it, from a main-queue block: the watch names it and closes it.
                final class Seen { var what: String? }
                let seen = Seen()
                CompletionWatch.found = { seen.what = $0 }
                DispatchQueue.main.async { editor.complete(nil) }
                await ui.until(15 * Driver.slowdown) { seen.what != nil && !listShows() }
                CompletionWatch.found = CompletionWatch.failing
                await check("a list left open with nothing answering it fails by name and closes", seen.what?.contains("markdownEditing") == true && !listShows(),
                            seen.what ?? "never seen")
                await check("Escape to the list keeps what was typed", editor.string.contains(" T-"), editor.string)
            }
            editor.insertText("write", replacementRange: editor.selectedRange())
            let tasks = rows()
            await check("the tasks narrow by a word of their title", tasks.first == "T-\(task.id) Write it down", "\(tasks.prefix(3))")
            editor.insertCompletion(tasks.first ?? "", forPartialWordRange: editor.rangeForUserCompletion, movement: NSTextMovement.return.rawValue, isFinal: true)
            await check("a pick puts the task's key in, not its title", editor.string.contains("Last line. T-\(task.id)\n") || editor.string.hasSuffix("Last line. T-\(task.id)"),
                        editor.string)
            let target = model.addFile(title: "Completion target")
            editor.insertText(" [[completion", replacementRange: editor.selectedRange())
            let notes = rows()
            if let note = notes.first {
                editor.insertCompletion(note, forPartialWordRange: editor.rangeForUserCompletion, movement: NSTextMovement.return.rawValue, isFinal: true)
            }
            await check("`[[` lists HQ's files by their name; a pick closes the link", notes.first?.contains("Completion target") == true
                        && editor.string.contains("[[\(notes.first ?? "-")]]"), "\(notes.prefix(3))")
            editor.insertText(" T-", replacementRange: editor.selectedRange())
            _ = rows()
            let asked = editor.completionsAsked
            editor.insertCompletion("T-", forPartialWordRange: editor.rangeForUserCompletion, movement: NSTextMovement.cancel.rawValue, isFinal: true)
            await check("Escape keeps what was typed", editor.string.contains("]] T-"), editor.string)
            await check("the `T-` Escape puts back opens no list again", editor.completionsAsked == asked, "asked \(editor.completionsAsked - asked)")
            if let target { model.deleteFile(target.id) }
            editor.undoManager?.removeAllActions()
        }
        // A checkbox ticks on a click.
        model.undoManager?.removeAllActions()
        if let layout = editor.layoutManager, let container = editor.textContainer {
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: at("[ ] two"), length: 3), actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            let point = editor.convert(NSPoint(x: rect.midX + editor.textContainerOrigin.x, y: rect.midY + editor.textContainerOrigin.y), to: nil)
            if let click = require("a click event on the checkbox", ui.mouseDown(point, clicks: 1)) {
                let asked = editor.completionsAsked
                editor.mouseDown(with: click)
                await check("a click on a checkbox in the editor ticks it", editor.string.contains("- [x] two"), editor.string)
                await check("a checkbox ticked while the caret ends a `T-` opens no list", editor.completionsAsked == asked,
                            "asked \(editor.completionsAsked - asked)")
            }
        } else {
            fail("the editor's text layout")
        }
        await ui.key(.escape)
        await check("Escape saves what the editor wrote", model.task(task.id)?.body.contains("[Second](https://example.com/plan) line.") == true
              && model.editingDescription == nil, model.task(task.id)?.body ?? "-")
        // An editor that leaves the window takes its Undo steps along: they target its text, freed with it (T-1082).
        await ui.until { editor.window == nil }
        await endUndoGroup(model)
        let left = storage.string
        var undone = 0
        while undone < 4, model.undoManager?.canUndo == true {
            model.undoManager?.undo()
            undone += 1
        }
        await check("an editor gone from the window leaves no Undo step on its text", editor.window == nil && storage.string == left,
                    "\(undone) undone, its text now \(storage.string.prefix(40))")
        for _ in 0..<undone { model.undoManager?.redo() }
        await ui.settle(0.3)
        // Out of the editor, ⌘I opens the task and ⌘K Quick Open again (T-513).
        await ui.until { model.focusedTask == task.id && ui.window.firstResponder is TaskOutlineView }
        let resting = "Bold [] off, Italic [] off, Add Link [] off, Quick Open… [k] on, Open [i] on"
        await check("out of the editor, Format's items are off and Quick Open and Open have ⌘K and ⌘I back",
                    ui.menuKeys("Bold", "Italic", "Add Link", "Quick Open…", "Open") == resting, ui.menuKeys("Bold", "Italic", "Add Link", "Quick Open…", "Open"))
        await ui.key("i", .command, code: 34)
        await check("out of the editor, Command-I opens the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
        await ui.closeModal()
        await ui.key("k", .command, code: 40)
        await check("and Command-K opens Quick Open", AppDelegate.shared?.quickOpenPanel.isVisible == true)
        AppDelegate.shared?.quickOpenPanel.dismiss()
        await ui.settle(0.3)

        // A double-click edits at the spot: six lines, the fourth double-clicked.
        let lines = "Line one.\n\nLine two.\n\nLine three.\n\nLine four.\n\nLine five.\n\nLine six."
        let four = (lines as NSString).range(of: "Line four.")
        func onFour(_ responder: NSResponder?) -> Bool {
            guard let text = responder as? NSTextView else { return false }
            return NSLocationInRange(text.selectedRange().location, NSRange(location: four.location, length: four.length + 1))
        }
        model.setDescription(task.id, lines)
        await ui.settle(0.6)
        ui.show(row: ui.row(task.id), in: outline)
        if let host = require("the row's description host", ui.taskCell(task.id)?.descriptionHost) {
            host.scrollToVisible(host.bounds)
            let height = host.bounds.height - Space.xs - Space.md
            let point = host.convert(NSPoint(x: Space.xl, y: host.isFlipped ? Space.xs + height * 3.5 / 6 : host.bounds.height - Space.xs - height * 3.5 / 6), to: nil)
            // A plain double-click edits, as on a note; with ⌥ or ⌃ it doesn't (T-1150).
            for flags: NSEvent.ModifierFlags in [.option, .control] {
                if let double = require("a modified double-click event on the description", ui.mouseDown(point, clicks: 2, flags: flags)) {
                    let passed = coordinator.descriptionClick(double) != nil
                    await check("a double-click with \(flags == .option ? "⌥" : "⌃") on a description doesn't edit it", passed && model.editingDescription == nil,
                                "editing \(String(describing: model.editingDescription))")
                    if model.editingDescription != nil { await ui.key(.escape) }
                }
            }
            if let double = require("a double-click event on the description", ui.mouseDown(point, clicks: 2)) {
                let swallowed = coordinator.descriptionClick(double) == nil
                await check("a double-click on a description edits it at the spot (T-368)", swallowed && model.editingDescription == task.id && onFour(ui.window.firstResponder),
                      "caret \((ui.window.firstResponder as? NSTextView)?.selectedRange().location ?? -1) for \(four)")
                await ui.key(.escape)
                await ui.settle(0.5)
            }
            // A checkbox's second quick click is the checkbox's, not the description's (T-573).
            model.setDescription(task.id, "- [ ] one\n\n" + lines)
            await ui.settle(0.6)
            if let box = ui.anchor("checkbox:0"), let double = ui.mouseDown(box, clicks: 2) {
                await check("in the outline, the second of two quick clicks on a checkbox goes to the checkbox and edits nothing (T-573)",
                            coordinator.descriptionClick(double) != nil && model.editingDescription == nil, "editing \(String(describing: model.editingDescription))")
            } else {
                fail("the outline's description shows its checkbox")
            }
            await ui.click(ui.anchor("checkbox:0"), count: 2)
            await ui.settle(0.3)
            await check("a real double-click on a checkbox in the outline ticks and unticks it, and edits nothing (T-573)",
                        model.task(task.id)?.body.hasPrefix("- [ ] one") == true && model.editingDescription == nil,
                        "\(model.task(task.id)?.body.prefix(12) ?? ""), editing \(String(describing: model.editingDescription))")
            model.setDescription(task.id, lines)
            await ui.settle(0.4)
        } else {
            fail("the description shows under its row")
        }
        // In the task's window and in a note, the same.
        func catcher(_ view: NSView?) -> EditOnDoubleClick.CatcherView? {
            guard let view else { return nil }
            return (view as? EditOnDoubleClick.CatcherView) ?? view.subviews.lazy.compactMap(catcher).first
        }
        func doubleClick(fourthOf area: EditOnDoubleClick.CatcherView, in sheet: NSWindow) -> Bool {
            let point = area.convert(NSPoint(x: Space.xl, y: area.bounds.height * 3.5 / 6), to: nil)
            guard let event = ui.mouseEvent(.leftMouseDown, at: point, clicks: 2, in: sheet) else { return false }
            return area.take(event) == nil
        }
        func same(_ a: NSRect?, _ b: NSRect?) -> Bool {
            guard let a, let b else { return false }
            return abs(a.minX - b.minX) <= 0.5 && abs(a.maxY - b.maxY) <= 0.5 && abs(a.width - b.width) <= 0.5 && abs(a.height - b.height) <= 1
        }
        await ui.open(.task(task.id))
        if let sheet = ui.window.attachedSheet, let area = catcher(sheet.contentView) {
            let rendered = ui.anchorFrame("modal-description"), button = ui.anchorFrame("modal-edit-description")
            let swallowed = doubleClick(fourthOf: area, in: sheet)
            await check("a double-click on the description in the task's window edits it at the spot", swallowed && model.modalEditingDescription && onFour(sheet.firstResponder),
                  "caret \((sheet.firstResponder as? NSTextView)?.selectedRange().location ?? -1) for \(four)")
            await check("in the task's window only the text turns into the editor: same place, same size, Edit becomes Done where it was",
                  same(rendered, ui.anchorFrame("modal-description-editor")) && same(button, ui.anchorFrame("modal-edit-description")),
                  "\(String(describing: rendered)) → \(String(describing: ui.anchorFrame("modal-description-editor"))), button \(String(describing: button)) → \(String(describing: ui.anchorFrame("modal-edit-description")))")
            if let text = sheet.firstResponder as? NSTextView {
                text.setSelectedRange((text.string as NSString).range(of: "Line four"))
                await ui.key("b", .command, code: 11)
                await check("in the task's window, Command-B marks the selection bold (T-513)", text.string.contains("**Line four**."), text.string)
            }
            model.saveModalEdits()
        } else {
            fail("the task's window shows its description")
        }
        await ui.closeModal()
        if let file = model.addFile(title: "Notes to edit", body: lines) {
            await ui.open(.file(file.id))
            if let sheet = ui.window.attachedSheet, let area = catcher(sheet.contentView) {
                let rendered = ui.anchorFrame("file-text"), card = ui.anchorFrame("file-card")
                if let card, let rendered {
                    await check("a note's text sits on its card, 40 pt in, the card at most its readable width (T-470)",
                                card.width <= Metric.pageWidth + 0.5 && abs(rendered.minX - card.minX - Metric.noteInset) <= 0.5
                                && abs(card.maxX - rendered.maxX - Metric.noteInset) <= 0.5, "card \(card), text \(rendered)")
                } else {
                    fail("a note shows its card")
                }
                let swallowed = doubleClick(fourthOf: area, in: sheet)
                await check("a double-click on a note edits it at the spot", swallowed && model.editingFile == file.id && onFour(sheet.firstResponder),
                      "caret \((sheet.firstResponder as? NSTextView)?.selectedRange().location ?? -1) for \(four)")
                await check("in a note only the text turns into the editor: its byline and title stay, the text in the same place and size",
                      same(rendered, ui.anchorFrame("file-editor")) && same(card, ui.anchorFrame("file-card")),
                      "\(String(describing: rendered)) → \(String(describing: ui.anchorFrame("file-editor"))), card \(String(describing: card)) → \(String(describing: ui.anchorFrame("file-card")))")
                if let text = sheet.firstResponder as? NSTextView {
                    text.setSelectedRange((text.string as NSString).range(of: "Line four"))
                    await ui.key("i", .command, code: 34)
                    await check("in a note, Command-I marks the selection italic and opens nothing (T-513)",
                                text.string.contains("_Line four_.") && model.modal == .file(file.id), text.string)
                    await check("a note's editor grows with its text, with no scroll bar of its own (T-523)",
                                text.enclosingScrollView?.hasVerticalScroller == false, "scroller \(String(describing: text.enclosingScrollView?.verticalScroller))")
                    // Leaving it saves and ends it, as a task description's (T-1150).
                    await leaveEditor(ui)
                    await check("leaving a note's editor saves it and ends the edit",
                                model.editingFile == nil && model.fileBody(file.id)?.contains("_Line four_.") == true,
                                "editing \(String(describing: model.editingFile))")
                    // Cancel, a real click, still drops what was typed.
                    model.beginFileEdit(file.id)
                    await ui.until { (sheet.firstResponder as? NSTextView)?.isEditable == true }
                    await typeInSheet(ui, " Dropped.")
                    await ui.click(ui.anchor("file-cancel"), inSheet: true)
                    await check("Cancel drops a note's changes", model.editingFile == nil && model.fileBody(file.id)?.contains("Dropped.") == false,
                                model.fileBody(file.id) ?? "no body")
                }
                model.editingFile = nil
                await ui.settle(0.5)
                let narrow = ui.anchorFrame("file-card")?.width ?? 0
                model.showBlockControls = true
                await check("Widen sits in the note card's top-right corner, as Expand in a block's (T-523)",
                            ui.anchorFrame("note-width").map { button in ui.anchorFrame("file-card").map { $0.contains(button) && $0.maxX - button.maxX <= Space.sm + 0.5 } ?? false } ?? false,
                            "card \(String(describing: ui.anchorFrame("file-card"))), button \(String(describing: ui.anchorFrame("note-width")))")
                await ui.click(ui.anchor("note-width"), inSheet: true)
                // In a sheet narrower than the card, the card already takes the column: Widen keeps it there.
                func widened() -> Bool {
                    let wide = ui.anchorFrame("file-card")?.width ?? 0
                    return wide > Metric.pageWidth + 0.5 || (narrow < Metric.pageWidth - 0.5 && abs(wide - narrow) <= 0.5)
                }
                await check("Widen takes a note's card past its readable width, remembered (T-523)", model.settings.wideNotes && widened(),
                            "\(narrow) → \(String(describing: ui.anchorFrame("file-card")))")
                await ui.click(ui.anchor("note-width"), inSheet: true)
                await check("and Narrow brings it back", !model.settings.wideNotes && abs((ui.anchorFrame("file-card")?.width ?? 0) - narrow) <= 0.5,
                            "\(narrow) → \(String(describing: ui.anchorFrame("file-card")))")
                model.showBlockControls = false
            } else {
                fail("a note's window shows its text")
            }
            model.closeModal()
            model.deleteFile(file.id)
        }
        await ui.settle(0.4)
        model.deleteTasks([task.id])

        // Every place markdown is written is the same editor (T-469 item 8): New Task's description continues a list.
        model.beginTask(.todo)
        let field = await ui.found { ui.inSheet(MarkdownEditor.EditorTextView.self) }
        if let sheet = ui.window.attachedSheet, let field {
            sheet.makeFirstResponder(field)
            field.insertText("- one", replacementRange: field.selectedRange())
            field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            await check("New Task's description is the markdown editor: Return continues a list", field.string == "- one\n- ", field.string.debugDescription)
        } else {
            fail("New Task's description is the markdown editor")
        }
        await ui.closeModal()
    }
}
