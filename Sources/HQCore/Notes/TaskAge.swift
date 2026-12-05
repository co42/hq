import Foundation
import HQKit

/// A task's age in its status, as its rows and its window show it (T-1120): "3d" and "Doing since Mon 30 Nov".
struct TaskAge: Equatable {
    /// The row's count, empty on its first day.
    let short: String
    /// Since when, in words: the row's tooltip and the window's line.
    let words: String

    init?(_ task: TaskItem, today: Date) {
        guard let age = task.daysInStatus(at: today), let start = age.fromCreated ? task.created : task.since else { return nil }
        short = age.days > 0 ? Elapsed.short(days: age.days) : ""
        let day = RowDate.day(start, now: today)
        guard !age.fromCreated else {
            words = "Created \(day)"
            return
        }
        words = switch task.status {
        case .backlog: "Backlog since \(day)"
        case .todo: "Todo since \(day)"
        case .doing: "Doing since \(day)"
        case .done: "Done on \(day)"
        }
    }
}
