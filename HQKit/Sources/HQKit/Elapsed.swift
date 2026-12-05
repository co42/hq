import Foundation

/// Short elapsed times for rows: "<1m", "4m", "2h", "3d", "2w", "4mo", "1y".
public enum Elapsed {
    public static func short(from start: Date, to now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(start))
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "<1m" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        return short(days: hours / 24)
    }

    /// Whole days: "3d" to 13 days, then "3w" to 8 weeks, "4mo" to a year, then "1y" (T-1120).
    public static func short(days: Int) -> String {
        if days < 14 { return "\(days)d" }
        if days < 60 { return "\(days / 7)w" }
        if days < 365 { return "\(days / 30)mo" }
        return "\(days / 365)y"
    }
}
