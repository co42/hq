import AppKit
import HQKit
@testable import HQCore

/// Changes sessions make through the socket in quick succession land every row on its place, with motion and on a busy
/// main thread (T-954).
extension UITest {
    static func rowsLand(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline else { return fail("the outline is on the page") }
        model.settings.folded = []
        model.search = ""
        guard let below = model.addTask(status: .doing, title: "The story below"),
              model.addSubtask(to: below.id, title: "A step below") != nil,
              let story = model.addTask(status: .doing, title: "A story above"),
              model.addSubtask(to: story.id, title: "Its first step") != nil,
              let step = model.addSubtask(to: story.id, title: "Its second step") else { return fail("two stories to look at") }
        await endUndoGroup(model)
        await ui.settle(0.6)
        // The rows in view: off it, AppKit makes no row views and there is nothing to judge.
        ui.show(row: ui.row(story.id, in: outline), in: outline)
        await ui.settle(0.3)
        var views = 0
        outline.enumerateAvailableRowViews { _, _ in views += 1 }
        guard views > 2 else { return fail("the stories' rows in view, to judge", "\(views) row views") }
        await slidesFromWhereItWas(model, ui, outline, below: below.id)
        // As seen in real use: a task added at the top, then two of its own; a step blocked and described while a task
        // comes in at the top.
        let sequences: [(String, [() -> Void])] = [
            ("a task at the top, then two subtasks of its own", [
                { _ = model.addTask(status: .todo, title: "A new task") },
                { if let new = model.taskTree.top().first { _ = model.addSubtask(to: new, title: "Its part") } },
                { if let new = model.taskTree.top().first { _ = model.addSubtask(to: new, title: "Its other part") } },
            ]),
            ("a step blocked and described while a task comes in at the top", [
                { _ = model.addTask(status: .doing, title: "Another new task") },
                { model.block(step.id, reason: "Waiting on a long answer from a team that takes its time") },
                { model.setDescription(step.id, "Changed while the rows slide.") },
            ]),
        ]
        var off: [String] = []
        for (name, changes) in sequences {
            for busy in [false, true] {
                // A busy main thread, as with many sessions.
                let load = busy ? Timer(timeInterval: 0.02, repeats: true) { _ in Thread.sleep(forTimeInterval: 0.07) } : nil
                if let load { RunLoop.main.add(load, forMode: .common) }
                // Rows land at once: each is on its place right after each change, mid-motion too (T-954).
                func look(_ when: String) {
                    outline.layoutSubtreeIfNeeded()
                    let broken = outline.brokenRows()
                    if !broken.isEmpty { off.append("\(name)\(busy ? ", busy" : ""), \(when): \(broken.prefix(2))") }
                }
                for (index, change) in changes.enumerated() {
                    change()
                    await ui.wait(0.05)
                    look("after change \(index + 1)")
                }
                await ui.wait(busy ? 0.8 : 0)
                load?.invalidate()
                look("at the end")
                await ui.settle(0.8)
                model.unblock(step.id)
                for top in model.taskTree.top() where top != story.id && top != below.id { model.deleteTasks(model.taskTree.subtree(of: top), tell: false) }
                await endUndoGroup(model)
                await ui.settle(0.6)
            }
        }
        await check("changes that come in while the rows slide, idle or busy, land every row on its place at once", off.isEmpty, off.joined(separator: "; "))
        await untrackedRowsGo(model, ui, outline, below: below.id)
    }

    /// A task added at the top: the row below is already on its new place, drawn sliding from where it was (T-954).
    private static func slidesFromWhereItWas(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, below: Int) async {
        let before = ui.row(below, in: outline)
        guard before >= 0, outline.window?.occlusionState.contains(.visible) == true else {
            return skip("a row slides from where it was", because: "the window isn't on screen: its rows take no motion (covered by \(Snapshot.coveredBy(ui.window)); \(Snapshot.whyNoCapture(ui.window)))")
        }
        let top = outline.rect(ofRow: before).minY
        // The motion ten times slower, so the look lands inside it.
        outline.layer?.speed = 0.1
        defer { outline.layer?.speed = 1 }
        guard let added = model.addTask(status: .todo, title: "A task that pushes the rows down") else { return fail("a task to add") }
        await ui.until(1) { ui.row(below, in: outline) >= 0 && outline.rect(ofRow: ui.row(below, in: outline)).minY != top }
        // The motion starts at the outline's next layout.
        await ui.wait(0.1)
        let row = ui.row(below, in: outline)
        let now = row >= 0 ? outline.rect(ofRow: row).minY : top
        let layer = row >= 0 ? outline.rowView(atRow: row, makeIfNecessary: false)?.layer : nil
        let want = outline.convertToLayer(NSPoint(x: 0, y: top)).y - outline.convertToLayer(NSPoint(x: 0, y: now)).y
        let shown = layer?.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat ?? 0
        await check("a task added at the top: the row below is on its new place, drawn sliding down from where it was",
                    now != top && outline.brokenRows().isEmpty && want != 0 && shown * want > 0 && abs(shown) <= abs(want) + 0.5,
                    "from \(top) to \(now), drawn \(shown) of \(want) off")
        outline.layer?.speed = 1
        model.deleteTasks([added.id], tell: false)
        await endUndoGroup(model)
        await ui.settle(0.6)
    }

    /// A row view the outline no longer tracks goes at its next layout, unless a drag still holds it: then once it ends
    /// (T-960).
    private static func untrackedRowsGo(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, below: Int) async {
        guard let coordinator = outline.coordinator else { return fail("the outline's coordinator") }
        func plant() -> NSTableRowView {
            let row = NSTableRowView(frame: NSRect(x: 0, y: outline.bounds.maxY, width: outline.bounds.width, height: 44))
            outline.addSubview(row)
            return row
        }
        var left = plant()
        outline.tile()
        await check("a row view the outline doesn't track goes at its next layout", left.superview == nil)
        coordinator.dragBegan([below])
        left = plant()
        outline.tile()
        await check("while a drag holds the rows, it stays", left.superview === outline)
        coordinator.dragEnded()
        await check("and goes once the drag ends", left.superview == nil)
        guard let gone = model.addSubtask(to: below, title: "A step that goes") else { return fail("a step to delete") }
        await endUndoGroup(model)
        await ui.settle(0.6)
        model.deleteTasks([gone.id], tell: false)
        await check("a row that goes leaves no row view behind", outline.untrackedRowViews.isEmpty, "\(outline.untrackedRowViews.map(\.frame))")
        // A row found off its place is a defect: put back by a reload, and outline.log says what was off (T-954).
        let repairs = OutlineCoordinator.repairs
        var shown: (id: Int, card: NSView)?
        outline.enumerateAvailableRowViews { rowView, row in
            if shown == nil, let id = coordinator.task(atRow: row), let card = rowView.view(atColumn: 1) as? TaskCell { shown = (id, card) }
        }
        guard let shown = require("a card on screen", shown) else { return }
        AppLog.expected.append("outline: rows off their place after a change: T-\(shown.id) card hidden")
        shown.card.isHidden = true
        outline.verifyAtLayout()
        await check("a row found off its place is put back, and outline.log names it",
                    outline.brokenRows().isEmpty && OutlineCoordinator.repairs == repairs + 1 && AppLog.expected.isEmpty,
                    "\(outline.brokenRows().prefix(2)), \(OutlineCoordinator.repairs - repairs) repairs, expected left \(AppLog.expected)")
        AppLog.expected = []
    }
}
