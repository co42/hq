import Foundation

/// When the user saw something (T-1077): a PR or an issue read, a review or a PR dismissed, a session's card looked at.
/// Stored as "read:<url>", "dismiss:<url>" and "blink:<session id>".
public enum SeenKey: Hashable, Sendable, RawRepresentable {
    /// A PR's or an issue's read mark: what people wrote after it is new.
    case read(String)
    /// A review request or one of the user's PRs dismissed.
    case dismissed(String)
    /// A session's card seen: it stops blinking until the session's next state.
    case blink(String)

    public var rawValue: String {
        switch self {
        case .read(let url): "read:\(url)"
        case .dismissed(let url): "dismiss:\(url)"
        case .blink(let session): "blink:\(session)"
        }
    }

    /// Nil for a kind HQ no longer keeps.
    public init?(rawValue: String) {
        guard let colon = rawValue.firstIndex(of: ":") else { return nil }
        let value = String(rawValue[rawValue.index(after: colon)...])
        switch rawValue[..<colon] {
        case "read": self = .read(value)
        case "dismiss": self = .dismissed(value)
        case "blink": self = .blink(value)
        default: return nil
        }
    }
}
