import Foundation
import HQKit

/// Every task has a date for its status (2026-12-07, Co). A note without one is dated, in its note, by the scan that reads it:
/// from its last status change in HQ's edit log; else, the one time ever, from `created` (the old tasks, which mostly never
/// moved); from then on, from the note's modification date, kept between `created` and now (a status set in Obsidian).
extension AppModel {
    /// The scan's tasks, each undated one dated, and those to write. Nil while the dating waits for the edit log.
    func datingStatuses(_ tasks: [TaskItem], complete: Bool, now: Date = .now) -> (tasks: [TaskItem], dated: [TaskItem])? {
        let once = !Prefs.statusesDated.value
        guard tasks.contains(where: { $0.since == nil }) else {
            if complete, once { Prefs.statusesDated.value = true }
            return (tasks, [])
        }
        guard TaskEditLog.shared.loaded else {
            vaultSync.datingWaits = true
            return nil
        }
        let edits = TaskEditLog.shared.edits
        var next = tasks, dated: [TaskItem] = []
        var fromLog = 0
        for index in next.indices where next[index].since == nil {
            let task = next[index]
            let logged = Self.lastMove(of: task, in: edits)
            if logged != nil { fromLog += 1 }
            next[index].date(status: logged ?? (once ? task.created : min(max(task.modified, task.created), now)))
            dated.append(next[index])
        }
        let rest = once ? "from created, the one-time dating" : "from their notes' dates"
        AppLog.write("vault: dated \(dated.count) tasks' status, \(fromLog) from the edit log, \(dated.count - fromLog) \(rest): "
                     + dated.prefix(8).map(\.key).joined(separator: ", "), to: "vault.log")
        if complete, once { Prefs.statusesDated.value = true }
        return (next, dated)
    }

    /// When an `hq` command last moved the task into the status it's in, or made it in it.
    nonisolated static func lastMove(of task: TaskItem, in edits: [TaskEdit]) -> Date? {
        edits.last { edit in
            edit.changes.contains { change in
                change.id == task.id && change.after?.status == task.status && change.before?.status != task.status
            }
        }?.at
    }
}
