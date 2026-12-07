import Foundation
import HQKit

/// Every task has a date for its status (2026-12-07, Co). A note without one is dated, in its note, by the scan that reads it.
/// The one time ever: from its last status change in HQ's edit log, else `created` (the old tasks mostly never moved). From
/// then on HQ and `hq` date every move themselves, so an undated note was changed outside HQ: from the note's modification
/// date, kept between `created` and now.
extension AppModel {
    /// The scan's tasks, each undated one dated, and those to write. Nil while the one-time dating waits for the edit log.
    func datingStatuses(_ tasks: [TaskItem], complete: Bool, now: Date = .now) -> (tasks: [TaskItem], dated: [TaskItem])? {
        let once = !Prefs.statusesDated.value
        guard tasks.contains(where: { $0.since == nil }) else {
            if complete, once { Prefs.statusesDated.value = true }
            return (tasks, [])
        }
        if once, !TaskEditLog.shared.loaded {
            vaultSync.datingWaits = true
            return nil
        }
        let edits = once ? TaskEditLog.shared.edits : []
        var next = tasks, dated: [TaskItem] = []
        var fromLog = 0
        for index in next.indices where next[index].since == nil {
            let task = next[index]
            let logged = once ? Self.lastMove(of: task, in: edits) : nil
            if logged != nil { fromLog += 1 }
            next[index].date(status: logged ?? (once ? task.created : min(max(task.modified, task.created), now)))
            dated.append(next[index])
        }
        let how = once ? "the one-time dating, \(fromLog) from the edit log, \(dated.count - fromLog) from created" : "from their notes' dates"
        AppLog.write("vault: dated \(dated.count) tasks' status, \(how): " + dated.prefix(8).map(\.key).joined(separator: ", "), to: "vault.log")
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
