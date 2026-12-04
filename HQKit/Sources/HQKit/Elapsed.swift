import Foundation

/// Short elapsed times for rows: "<1m", "4m", "2h", "3d", "2w".
public enum Elapsed {
    public static func short(from start: Date, to now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(start))
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "<1m" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        if days < 14 { return "\(days)d" }
        return "\(days / 7)w"
    }
}
