import Foundation

// The agent interface: one list of commands (AgentCommands.swift) that the
// CLI and its help read. Commands run inside the app, on the main actor,
// so the window updates live.

typealias JSONObject = [String: Any]

/// One thing an agent can do. Names are "<noun> <verb>": "task add".
struct AgentCommand {
    struct Param {
        enum Kind: String { case string, integer, boolean }
        var name: String
        var kind: Kind = .string
        var required = false
        /// Given without its --name, right after the command: `task show T-12`.
        var positional = false
        /// Comma-separated: given twice, the values join.
        var list = false
        /// The values it takes, when they are few: `hq help --json` gives them as its `enum`.
        var values: [String] = []
        /// Taken only with these values of the command's first positional: `ls`'s `--search` with `tasks`.
        var onlyWith: [String] = []
        var help: String
    }

    var name: String
    var summary: String
    var params: [Param] = []
    var example: String
    /// The shape of its `--json` result, for `hq help <command>`.
    var output = ""
    /// Only reads. Agents may run it without asking.
    var readOnly = false
    /// Removes data or cannot be undone. Without --yes it only reports what it would do.
    var destructive = false
    var run: (Args, AppModel) throws -> Any

    /// A key a request may carry: a param, --yes when destructive, and the session and folder the CLI adds.
    func takes(_ key: String) -> Bool {
        params.contains { $0.name == key } || (destructive && key == "yes") || key == AgentCommands.sessionArg || key == AgentCommands.cwdArg
    }
}

/// The values a command was called with, checked against its params.
struct Args {
    var values: [String: String]
    /// The params given without their --name, for messages: `<task>`.
    var positional: Set<String> = []
    var example = ""

    func string(_ name: String) -> String? { values[name] }

    func required(_ name: String) throws -> String {
        let shown = positional.contains(name) ? "<\(name)>" : "--\(name)"
        let example = example.isEmpty ? "" : ". Example: \(example)"
        guard let value = values[name] else { throw AgentError.usage("missing \(shown)\(example)") }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AgentError.usage("\(shown) is empty: check the variable you passed\(example)")
        }
        return value
    }

    func int(_ name: String, default fallback: Int, min: Int = 0) throws -> Int {
        guard let raw = values[name] else { return fallback }
        guard let value = Int(raw) else { throw AgentError.usage("--\(name) must be a whole number, not \"\(raw)\"") }
        guard value >= min else { throw AgentError.usage("--\(name) must be \(min) or more, not \(value)") }
        return value
    }

    func bool(_ name: String) throws -> Bool? {
        guard let raw = values[name] else { return nil }
        switch raw.lowercased() {
        case "", "true", "yes", "1": return true
        case "false", "no", "0": return false
        default: throw AgentError.usage("--\(name) must be true or false, not \"\(raw)\"")
        }
    }

    var confirmed: Bool { (try? bool("yes")) == true }
}

/// An error with a stable code an agent can branch on, a message that says
/// how to fix it, and the exit code the CLI returns.
nonisolated struct AgentError: Error {
    var code: String
    var message: String
    var exit: Int32

    static func usage(_ message: String) -> AgentError { AgentError(code: "usage", message: message, exit: 2) }
    static func notFound(_ message: String) -> AgentError { AgentError(code: "not_found", message: message, exit: 3) }
    /// A task this session isn't on: refused unless --not-mine.
    static func notMine(_ message: String) -> AgentError { AgentError(code: "not_mine", message: message, exit: 5) }
    static func invalid(_ message: String) -> AgentError { AgentError(code: "invalid", message: message, exit: 1) }
    static func unavailable(_ message: String) -> AgentError { AgentError(code: "app_unavailable", message: message, exit: 4) }
    /// The HQ that runs is older than this hq: a command or an argument it doesn't know.
    static func outdated(_ message: String) -> AgentError { AgentError(code: "app_outdated", message: message, exit: 4) }
    /// A description changed since the session last read it.
    static func stale(_ message: String) -> AgentError { AgentError(code: "stale", message: message, exit: 1) }
    /// The app tried and the disk said no: a note that wouldn't go to the Trash.
    static func failed(_ message: String) -> AgentError { AgentError(code: "failed", message: message, exit: 1) }

    var json: JSONObject { ["ok": false, "error": ["code": code, "message": message]] }
}

/// What a request reads from disk on the socket's thread before it runs on the main actor: the Archive (T-471) and
/// Claude's records (T-979). Returns what lets them go once the reply is sent.
nonisolated enum AgentPrepare {
    static func run(_ request: Data) -> (@Sendable () -> Void)? {
        let archive = AgentArchive.prepare(request), records = ClaudeRecords.prepare(request)
        guard archive != nil || records != nil else { return nil }
        return { archive?(); records?() }
    }
}

/// Runs requests from the socket inside the app.
enum AgentRouter {
    static var model: AppModel?
    /// Lines the CLI prints on stderr while the command still runs: a needless flag.
    private static var warnings: [String] = []

    static func warn(_ line: String) {
        if !warnings.contains(line) { warnings.append(line) }
    }

    /// Checks run once the command did its work: a note that depends on what it changed.
    private static var checks: [() -> Void] = []

    static func afterward(_ check: @escaping () -> Void) { checks.append(check) }

    /// A request is {"command": "task add", "args": {"title": "Dedup"}}.
    static func handle(_ request: Data) -> Data {
        var reply: JSONObject
        warnings = []
        checks = []
        do {
            guard let object = try JSONSerialization.jsonObject(with: request) as? JSONObject,
                  let name = object["command"] as? String else { throw AgentError.usage("bad request") }
            guard let command = AgentCommands.all.first(where: { $0.name == name }) else {
                throw AgentError.outdated("HQ \(AgentVersion.atLaunch) has no command \"\(name)\": this hq is newer than the HQ that runs. Ask the user to restart HQ")
            }
            let values = object["args"] as? [String: String] ?? [:]
            // The CLI checked them against its own table: one this HQ doesn't know comes from a newer hq.
            if let unknown = values.keys.sorted().first(where: { !command.takes($0) }) {
                throw AgentError.outdated("HQ \(AgentVersion.atLaunch) has no --\(unknown) for \(name): this hq is newer than the HQ that runs. Ask the user to restart HQ")
            }
            guard let model else { throw AgentError.unavailable("the app is still starting. Try again") }
            let args = Args(values: values,
                            positional: Set(command.params.filter(\.positional).map(\.name)), example: command.example)
            // Claude's changes stay out of the user's Edit › Undo: they arrive outside any event, and ⌘Z
            // would undo them along with their own.
            model.undoManager?.disableUndoRegistration()
            // What Claude changes turns blue for the user; reads change nothing.
            model.actor = command.readOnly || name == "hook" ? nil : (args.string(AgentCommands.sessionArg) ?? "claude")
            defer {
                model.actor = nil
                model.undoManager?.enableUndoRegistration()
            }
            let before = command.readOnly || name == "hook" ? nil : model.tasks
            reply = ["ok": true, "result": try command.run(args, model)]
            for check in checks { check() }
            if let before {
                TaskEditLog.shared.record(command: name, session: args.string(AgentCommands.sessionArg), before: before, after: model.tasks)
            }
        } catch let error as AgentError {
            reply = error.json
        } catch {
            reply = AgentError.invalid(error.localizedDescription).json
        }
        if !warnings.isEmpty { reply["warnings"] = warnings }
        return JSON.data(reply)
    }
}

/// The build a binary is, `17-dev (202611111020)`: the bundle's version (RELEASE_NOTES.md's top entry) and its build stamp.
nonisolated enum AgentVersion {
    /// The running app's, read when it starts listening: a rebuild under it doesn't change it.
    static let atLaunch = onDisk()
    static let launchedAt = Date.now

    /// The bundle's Info.plist beside the binary, the ~/.local/bin link followed.
    static func onDisk() -> String {
        let plist = AgentBinary.url.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Info.plist")
        let info = NSDictionary(contentsOf: plist)
        guard let version = info?["CFBundleShortVersionString"] as? String else { return "dev" }
        return (info?["CFBundleVersion"] as? String).map { "\(version) (\($0))" } ?? version
    }
}

nonisolated enum JSON {
    static func data(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    }

    static func string(_ object: Any) -> String {
        String(decoding: data(object), as: UTF8.self)
    }

    static func date(_ date: Date) -> String {
        date.formatted(.iso8601)
    }
}

nonisolated enum AgentBinary {
    /// The app's binary, with the ~/.local/bin link followed. Run from PATH,
    /// argv[0] is only the CLI's name, so ask the system for the full path.
    static var url: URL {
        var size: UInt32 = 0
        _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size))
        let path = _NSGetExecutablePath(&buffer, &size) == 0
            ? String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            : CommandLine.arguments[0]
        return URL(fileURLWithPath: path).resolvingSymlinksInPath()
    }
}
