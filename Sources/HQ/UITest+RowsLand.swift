import AppKit
import HQKit

/// Changes sessions make through the socket in quick succession land every row on its place, with motion and on a busy
/// main thread (T-954).
extension UITest {
    static func rowsLand(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self) else { return await check("the outline is on the page", false) }
        model.folded = []
        model.search = ""
        guard let below = model.addTask(status: .doing, title: "The story below"),
              model.addSubtask(to: below.id, title: "A step below") != nil,
              let story = model.addTask(status: .doing, title: "A story above"),
              model.addSubtask(to: story.id, title: "Its first step") != nil,
              let step = model.addSubtask(to: story.id, title: "Its second step") else { return await check("two stories to look at", false) }
        await endUndoGroup(model)
        await ui.settle(0.6)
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
                let logged = AppLog.written["outline.log", default: 0]
                // A busy main thread, as with many sessions: AppKit's slide and the outline's watch wait their turn.
                let load = busy ? Timer(timeInterval: 0.02, repeats: true) { _ in Thread.sleep(forTimeInterval: 0.07) } : nil
                if let load { RunLoop.main.add(load, forMode: .common) }
                for change in changes {
                    change()
                    try? await Task.sleep(for: .seconds(0.05))
                }
                try? await Task.sleep(for: .seconds(busy ? 0.8 : 0))
                load?.invalidate()
                await ui.settle(0.8)
                let broken = outline.brokenRows()
                if !broken.isEmpty || AppLog.written["outline.log", default: 0] != logged {
                    off.append("\(name)\(busy ? ", busy" : ""): \(broken.prefix(2))")
                }
                model.unblock(step.id)
                for top in model.taskTree.top() where top != story.id && top != below.id { model.deleteTasks(model.taskTree.subtree(of: top), tell: false) }
                await endUndoGroup(model)
                await ui.settle(0.6)
            }
        }
        await check("changes that come in while the rows slide, idle or busy, land every row on its place", off.isEmpty, off.joined(separator: "; "))
    }
}
