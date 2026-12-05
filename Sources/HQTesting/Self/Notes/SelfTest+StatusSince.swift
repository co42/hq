import Foundation
import HQKit
@testable import HQCore

/// T-934, T-1120: when a task moved into its status, in its note's key for that status (`todo`, `backlog`, `doing`, `done`):
/// stamped wherever its status changes and on a new task, dropped when it leaves it, never by a note edited by hand.
extension SelfTest {
    static func statusSinceChecks(_ model: AppModel) async {
        guard let task = model.addTask(status: .todo, title: "Status since"),
              let doing = model.addTask(status: .doing, title: "Doing from the start"),
              let later = model.addTask(status: .backlog, title: "In the backlog from the start") else {
            return check("tasks for the status-since checks", false)
        }
        func note(_ id: Int) -> FrontMatter {
            model.flushNoteWrites()
            return FrontMatter(model.task(id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? "")
        }
        func recent(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSinceNow) < 60 } ?? false }
        /// The note has its status's key and no other status's.
        func keys(_ id: Int) -> [String] { ["todo", "backlog", "doing", "done"].filter { note(id).has($0) } }
        for (item, status) in [(task, "todo"), (doing, "doing"), (later, "backlog")] {
            check("a new \(status) task takes the time in its note's \(status) key, and no other", recent(model.task(item.id)?.since)
                  && keys(item.id) == [status], note(item.id).text)
        }

        await undoStep(model)
        model.setStatus(task.id, .doing)
        check("moved to doing in HQ, it takes the time and its todo key goes", recent(model.task(task.id)?.doing) && keys(task.id) == ["doing"],
              note(task.id).text)
        let threeDays = Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now
        // The note keeps the minute.
        func near(_ date: Date?) -> Bool { date.map { abs($0.timeIntervalSince(threeDays)) < 60 } ?? false }
        model.changeTask(task.id, "Seed") { $0.doing = threeDays }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        check("a day count: 3 days back reads 3, from midnight", model.task(task.id)?.daysInStatus(at: .now)?.days == 3
              && model.task(task.id)?.daysInStatus(at: tomorrow)?.days == 4,
              "\(String(describing: model.task(task.id)?.daysInStatus(at: .now)))")
        check("its row's age and words", model.task(task.id).flatMap { TaskAge($0, today: model.today) }.map {
            $0.short == "3d" && $0.words == "Doing since " + RowDate.day(threeDays, now: .now)
        } ?? false, "\(String(describing: model.task(task.id).flatMap { TaskAge($0, today: model.today) }))")
        await undoStep(model)
        model.setStatus(task.id, .todo)
        check("leaving doing drops its key; todo takes the time", model.task(task.id)?.doing == nil && recent(model.task(task.id)?.todo)
              && keys(task.id) == ["todo"], note(task.id).text)
        model.undoManager?.undo()
        check("Undo puts it back doing with its date, not a new one", model.task(task.id)?.status == .doing
              && near(model.task(task.id)?.doing) && model.task(task.id)?.todo == nil && keys(task.id) == ["doing"],
              "\(String(describing: model.task(task.id)?.doing)) \(note(task.id).text)")
        model.changeTask(task.id, "Rename") { $0.title = "Status since, renamed" }
        check("another edit keeps the date", near(model.task(task.id)?.doing))

        model.toggleBacklog([task.id])
        check("the Backlog toggle stamps backlog", recent(model.task(task.id)?.backlog) && keys(task.id) == ["backlog"], note(task.id).text)
        model.setStatus(task.id, .done)
        check("done takes the time and its words say Done on", recent(model.task(task.id)?.done) && keys(task.id) == ["done"]
              && model.task(task.id).flatMap { TaskAge($0, today: model.today) }?.words.hasPrefix("Done on ") == true, note(task.id).text)

        // Through hq: the same stamps.
        _ = agent("task move", ["task": task.key, "status": "todo"])
        check("hq task move todo takes the time", recent(model.task(task.id)?.todo) && keys(task.id) == ["todo"], note(task.id).text)
        _ = agent("task move", ["task": task.key, "status": "doing"])
        check("hq task move doing takes the time too", recent(model.task(task.id)?.doing))

        // Notes typed by hand in Obsidian: no date of their own. A doing one shows nothing; a todo one counts from the day it was
        // made, even with a key left from another status, and says so.
        if let folder = require("the task's folder", model.task(task.id)?.path.map({ URL(fileURLWithPath: $0).deletingLastPathComponent() })) {
            let id = model.nextTaskID
            let typed = folder.appending(path: "T-\(id).md")
            try? "---\ntitle: Typed by hand\nstatus: doing\norder: 99\n---\n".write(to: typed, atomically: true, encoding: .utf8)
            let old = folder.appending(path: "T-\(id + 1).md")
            try? "---\ntitle: Old todo\nstatus: todo\ndoing: 2026-11-01T10:00\norder: 100\ncreated: 2026-11-20\n---\n"
                .write(to: old, atomically: true, encoding: .utf8)
            model.rescanVault()
            await expect("a note set to doing by hand reads as doing, with no date", model.task(id)?.status == .doing
                         && model.task(id)?.since == nil && model.task(id)?.daysInStatus(at: .now) == nil,
                         "\(String(describing: model.task(id)))")
            let created = NoteDate.parse("2026-11-20") ?? .now
            await expect("an undated todo note counts from created, its words say Created", model.task(id + 1).map {
                $0.since == nil && $0.daysInStatus(at: .now)?.fromCreated == true
                    && TaskAge($0, today: model.today)?.words == "Created " + RowDate.day(created, now: .now)
            } ?? false, "\(String(describing: model.task(id + 1)))")
            model.deleteTasks([id, id + 1])
        }
        model.deleteTasks([task.id, doing.id, later.id])
    }
}
