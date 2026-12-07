import Foundation

/// Elapsed times for rows: "<1m", "4m", "2h", "3d", "2w", "4mo", "1y", and the same in words for their tooltips.
public enum Elapsed {
    public static func short(from start: Date, to now: Date) -> String {
        switch Span(from: start, to: now) {
        case .underMinute: "<1m"
        case .minutes(let n): "\(n)m"
        case .hours(let n): "\(n)h"
        case .days(let n): short(days: n)
        }
    }

    /// Whole days: "3d" to 13 days, then "3w" to 8 weeks, "4mo" to a year, then "1y".
    public static func short(days: Int) -> String {
        if days < 14 { return "\(days)d" }
        if days < 60 { return "\(days / 7)w" }
        if days < 365 { return "\(days / 30)mo" }
        return "\(days / 365)y"
    }

    /// "less than a minute", "12 minutes", "5 hours", "3 days", "2 weeks": what `short` says, in words.
    public static func long(from start: Date, to now: Date) -> String {
        switch Span(from: start, to: now) {
        case .underMinute: "less than a minute"
        case .minutes(let n): plural(n, "minute")
        case .hours(let n): plural(n, "hour")
        case .days(let n): long(days: n)
        }
    }

    /// Whole days in words, on `short(days:)`'s steps.
    public static func long(days: Int) -> String {
        if days < 14 { return plural(days, "day") }
        if days < 60 { return plural(days / 7, "week") }
        if days < 365 { return plural(days / 30, "month") }
        return plural(days / 365, "year")
    }

    /// When `short(from: start, to:)` next reads otherwise, after `now`: a row's clock refreshes it then and not before.
    public static func nextChange(from start: Date, after now: Date) -> Date {
        let seconds = max(0, now.timeIntervalSince(start))
        let step: TimeInterval
        switch Span(from: start, to: now) {
        case .underMinute: step = 60
        case .minutes(let n): step = TimeInterval(n + 1) * 60
        case .hours(let n): step = TimeInterval(n + 1) * 3600
        case .days(let n):
            let next = n < 13 ? n + 1 : n < 60 ? min(60, (n / 7 + 1) * 7) : n < 365 ? min(365, (n / 30 + 1) * 30) : (n / 365 + 1) * 365
            step = TimeInterval(next) * 86_400
        }
        return start.addingTimeInterval(max(step, seconds + 1))
    }

    private static func plural(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }

    private enum Span {
        case underMinute, minutes(Int), hours(Int), days(Int)

        init(from start: Date, to now: Date) {
            let minutes = Int(max(0, now.timeIntervalSince(start)) / 60)
            self = minutes < 1 ? .underMinute : minutes < 60 ? .minutes(minutes) : minutes < 1440 ? .hours(minutes / 60) : .days(minutes / 1440)
        }
    }
}
