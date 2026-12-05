import Foundation

/// An error with a stable code an agent can branch on, a message that says how to fix it, and the exit code the CLI returns.
public struct AgentError: Error, Sendable {
    public var code: String
    public var message: String
    public var exit: Int32

    public init(code: String, message: String, exit: Int32) {
        self.code = code
        self.message = message
        self.exit = exit
    }

    public static func usage(_ message: String) -> AgentError { AgentError(code: "usage", message: message, exit: 2) }
    public static func notFound(_ message: String) -> AgentError { AgentError(code: "not_found", message: message, exit: 3) }
    /// A session that isn't under the caller: only its team closes or resumes it.
    public static func notUnder(_ message: String) -> AgentError { AgentError(code: "not_under", message: message, exit: 1) }
    public static func invalid(_ message: String) -> AgentError { AgentError(code: "invalid", message: message, exit: 1) }
    public static func unavailable(_ message: String) -> AgentError { AgentError(code: "app_unavailable", message: message, exit: 4) }
    /// The HQ that runs is older than this hq: a command or an argument it doesn't know.
    public static func outdated(_ message: String) -> AgentError { AgentError(code: "app_outdated", message: message, exit: 4) }
    /// A description changed since the session last read it.
    public static func stale(_ message: String) -> AgentError { AgentError(code: "stale", message: message, exit: 1) }
    /// The app tried and the disk said no: a note that wouldn't go to the Trash.
    public static func failed(_ message: String) -> AgentError { AgentError(code: "failed", message: message, exit: 1) }

    /// A refusal that came back over the socket, by its code.
    public static func coded(_ code: String, _ message: String) -> AgentError {
        AgentError(code: code, message: message, exit: ["usage": 2, "not_found": 3, "app_unavailable": 4, "app_outdated": 4][code] ?? 1)
    }

    public var json: [String: Any] { ["ok": false, "error": ["code": code, "message": message]] }
}
