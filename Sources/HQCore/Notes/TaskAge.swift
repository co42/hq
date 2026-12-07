import Foundation
import HQKit

/// A task's time in its status, as its rows and its window show it: "12m", "5h", "3d", and since when in words.
struct TaskAge: Equatable {
    /// The row's count.
    let short: String
    /// Since when: "Doing for 3 days, since Fri 4 Dec at 10:12". The window's line, the tooltip's first.
    let words: String
    /// When it was made: "Created 9 days ago, Sat 28 Nov"; nil when it has been in its status since.
    let created: String?

    /// The row's tooltip: the two lines.
    var help: String { [words, created].compactMap(\.self).joined(separator: "\n") }

    /// Nil only for a task with no date for its status, which the vault scan dates as soon as it sees one.
    init?(_ task: TaskItem, now: Date) {
        guard let since = task.since else { return nil }
        short = Elapsed.short(from: since, to: now)
        let span = Elapsed.long(from: since, to: now)
        // In its status since it was made: a new task's date is its `created`, and so is the one launch gave an undated note.
        let fromCreated = since == task.created
        let when = fromCreated ? "since it was created, \(Self.moment(since, now: now))" : "since \(Self.moment(since, now: now))"
        words = switch task.status {
        case .backlog: "Backlog for \(span), \(when)"
        case .todo: "Todo for \(span), \(when)"
        case .doing: "Doing for \(span), \(when)"
        case .done: "Done \(span) ago, \(fromCreated ? when : Self.moment(since, now: now, on: true))"
        }
        created = fromCreated ? nil : "Created \(Self.daysAgo(task.created, now: now)), \(RowDate.day(task.created, now: now))"
    }

    /// When the row's count next reads otherwise.
    static func nextChange(_ task: TaskItem, after now: Date) -> Date? {
        task.since.map { Elapsed.nextChange(from: $0, after: now) }
    }

    /// "today at 09:12", "Fri 4 Dec at 10:12" ("on Fri 4 Dec …" with `on`); a day alone when it has no time (a note's `created`).
    private static func moment(_ date: Date, now: Date, on: Bool = false) -> String {
        let calendar = Calendar.current
        let day = calendar.isDate(date, inSameDayAs: now) ? "today" : (on ? "on " : "") + RowDate.day(date, now: now)
        guard date != calendar.startOfDay(for: date) else { return day }
        return "\(day) at \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// "today", "yesterday", "9 days ago", "3 weeks ago", counted at midnight.
    private static func daysAgo(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return days <= 0 ? "today" : days == 1 ? "yesterday" : "\(Elapsed.long(days: days)) ago"
    }
}
