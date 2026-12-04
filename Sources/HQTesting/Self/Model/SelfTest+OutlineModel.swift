import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// The outline's and the editor's rules with no event, focus or pixel to need a window: moves past hidden tasks, links
/// and moves in a story, `#` completion, the markdown editor's lists and marks, a PR chip's glyph.
extension SelfTest {
    static func outlineModelChecks(_ model: AppModel) async {
        await hiddenSiblingChecks(model)
        await storyMoveChecks(model)
        hashWordChecks()
        editorListChecks()
        prMarkChecks()
    }

    /// Polls until `ok` holds, at most `seconds`: the page's outline catches up with the model a moment later.
    private static func until(_ seconds: Double = 3, _ ok: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(seconds)
        while !ok() && Date.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// T-479: a task the Done toggle hides is stepped over, as the outline showing it sees it: ⇧→ goes under the shown task
    /// above, ⇧↑ past it.
    private static func hiddenSiblingChecks(_ model: AppModel) async {
        let (showDone, filter, search, taskSearch, folded) = (model.showDone, model.projectFilter, model.search, model.taskSearch, model.folded)
        model.projectFilter = .all
        model.search = ""
        model.taskSearch = ""
        model.folded = []
        guard let new = model.addTask(status: .todo, title: "Steps over a hidden one"),
              let hidden = model.addTask(status: .todo, title: "Hidden by the Done toggle"),
              let shown = model.addTask(status: .todo, title: "Shown above it") else { return check("tasks for the hidden-sibling checks", false) }
        model.showDone = false
        model.setStatus(hidden.id, .done)
        await undoStep(model)
        let ready = { OutlineCoordinator.owner(of: new.id).map { $0.shows(new.id) && $0.shows(shown.id) && !$0.shows(hidden.id) } == true }
        await until { ready() }
        if require("the page's outline showing the tasks, the done one hidden", ready() ? OutlineCoordinator.owner(of: new.id) : nil) != nil {
            model.indentTasks([new.id])
            check("with the task above hidden by the Done toggle, Shift-Right indents under the shown one", model.taskTree.parent(of: new.id) == shown.id,
                  "parent \(String(describing: model.taskTree.parent(of: new.id)))")
            await undoStep(model)
            model.undoManager?.undo()
            await until { model.taskTree.parent(of: new.id) == nil && OutlineCoordinator.owner(of: new.id)?.shows(new.id) == true }
            model.shiftTasks([new.id], by: -1)
            let top = model.taskTree.top()
            check("and Shift-Up moves it past the shown task above, not only the hidden one",
                  top.firstIndex(of: new.id).map { top.dropFirst($0).prefix(3) == [new.id, shown.id, hidden.id] } == true, "\(top.prefix(4))")
        }
        model.deleteTasks([new.id, hidden.id, shown.id])
        (model.showDone, model.projectFilter, model.search, model.taskSearch, model.folded) = (showDone, filter, search, taskSearch, folded)
        await undoStep(model)
    }

    /// A story's order stays the user's through links; siblings move together; in a task's window, moves keep its subtasks.
    private static func storyMoveChecks(_ model: AppModel) async {
        guard let goal = model.addTask(status: .todo, title: "Ship the story"),
              let first = model.addSubtask(to: goal.id, title: "First step"),
              let second = model.addSubtask(to: goal.id, title: "Second step"),
              let third = model.addSubtask(to: goal.id, title: "Third step") else { return check("a story for the move checks", false) }
        await undoStep(model)
        model.addLink(third.id, .blockedBy, first.id)
        model.addLink(second.id, .after, first.id)
        check("the order stays the user's: neither link moved a task",
              model.taskTree.children(of: goal.id) == [first.id, second.id, third.id], "\(model.taskTree.children(of: goal.id))")
        await undoStep(model)
        model.shiftTasks([second.id, third.id], by: -1)
        check("siblings moved up together keep their order", model.taskTree.children(of: goal.id) == [second.id, third.id, first.id],
              "\(model.taskTree.children(of: goal.id))")
        await undoStep(model)
        model.open(.task(goal.id))
        if let top = require("the story's first subtask", model.taskTree.children(of: goal.id).first) {
            model.outdentTasks([top])
            model.shiftTasks([top], by: -1)
            check("in a task's window, ⇧← and ⇧↑ never take a subtask out of it", model.taskTree.parent(of: top) == goal.id && model.modal == .task(goal.id),
                  "parent \(String(describing: model.taskTree.parent(of: top)))")
        }
        model.closeModal()
        model.deleteTasks([goal.id])
        await undoStep(model)
    }

    /// `#` in a title lists what the word after it can become.
    private static func hashWordChecks() {
        let editor = NSTextView()
        editor.string = "Fix #rev"
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        let word = OutlineCoordinator.hashWord(in: editor)
        check("the word after # is completed", word?.text == "rev" && word?.range == NSRange(location: 5, length: 3), "\(String(describing: word))")
        editor.string = "Fix PR#418"
        editor.setSelectedRange(NSRange(location: 10, length: 0))
        check("# inside a word isn't", OutlineCoordinator.hashWord(in: editor) == nil)
    }

    /// The markdown editor off screen, its commands as its keys send them: lists continue, end and nest; a typed mark wraps
    /// a selection; an address pasted over words links them.
    private static func editorListChecks() {
        final class Left { var tabbed = false }
        let left = Left()
        let coordinator = MarkdownEditor.Coordinator(MarkdownEditor(text: .constant(""), onTab: { _ in left.tabbed = true }))
        let editor = MarkdownEditor.EditorTextView()
        editor.delegate = coordinator
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.string = "First line.\n\n- one\n- half\n- [ ] two\n\nMore.\nLast line."
        func at(_ needle: String) -> Int { (editor.string as NSString).range(of: needle).location }
        func caret(after needle: String) { editor.setSelectedRange(NSRange(location: at(needle) + (needle as NSString).length, length: 0)) }
        func type(_ text: String) { editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }

        caret(after: "- [ ] two")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        check("a checkbox item's next one has a checkbox", editor.string.contains("- [ ] two\n- [ ] \n"), editor.string)
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        check("Return on an empty item ends the list", editor.string.contains("- [ ] two\n\n\nMore.") && !left.tabbed, editor.string)
        caret(after: "- half")
        editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        check("Tab nests a list item, the editor keeping the keyboard", editor.string.contains("\n  - half") && !left.tabbed, editor.string)
        editor.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        check("Shift-Tab takes it back out", editor.string.contains("\n- half") && !left.tabbed, editor.string)

        editor.setSelectedRange((editor.string as NSString).range(of: "First"))
        type("*")
        type("*")
        check("a mark typed over a selection wraps it, again doubles it, the words still selected",
              editor.string.contains("**First** line.") && (editor.string as NSString).substring(with: editor.selectedRange()) == "First", editor.string)
        editor.setSelectedRange(NSRange(location: at("More.") + 5, length: 0))
        type("_")
        check("with nothing selected, a mark is just typed", editor.string.contains("More._\n"), editor.string)

        Pasteboard.copy("https://example.com/plan")
        editor.setSelectedRange((editor.string as NSString).range(of: "Last"))
        editor.paste(nil)
        check("an address pasted over words links them", editor.string.contains("[Last](https://example.com/plan) line."), editor.string)
    }

    /// T-945: a PR chip's one glyph, per state: its checks while they run or failed, else its review; a draft's dashed circle.
    private static func prMarkChecks() {
        let gh = "https://github.com/acme/"
        let states: [(url: String, icon: KitIcon, color: NSColor)] = [
            (gh + "image-sync/pull/82", .workingRing, Ink.motion.mark.ns),
            (gh + "static-cdn/pull/520", .checkFailed, Ink.danger.mark.ns),
            (gh + "image-sync/pull/81", .reviewWaiting, Ink.secondaryText.ns),
            (gh + "static-cdn/pull/512", .reviewWaiting, Ink.attention.mark.ns),
            (gh + "registry/pull/436", .reviewWaiting, Ink.attention.mark.ns),
            (gh + "registry/pull/418", .reviewApproved, Ink.success.mark.ns),
            (gh + "image-sync/pull/80", .reviewChanges, Ink.danger.mark.ns),
            (gh + "infra-secrets/pull/44", .pending, Ink.secondaryText.ns),
        ]
        let items = GitHubService.fixture()?.items ?? []
        func mark(_ url: String) -> (icon: KitIcon, color: NSColor)? {
            items.first { $0.url == url }.flatMap { PRMark.mark(PRStanding($0, dismissedAt: nil)) }
        }
        let wrong = states.filter { want in mark(want.url).map { $0.icon != want.icon || $0.color != want.color } ?? true }
        check("a PR chip's one glyph: checks running or failed, else waiting for review (orange when for the user), approved, changes requested; a draft's dashed circle",
              wrong.isEmpty, wrong.map { "#\($0.url.split(separator: "/").last ?? ""): \(String(describing: mark($0.url)?.icon))" }.joined(separator: ", "))
    }
}
