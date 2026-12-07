import Foundation
import HQKit

/// Every task has a date for its status (2026-12-07, Co). A note without one gets it from the scan that reads it: at launch,
/// its last status change in HQ's edit log, else `created`; once launch has dated them all, the time the scan first saw it.
extension AppModel {
    /// The scan's tasks, each undated one dated, and those to write. Nil while launch's dating waits for the edit log.
    func datingStatuses(_ tasks: [TaskItem], complete: Bool) -> (tasks: [TaskItem], dated: [TaskItem])? {
        let launch = !vaultSync.statusesDated
        guard tasks.contains(where: { $0.since == nil }) else {
            if complete { vaultSync.statusesDated = true }
            return (tasks, [])
        }
        if launch, !TaskEditLog.shared.loaded {
            vaultSync.datingWaits = true
            return nil
        }
        let edits = launch ? TaskEditLog.shared.edits : []
        var next = tasks, dated: [TaskItem] = []
        var fromLog = 0
        for index in next.indices where next[index].since == nil {
            let logged = launch ? Self.lastMove(of: next[index], in: edits) : nil
            if logged != nil { fromLog += 1 }
            next[index].date(status: logged ?? (launch ? next[index].created : .now))
            dated.append(next[index])
        }
        let how = launch ? "at launch, \(fromLog) from the edit log, \(dated.count - fromLog) from created" : "first seen now"
        AppLog.write("vault: dated \(dated.count) tasks' status (\(how)): \(dated.prefix(8).map(\.key).joined(separator: ", "))", to: "vault.log")
        if complete { vaultSync.statusesDated = true }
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
