import Foundation
import HQKit

/// T-934: when a task last moved to doing, in its note's `doing` key: stamped wherever its status changes, dropped when it
/// leaves doing, never by a note edited by hand; tasks from before take it once from hq's log.
extension SelfTest {
    static func doingSinceChecks(_ model: AppModel) async {
        guard let task = model.addTask(status: .todo, title: "Doing since"),
              let doing = model.addTask(status: .doing, title: "Doing from the start") else {
            return check("tasks for the doing-since checks", false)
        }
        func note(_ id: Int) -> FrontMatter {
            model.flushNoteWrites()
            return FrontMatter(model.task(id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? "")
        }
        func recent(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSinceNow) < 60 } ?? false }
        check("a task made doing takes the time in its note's doing key", recent(model.task(doing.id)?.doing) && note(doing.id).has("doing"),
              note(doing.id).text)
        check("a todo task has none", model.task(task.id)?.doing == nil && !note(task.id).has("doing"))

        await undoStep(model)
        model.setStatus(task.id, .doing)
        check("moved to doing in HQ, it takes the time", recent(model.task(task.id)?.doing) && note(task.id).string("doing") != nil, note(task.id).text)
        let threeDays = Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now
        // The note keeps the minute.
        func near(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSince(threeDays)) < 60 } ?? false }
        model.changeTask(task.id, "Seed") { $0.doing = threeDays }
        check("a day count: 3 days back reads 3, from midnight", model.task(task.id)?.daysDoing(at: .now) == 3
              && model.task(task.id)?.daysDoing(at: Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now) == 4,
              "\(String(describing: model.task(task.id)?.daysDoing(at: .now)))")
        await undoStep(model)
        model.setStatus(task.id, .todo)
        check("leaving doing drops the key", model.task(task.id)?.doing == nil && !note(task.id).has("doing"), note(task.id).text)
        model.undoManager?.undo()
        check("Undo puts it back doing with its date, not a new one", model.task(task.id)?.status == .doing
              && near(model.task(task.id)?.doing) && model.task(task.id)?.daysDoing(at: .now) == 3,
              "\(String(describing: model.task(task.id)?.doing))")
        model.changeTask(task.id, "Rename") { $0.title = "Doing since, renamed" }
        check("another edit keeps the date", near(model.task(task.id)?.doing))

        // Through hq: the same stamp, and its log entry is what fills tasks from before the key.
        _ = agent("task move", ["task": task.key, "status": "todo"])
        _ = agent("task move", ["task": task.key, "status": "doing"])
        check("hq task move doing takes the time too", recent(model.task(task.id)?.doing))
        let logged = TaskEditLog.shared.lastMoveToDoing(task.id)
        model.tasks = model.tasks.map { var item = $0; if item.id == task.id { item.doing = nil }; return item }
        Prefs.defaults.removeObject(forKey: AppModel.doingFilledKey)
        model.fillDoingFromLog()
        check("a doing task without the key takes its last move to doing from hq's log, once", logged != nil
              && model.task(task.id)?.doing == logged && Prefs.defaults.bool(forKey: AppModel.doingFilledKey),
              "\(String(describing: logged)) / \(String(describing: model.task(task.id)?.doing))")
        model.tasks = model.tasks.map { var item = $0; if item.id == task.id { item.doing = nil }; return item }
        model.fillDoingFromLog()
        check("and only once", model.task(task.id)?.doing == nil)

        // A note set to doing by hand in Obsidian: read as doing, with no date and so no days.
        if let folder = model.task(task.id)?.path.map({ URL(fileURLWithPath: $0).deletingLastPathComponent() }) {
            let id = model.nextTaskID
            let url = folder.appending(path: "T-\(id).md")
            try? "---\ntitle: Typed by hand\nstatus: doing\norder: 99\n---\n".write(to: url, atomically: true, encoding: .utf8)
            model.rescanVault()
            await expect("a note set to doing by hand reads as doing, with no date", model.task(id)?.status == .doing
                         && model.task(id)?.doing == nil && model.task(id)?.daysDoing(at: .now) == nil,
                         "\(String(describing: model.task(id)))")
            model.deleteTasks([id])
        }
        model.deleteTasks([task.id, doing.id])
    }
}
