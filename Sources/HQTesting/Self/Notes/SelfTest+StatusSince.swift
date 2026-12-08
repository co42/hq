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
        let age = model.task(task.id).flatMap { TaskAge($0, now: .now) }
        let words: String = "Doing for 3 days, since " + RowDate.day(threeDays, now: .now) + " at "
        let made: String = "Created today, " + RowDate.day(.now, now: .now)
        check("its row's age and words: “3d”, “Doing for 3 days, since …” then when it was made",
              age?.short == "3d" && age?.words.hasPrefix(words) == true && age?.created == made, "\(String(describing: age))")
        check("a day later it reads “4d”", model.task(task.id).flatMap { TaskAge($0, now: tomorrow) }?.short == "4d")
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
        // Made and moved within one minute, it reads as done since it was made, as its note does.
        check("done takes the time and its words say Done … ago", recent(model.task(task.id)?.done) && keys(task.id) == ["done"]
              && model.task(task.id).flatMap { TaskAge($0, now: .now) }?.words.hasPrefix("Done less than a minute ago, ") == true,
              "\(String(describing: model.task(task.id).flatMap { TaskAge($0, now: .now) })) \(note(task.id).text)")

        // Through hq: the same stamps.
        _ = agent("task move", ["task": task.key, "status": "todo"])
        check("hq task move todo takes the time", recent(model.task(task.id)?.todo) && keys(task.id) == ["todo"], note(task.id).text)
        _ = agent("task move", ["task": task.key, "status": "doing"])
        check("hq task move doing takes the time too", recent(model.task(task.id)?.doing))

        // Notes typed by hand in Obsidian: no date of their own, even with a key left from another status. The scan that reads one
        // dates it from its note's date, in its note.
        if let folder = require("the task's folder", model.task(task.id)?.path.map({ URL(fileURLWithPath: $0).deletingLastPathComponent() })) {
            let id = model.nextTaskID
            let typed = folder.appending(path: "T-\(id).md")
            try? "---\ntitle: Typed by hand\nstatus: doing\norder: 99\n---\n".write(to: typed, atomically: true, encoding: .utf8)
            let old = folder.appending(path: "T-\(id + 1).md")
            try? "---\ntitle: Old todo\nstatus: todo\ndoing: 2026-11-01T10:00\norder: 100\ncreated: 2026-11-20\n---\n"
                .write(to: old, atomically: true, encoding: .utf8)
            model.rescanVault()
            await expect("a note set to doing by hand is dated from its note's date by the scan, in its note", model.task(id)?.status == .doing
                         && recent(model.task(id)?.doing) && keys(id) == ["doing"], "\(String(describing: model.task(id))) \(note(id).text)")
            await expect("an undated todo note too, its old doing key ignored", recent(model.task(id + 1)?.todo)
                         && model.task(id + 1).flatMap { TaskAge($0, now: .now) }?.words.hasPrefix("Todo for less than a minute, since today") == true,
                         "\(String(describing: model.task(id + 1)))")
            model.deleteTasks([id, id + 1])
        }
        model.deleteTasks([task.id, doing.id, later.id])
        await readBackChecks(model)
        await datingChecks(model)
    }

    /// A task reads the same age and words once its note is read back from disk, as a relaunch or a rescan does.
    private static func readBackChecks(_ model: AppModel) async {
        guard let made = model.addTask(status: .doing, title: "Doing since it was made"),
              let moved = model.addTask(status: .todo, title: "Moved to doing a while ago"),
              let minute = NoteDate.parse("2026-12-01T10:00") else {
            return check("tasks for the read-back checks", false)
        }
        // Moved 45 seconds past a minute, judged 59 and a half minutes after that minute.
        model.changeTask(moved.id, "Move") { $0.set(status: .doing, now: minute.addingTimeInterval(45)) }
        model.flushNoteWrites()
        func pair(_ id: Int, at now: Date) -> (TaskAge?, TaskAge?) {
            let task = model.task(id)
            let read = task?.path.flatMap { Vault.task(at: URL(fileURLWithPath: $0), modified: .now) }
            return (task.flatMap { TaskAge($0, now: now) }, read.flatMap { TaskAge($0, now: now) })
        }
        let fresh = pair(made.id, at: .now.addingTimeInterval(120))
        check("read back, a task in its status since it was made still says so", fresh.0 != nil && fresh.0 == fresh.1
              && fresh.1?.words.contains("since it was created") == true && fresh.1?.created == nil, "\(String(describing: fresh))")
        let hour = pair(moved.id, at: minute.addingTimeInterval(3570))
        check("read back, 59 and a half minutes in its status reads “59m” as before", hour.0 != nil && hour.0 == hour.1 && hour.1?.short == "59m",
              "\(String(describing: hour))")
        // An older note: `created` a day, its status dated from it by the one-time dating.
        let old = Vault.task("---\ntitle: Old note\nstatus: todo\ntodo: \"2026-11-20T00:00\"\norder: 1\ncreated: 2026-11-20\n---\n",
                             at: URL(fileURLWithPath: "/tmp/T-90003.md"), modified: .now)
        check("an older note, its created a day and its status dated from it, still reads “since it was created”",
              old.flatMap { TaskAge($0, now: .now) }.map { $0.words.contains("since it was created") && $0.created == nil } == true,
              "\(String(describing: old.flatMap { TaskAge($0, now: .now) }))")
        model.deleteTasks([made.id, moved.id])
    }

    /// An undated task takes its last move in HQ's edit log, else `created`, the one time ever; then its note's date alone.
    private static func datingChecks(_ model: AppModel) async {
        check("after the launch scan, every task has a date for its status", model.tasks.allSatisfy { $0.since != nil },
              model.tasks.filter { $0.since == nil }.map(\.key).joined(separator: ", "))
        let made = Calendar.current.startOfDay(for: .now.addingTimeInterval(-17 * 86_400))
        let moved = TaskItem(id: 90_001, title: "Moved by hq", status: .doing, created: made, modified: .now)
        let never = TaskItem(id: 90_002, title: "Never moved", status: .backlog, created: made, modified: .now)
        var before = moved
        before.status = .todo
        let at = Date(timeIntervalSinceNow: -7200)
        let edits = [
            TaskEdit(at: at.addingTimeInterval(-600), session: nil, command: "task add", changes: [.init(id: moved.id, before: nil, after: before)]),
            TaskEdit(at: at, session: nil, command: "task move", changes: [.init(id: moved.id, before: before, after: moved)]),
            TaskEdit(at: at.addingTimeInterval(60), session: nil, command: "task edit", changes: [.init(id: moved.id, before: moved, after: moved)]),
        ]
        check("its last move into its status, from the edit log", AppModel.lastMove(of: moved, in: edits) == at)
        check("made in its status by hq: the time it was made", AppModel.lastMove(of: before, in: Array(edits.prefix(1))) == at.addingTimeInterval(-600))
        check("never moved by hq: none", AppModel.lastMove(of: never, in: edits) == nil)

        Prefs.statusesDated.value = false
        TaskEditLog.shared.record(command: "task move", session: nil, before: [before], after: [moved])
        let dated = model.datingStatuses([moved, never], complete: true)
        let doing = dated?.tasks.first { $0.id == moved.id }?.doing, backlog = dated?.tasks.first { $0.id == never.id }?.backlog
        check("the one-time dating: a task hq moved from the log, one it never moved from created", doing.map { abs($0.timeIntervalSinceNow) < 60 } == true
              && backlog == made && dated?.dated.count == 2, "\(String(describing: doing)) \(String(describing: backlog))")
        check("a task dated from created says so", dated?.tasks.first { $0.id == never.id }.flatMap { TaskAge($0, now: .now) }.map {
            $0.words == "Backlog for 2 weeks, since it was created, " + RowDate.day(made, now: .now) && $0.created == nil
        } == true)
        check("a complete scan ends the one-time dating, for good", Prefs.statusesDated.value)

        // From then on: the note's modification date alone, kept between created and now; hq dates its own moves, so the log's
        // last move is an older one into the same status.
        var edited = never
        edited.modified = made.addingTimeInterval(3 * 86_400)
        var again = moved
        again.modified = made.addingTimeInterval(5 * 86_400)
        var early = never
        early.modified = made.addingTimeInterval(-86_400)
        var late = never
        late.modified = .now.addingTimeInterval(3600)
        let now = Date.now
        let after = model.datingStatuses([again, edited], complete: true, now: now)
        check("after it, a task hq moved to doing, then set doing again in its note on day 5, takes day 5; another its note's date",
              after?.tasks.first { $0.id == moved.id }?.doing == again.modified && after?.tasks.first { $0.id == never.id }?.backlog == edited.modified,
              "\(String(describing: after?.tasks.first { $0.id == moved.id }?.doing))")
        check("a note's date before it was made reads created, one ahead of now reads now's minute",
              model.datingStatuses([early], complete: true, now: now)?.tasks.first?.backlog == made
              && model.datingStatuses([late], complete: true, now: now)?.tasks.first?.backlog == NoteDate.kept(now))
    }
}
