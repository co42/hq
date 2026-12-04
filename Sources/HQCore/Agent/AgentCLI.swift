import Foundation
import HQFiles
import HQKit

/// The app binary is also its CLI. With a command after it, it runs that
/// command against the running app and exits; without one, it opens the app.
///   hq help                         every command, with examples
///   hq ls tasks --tag registry      run one command
///   hq status --json                one JSON object on stdout
///   hq task add "Title" -q          the new item's key alone
///   hq hook                         a hook event on stdin; always exits 0, never opens the app
/// Exit codes: 0 ok, 1 error, 2 usage, 3 not found, 4 app not running, 5 a task this session isn't on.
enum AgentCLI {
    /// nil when the app should open normally.
    static func runIfRequested() -> Int32? {
        var words = Array(CommandLine.arguments.dropFirst())
        guard let first = words.first, !opensApp(first) else { return nil }
        // Before any parse, for how a refusal prints: `parse` takes them as options only.
        let json = words.contains("--json")
        do {
            // A global flag may come first: `hq --json status`, `hq -q ls`, `hq --help task`.
            var leading: Set<Global> = []
            while let flag = words.first.flatMap(Global.init) { leading.insert(flag); words.removeFirst() }
            if leading.contains(.help) || leading.contains(.shortHelp) { words.insert("help", at: 0) }
            guard let first = words.first else { return help([], json: json) }
            switch first {
            case "help", "--help", "-h":
                return help(Array(words.dropFirst()).filter { $0 != "--json" }, json: json)
            case "--version", "version":
                let version = AgentVersion.onDisk()
                print(json ? JSON.string(["version": version]) : "hq \(version)")
                return 0
            case "hook":
                if words.contains("--answer") { hookAnswer() } else { hook() }
                return 0
            default:
                return try run(words, leading: leading)
            }
        } catch let error as AgentError {
            fail(error, json: json)
            return error.exit
        } catch {
            fail(.invalid(error.localizedDescription), json: json)
            return 1
        }
    }

    /// A first word the app itself takes: macOS's and Xcode's flags (-NSDocumentRevisionsDebugMode, -ApplePersistenceIgnoreState),
    /// a Finder launch's -psn_, and the test runs' --selftest and --uitest. Anything else is a command.
    static func opensApp(_ first: String) -> Bool {
        ["-NS", "-Apple", "-psn_"].contains { first.hasPrefix($0) } || ["--selftest", "--uitest"].contains(first)
    }

    /// The flags every command takes, read where an option may stand: never a value, never after a bare --.
    enum Global: String {
        case json = "--json", quiet = "-q", longQuiet = "--quiet", noLaunch = "--no-launch", help = "--help", shortHelp = "-h"
    }

    /// What `parse` read: the command's values, and the global flags given.
    struct Parsed {
        var values: [String: String] = [:]
        var globals: Set<Global> = []

        var quiet: Bool { globals.contains(.quiet) || globals.contains(.longQuiet) }
        var help: Bool { globals.contains(.help) || globals.contains(.shortHelp) }
    }

    /// Forwards the event on stdin to HQ with a 1 s timeout, with Claude's pid and terminal.
    /// Hooks never slow Claude: any failure is silent.
    private static func hook() {
        let input = FileHandle.standardInput.readDataToEndOfFile() // io: ok the hq command, not the app
        var args = ["event": String(decoding: input, as: UTF8.self)]
        if let claude = ClaudeProcess.current() {
            args["pid"] = "\(claude.pid)"
            args["tty"] = claude.tty
            args["ghostty"] = claude.inGhostty ? "true" : "false"
        }
        let reply: Data
        do {
            reply = try AgentSocket.sendOnce(JSON.data(["command": "hook", "args": args]), timeout: 1)
        } catch let error as AgentError where error.message == AgentSocket.notRunning {
            return spool(args)
        } catch {
            return
        }
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? JSONObject,
              let context = (object["result"] as? JSONObject)?["context"] as? String, !context.isEmpty else { return }
        // SessionStart: stdout becomes context for Claude.
        print(context)
    }

    /// `hq hook --answer`, on PermissionRequest: forwards the event as `hook` does, then waits for the user's answer from
    /// HQ and prints it. HQ off, or no reply within 1 s, or HQ won't answer: nothing printed, the terminal's dialog answers.
    /// HQ quit with it held: it waits for the next HQ and asks again, up to `reconnectFor`.
    private static func hookAnswer() {
        let input = FileHandle.standardInput.readDataToEndOfFile() // io: ok the hq command, not the app
        var args = ["event": String(decoding: input, as: UTF8.self), "answer": "true"]
        if let claude = ClaudeProcess.current() {
            args["pid"] = "\(claude.pid)"
            args["tty"] = claude.tty
            args["ghostty"] = claude.inGhostty ? "true" : "false"
        }
        do {
            var waited = try AgentSocket.waitForAnswer(JSON.data(["command": "hook", "args": args]), first: 1)
            if case .handedOver = waited { waited = reconnect(args) }
            if case .answer(let answer) = waited { FileHandle.standardOutput.write(answer) }
        } catch let error as AgentError where error.message == AgentSocket.notRunning {
            args["answer"] = nil
            spool(args)
        } catch {}
    }

    /// How long a hook whose HQ quit waits for the next one: a restart, or a quit, an install and a reopen.
    static let reconnectFor: TimeInterval = 600

    /// HQ quit with the prompt held: every second, the request again (`again`) to the next HQ, never launching it. Its
    /// reply holds it again, or not (the terminal answered meanwhile); no HQ in time, nothing.
    private static func reconnect(_ args: [String: String]) -> AgentSocket.Waited {
        var args = args
        args["again"] = "true"
        let request = JSON.data(["command": "hook", "args": args])
        let end = Date.now.addingTimeInterval(reconnectFor)
        while Date.now < end {
            Thread.sleep(forTimeInterval: 1)
            // Its Claude, or whoever ran it, is gone: nothing left to answer.
            if getppid() == 1 || args["pid"].flatMap(Int32.init).map({ kill($0, 0) != 0 }) == true { return .nothing }
            guard let waited = try? AgentSocket.waitForAnswer(request, first: 5) else { continue }
            if case .handedOver = waited { continue }
            return waited
        }
        if !Store.isOverridden {
            AppLog.record("answers: HQ never came back in \(Int(reconnectFor / 60)) minutes, a prompt it held is the terminal's", at: .now,
                          in: AppLog.folder.appending(path: "sessions.log"))
        }
        return .nothing
    }

    /// HQ is off: the event waits in `pending-hooks.jsonl` for its next launch, under a size cap.
    private static func spool(_ args: [String: String]) {
        guard let event = args["event"],
              let line = HookSpool.line(.init(event: event, pid: args["pid"], tty: args["tty"], ghostty: args["ghostty"], at: .now)) else { return }
        let descriptor = open(Store.directory.appending(path: HookSpool.fileName).path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_size < HookSpool.maxBytes else { return }
        _ = line.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
    }

    private static func run(_ words: [String], leading: Set<Global>) throws -> Int32 {
        // The longest command name that matches the first words: "task add".
        guard let command = AgentCommands.all
            .filter({ words.starts(with: $0.name.split(separator: " ").map(String.init)) })
            .max(by: { $0.name.count < $1.name.count }) else {
            // `hq task` or `hq task --help`: the group's commands.
            let members = group(words.first ?? "")
            if !members.isEmpty, words.dropFirst().allSatisfy({ $0 == "--help" || $0 == "-h" }) {
                print(groupHelp(members))
                return 0
            }
            throw AgentError.usage("unknown command \"\(words.prefix(2).joined(separator: " "))\". Run `hq help\(members.isEmpty ? "" : " \(words[0])")`")
        }
        var parsed = try parse(Array(words.dropFirst(command.name.split(separator: " ").count)), for: command)
        parsed.globals.formUnion(leading)
        if parsed.help {
            print(usage(command))
            return 0
        }
        let json = parsed.globals.contains(.json)
        var values = parsed.values
        // "-" reads a text from stdin: `hq task add "Title" --body - < notes.md`.
        for name in ["body", "message"] where values[name] == "-" {
            values[name] = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) // io: ok the hq command, not the app
        }
        // Run inside Claude Code, a command knows its session: what it creates lands in that session's folders.
        if let session = ProcessInfo.processInfo.environment["CLAUDE_CODE_SESSION_ID"], !session.isEmpty {
            values[AgentCommands.sessionArg] = session
        }
        values[AgentCommands.cwdArg] = FileManager.default.currentDirectoryPath
        let request = JSON.data(["command": command.name, "args": values])
        let reply = try AgentSocket.send(request, launch: !parsed.globals.contains(.noLaunch))
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? JSONObject else {
            throw AgentError.invalid("the app sent no answer")
        }
        checkBuild(running: object["app"] as? String)
        // After the result: a note never reads as the command's failure (T-510).
        defer {
            fflush(stdout)
            for line in object["warnings"] as? [String] ?? [] { note("note: " + line) }
        }
        if object["ok"] as? Bool == true {
            var result = object["result"] ?? [:]
            if command.name == "session close", let closing = result as? JSONObject, closing["quitting"] as? Bool == true {
                result = try awaitQuit(closing, values)
            }
            if command.name == "session clear", let clearing = result as? JSONObject, clearing["clearing"] as? Bool == true {
                result = awaitClear(clearing) { showSession($0, values) }
            }
            if parsed.quiet, let keys = keys(result) {
                print(keys)
            } else {
                print(json ? JSON.string(result) : human(result))
            }
            return 0
        }
        let error = object["error"] as? JSONObject ?? [:]
        let code = error["code"] as? String ?? "error"
        throw AgentError(code: code, message: error["message"] as? String ?? "unknown error",
                         exit: ["usage": 2, "not_found": 3, "app_unavailable": 4, "not_mine": 5][code] ?? 1)
    }

    /// `session close`: its Claude gets a few seconds to quit. One still running asked about background work its transcript
    /// didn't show; HQ pressed Esc, and the command fails saying how to close it anyway (T-830).
    private static func awaitQuit(_ closing: JSONObject, _ values: [String: String]) throws -> JSONObject {
        guard let id = closing["id"] as? String else { return closing }
        for _ in 0..<16 {
            Thread.sleep(forTimeInterval: 0.5)
            guard let shown = showSession(id, values) else { continue }
            if shown["closed"] as? Bool == true { return shown.merging(["note": closing["note"] ?? ""]) { $1 } }
            if shown["keptRunning"] as? Bool == true {
                let short = id.prefix(8)
                throw AgentError.invalid("“\(closing["name"] as? String ?? short.description)” (\(short)) didn't quit: its Claude asks before stopping "
                                         + "background work, so HQ pressed Esc and it runs on. hq session close \(short) --force closes it anyway")
            }
        }
        return closing
    }

    /// `session clear`: the id the session goes on under comes with its Claude's next start, a second or two after /clear (T-1044).
    static func awaitClear(_ clearing: JSONObject, pause: TimeInterval = 0.5, show: (String) -> JSONObject?) -> JSONObject {
        guard let id = clearing["id"] as? String else { return clearing }
        let name = clearing["name"] as? String ?? String(id.prefix(8))
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: pause)
            guard let new = show(id)?["continuedAs"] as? String, var live = show(new) else { continue }
            live["note"] = "Cleared “\(name)”: it goes on as \(new.prefix(8)) on the same card, with its name, role, team and tasks not done. "
                + "Message it by its name as before, and give it its next task"
            return live
        }
        var waited = clearing
        waited["note"] = "/clear typed in “\(name)”, but its Claude hasn't started again in 10 s: hq session show \(id.prefix(8)) names its new id once it does"
        return waited
    }

    /// A session as `session show` gives it, nil when the app doesn't answer.
    private static func showSession(_ id: String, _ values: [String: String]) -> JSONObject? {
        var args = ["session": id]
        args[AgentCommands.sessionArg] = values[AgentCommands.sessionArg]
        guard let reply = try? AgentSocket.sendOnce(JSON.data(["command": "session show", "args": args]), timeout: 5) else { return nil }
        return ((try? JSONSerialization.jsonObject(with: reply)) as? JSONObject)?["result"] as? JSONObject
    }

    /// --name value, --name=value, --flag, and positional values, checked against the params; the global flags where an option may stand.
    static func parse(_ words: [String], for command: AgentCommand) throws -> Parsed {
        var values: [String: String] = [:]
        var globals: Set<Global> = []
        var positional = command.params.filter(\.positional)
        // A list option given twice keeps both; any other, twice with two values, is a mistake.
        func set(_ param: AgentCommand.Param, _ value: String) throws {
            guard let old = values[param.name] else { values[param.name] = value; return }
            if param.list {
                values[param.name] = old + "," + value
            } else if old != value {
                throw AgentError.usage("--\(param.name) is given twice (\"\(old)\" and \"\(value)\"): give it once")
            }
        }
        var index = 0
        // After a bare --, every word is a value: a title may start with --.
        var optionsDone = false
        while index < words.count {
            let word = words[index]
            if word == "--", !optionsDone {
                optionsDone = true
                index += 1
                continue
            }
            if !optionsDone, let global = Global(rawValue: word) {
                globals.insert(global)
                index += 1
                continue
            }
            if !optionsDone, let (name, inline) = option(word) {
                if name == "yes", command.destructive { values["yes"] = "true"; index += 1; continue }
                guard let param = command.params.first(where: { $0.name == name }) else {
                    throw AgentError.usage("\(command.name) has no option --\(name). Run `hq \(command.name) --help`")
                }
                if let inline {
                    try set(param, param.kind == .boolean && inline.isEmpty ? "true" : inline)
                    index += 1
                    continue
                }
                let next = index + 1 < words.count ? words[index + 1] : nil
                if param.kind == .boolean, next == nil || next!.hasPrefix("--") || !["true", "false", "yes", "no"].contains(next!.lowercased()) {
                    try set(param, "true")
                    index += 1
                } else {
                    guard let next else { throw AgentError.usage("--\(name) needs a value") }
                    try set(param, next)
                    index += 2
                }
            } else {
                guard let param = positional.first else { throw AgentError.usage("unexpected \"\(word)\". Run `hq \(command.name) --help`") }
                // A list takes every word left: `task show T-12 T-13`.
                if param.list, let old = values[param.name] { values[param.name] = old + "," + word } else { values[param.name] = word }
                if !param.list { positional.removeFirst() }
                index += 1
            }
        }
        // `--help` shows the usage: nothing is required.
        if globals.contains(.help) || globals.contains(.shortHelp) { return Parsed(values: values, globals: globals) }
        for param in command.params where param.required {
            let shown = param.positional ? "<\(param.name)>" : "--\(param.name)"
            guard let value = values[param.name] else { throw AgentError.usage("missing \(shown). Example: \(command.example)") }
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AgentError.usage("\(shown) is empty: check the variable you passed. Example: \(command.example)")
            }
        }
        return Parsed(values: values, globals: globals)
    }

    /// `--project=HQ` → ("project", "HQ"); `--all` → ("all", nil); anything else isn't an option.
    private static func option(_ word: String) -> (String, String?)? {
        guard word.hasPrefix("--"), word.count > 2 else { return nil }
        let body = word.dropFirst(2)
        let name = body.prefix { $0 != "=" }
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0 == "-" }) else { return nil }
        return (String(name), name.count < body.count ? String(body.dropFirst(name.count + 1)) : nil)
    }

    // MARK: The running build

    /// Once per session: HQ runs an older build than this hq, so what hq knows may not be there yet.
    private static func checkBuild(running app: String?) {
        let mine = AgentVersion.onDisk()
        guard let build = AgentVersion.build(mine) else { return }
        if let app, let running = AgentVersion.build(app), running >= build { return }
        if let app, AgentVersion.build(app) == nil { return }
        guard once("build \(app ?? "old") \(build)") else { return }
        note("HQ runs \(app ?? "an older build"), hq is \(mine): ask the user to restart HQ. Until then, what is new in hq may not work")
    }

    /// True the first time this session (or this terminal) asks with `key`.
    private static func once(_ key: String) -> Bool {
        let session = ProcessInfo.processInfo.environment["CLAUDE_CODE_SESSION_ID"].flatMap { $0.isEmpty ? nil : $0 } ?? "terminal"
        let line = "\(session) \(key)"
        let url = Store.directory.appending(path: "hq-warned")
        let seen = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) // io: ok the hq command, not the app
        guard !seen.contains(line) else { return false }
        try? ((seen.suffix(200) + [line]).joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return true
    }

    // MARK: Help

    private static func help(_ words: [String], json: Bool) -> Int32 {
        if json {
            print(JSON.string(["commands": AgentCommands.all.map(schema)]))
            return 0
        }
        if words.contains("--all") {
            print(AgentCommands.all.map(usage).joined(separator: "\n\n"))
            return 0
        }
        let name = words.filter { !$0.hasPrefix("-") }.joined(separator: " ")
        if let command = AgentCommands.all.first(where: { $0.name == name }) {
            print(usage(command))
            return 0
        }
        if !name.isEmpty, case let commands = group(name), !commands.isEmpty {
            print(groupHelp(commands))
            return 0
        }
        var lines = ["hq: drive the app from the shell. Every command takes --json; -q prints the key of what it made or listed.", ""]
        let width = (AgentCommands.all.map(\.name.count).max() ?? 0) + 2
        for command in AgentCommands.all {
            lines.append("  " + command.name.padding(toLength: width, withPad: " ", startingAt: 0) + command.summary)
        }
        lines += ["", "More: hq help <command> (its options, an example, its JSON), hq help --all (every command's), hq help --json (every command as a schema).",
                  "Exit codes: 0 ok, 1 error, 2 usage, 3 not found, 4 app not running, 5 a task this session isn't on (--not-mine)."]
        print(lines.joined(separator: "\n"))
        return 0
    }

    /// The commands under one word: `task` → task add, task move, …
    private static func group(_ word: String) -> [AgentCommand] {
        AgentCommands.all.filter { $0.name.hasPrefix(word + " ") }
    }

    private static func groupHelp(_ commands: [AgentCommand]) -> String {
        let width = (commands.map(\.name.count).max() ?? 0) + 2
        let note = commands[0].name.split(separator: " ").first.flatMap { groupNotes[String($0)] }.map { ["", $0] } ?? []
        return (commands.map { "  hq " + $0.name.padding(toLength: width, withPad: " ", startingAt: 0) + $0.summary } + note
                + ["", "Options and an example: hq help \(commands[0].name)"]).joined(separator: "\n")
    }

    /// What holds for every command of a group, said once under its list.
    private static let groupNotes = [
        "task": "A task this session isn't on is refused; --not-mine changes one the user named, once. Only "
            + "`hq task move T-12 doing --not-mine` puts the session on it, and on everything under it.",
    ]

    static func usage(_ command: AgentCommand) -> String {
        var lines = ["\(command.summary)", "", "  hq \(command.name)" + command.params.map { param in
            let shown = param.positional ? "<\(param.name)>" : param.kind == .boolean ? "--\(param.name)" : "--\(param.name) <\(param.kind.rawValue)>"
            return " " + (param.required ? shown : "[\(shown)]")
        }.joined() + (command.destructive ? " [--yes]" : "")]
        if !command.params.isEmpty { lines.append("") }
        for param in command.params {
            lines.append("  " + (param.positional ? param.name : "--" + param.name).padding(toLength: 14, withPad: " ", startingAt: 0) + param.help)
        }
        if command.destructive { lines.append("  --yes         do it. Without --yes it only shows what it would change") }
        lines += ["", "Example: \(command.example)"]
        if !command.output.isEmpty { lines.append("JSON: \(command.output)") }
        return lines.joined(separator: "\n")
    }

    static func schema(_ command: AgentCommand) -> JSONObject {
        var properties: JSONObject = [:]
        for param in command.params {
            var property: JSONObject = ["type": param.kind.rawValue, "description": param.help]
            if !param.values.isEmpty { property["enum"] = param.values }
            if !param.onlyWith.isEmpty { property["onlyWith"] = param.onlyWith }
            properties[param.name] = property
        }
        if command.destructive {
            properties["yes"] = ["type": "boolean", "description": "Do it. Without yes it only shows what it would change."]
        }
        return ["name": command.name, "description": command.summary + " Example: " + command.example,
                "readOnly": command.readOnly, "destructive": command.destructive, "output": command.output,
                "inputSchema": ["type": "object", "properties": properties,
                                "required": command.params.filter(\.required).map(\.name)]]
    }

    // MARK: Output

    /// Short plain lines: what sessions read most. --json has every field. A result's `note` and `next` follow on their own lines.
    static func human(_ result: Any) -> String {
        var text = plain(result)
        if let note = (result as? JSONObject)?["note"] as? String { text += "\n" + note }
        if let next = (result as? JSONObject)?["next"] as? String { text += "\n" + next }
        return text
    }

    /// `-q`: the key of what a command made or showed, one per line for a list.
    static func keys(_ result: Any) -> String? {
        func key(_ object: JSONObject) -> String? { object["id"] as? String ?? object["name"] as? String ?? object["url"] as? String }
        guard let object = result as? JSONObject else { return nil }
        if object["total"] != nil, let items = object.values.first(where: { $0 is [JSONObject] }) as? [JSONObject] {
            return items.compactMap(key).joined(separator: "\n")
        }
        if let shown = object["shown"] as? [JSONObject] { return shown.compactMap(key).joined(separator: "\n") }
        return key(object)
    }

    private static func plain(_ result: Any) -> String {
        guard let object = result as? JSONObject else { return "\(result)" }
        if let line = notice(object) { return line }
        // A command whose `text` is its item's own (`role show`) prints its view from `printed`.
        if let printed = object["printed"] as? String { return printed }
        // A command with a text form (`ctx`) prints that.
        if let text = object["text"] as? String { return text }
        // A list (`ls`) carries its total, and says when it's cut.
        if let total = object["total"] as? Int, let items = object.values.first(where: { $0 is [JSONObject] }) as? [JSONObject] {
            var text = items.isEmpty ? "(none)" : items.map(line).joined(separator: "\n")
            if let next = object["nextOffset"] as? Int {
                text += "\n\(items.count) of \(total): --limit \(max(100, (total + 99) / 100 * 100)), or --offset \(next) for the next"
            }
            return text
        }
        if let shown = object["shown"] as? [JSONObject] {
            return shown.map { show($0, several: true) }.joined(separator: "\n\n-----\n")
        }
        if object["subtasks"] is [JSONObject] || object["view"] != nil || object["body"] is String { return show(object, several: false) }
        return line(object)
    }

    /// `task show`: its line, the tasks it's part of, its reminders, its text, the tree under it, what's linked. No paths.
    private static func show(_ object: JSONObject, several: Bool) -> String {
        var rest = object
        for key in ["body", "parents", "subtasks", "linked", "progress", "ready", "blockedTasks", "reminders", "view"] { rest[key] = nil }
        let body = object["body"] as? String ?? ""
        if object["view"] as? String == "body" { return several ? line(rest) + "\n" + body : body }
        var text = line(rest)
        for parent in object["parents"] as? [JSONObject] ?? [] { text += "\nPart of: " + brief(parent) }
        for reminder in object["reminders"] as? [JSONObject] ?? [] { text += "\nReminder: " + (notice(reminder) ?? "") }
        if !body.isEmpty { text += "\n\n" + body }
        let subtasks = object["subtasks"] as? [JSONObject] ?? []
        if !subtasks.isEmpty {
            // The tree under it, indented, with each block's progress and what holds each task; --deep adds open ones' text.
            text += "\n\nSubtasks" + ((object["progress"] as? String).map { " (\($0))" } ?? "") + ":\n"
            text += subtasks.map { sub in
                let indent = String(repeating: "  ", count: max(1, sub["depth"] as? Int ?? 1))
                let marks = [sub["progress"] as? String, sub["flow"] as? String].compactMap { $0 }
                var line = indent + brief(sub) + (marks.isEmpty ? "" : " · " + marks.joined(separator: " · "))
                if let body = sub["body"] as? String, !body.isEmpty {
                    line += "\n" + body.components(separatedBy: "\n").map { $0.isEmpty ? "" : indent + "    " + $0 }.joined(separator: "\n") + "\n"
                }
                return line
            }.joined(separator: "\n")
            if let ready = object["ready"] as? [String], !ready.isEmpty { text += "\n\nReady: " + ready.joined(separator: ", ") }
            if let blocked = object["blockedTasks"] as? [JSONObject], !blocked.isEmpty {
                text += "\nBlocked: " + blocked.map { "\($0["id"] as? String ?? "") (\($0["why"] as? String ?? ""))" }.joined(separator: "; ")
            }
        }
        let linked = object["linked"] as? [JSONObject] ?? []
        if !linked.isEmpty { text += "\n\nLinked:\n" + linked.map { "  " + link($0) }.joined(separator: "\n") }
        return text
    }

    /// `T-62 [todo] Registry Release`.
    private static func brief(_ task: JSONObject) -> String {
        "\(task["id"] as? String ?? "") [\(task["status"] as? String ?? "")] \(task["title"] as? String ?? "")"
    }

    /// `pr: Retry budget [open] · https://github.com/…`, `task: T-34 [todo] Title`, `file: 2026-11-04 - Push plan`: the
    /// name or URL each command takes.
    private static func link(_ item: JSONObject) -> String {
        let kind = item["kind"] as? String ?? "link"
        if kind == "task" { return "task: " + brief(item) }
        if kind == "file" { return "file: " + (item["name"] as? String ?? item["title"] as? String ?? "") }
        let title: String? = item["title"] as? String
        let state: String = (item["state"] as? String).map { " [\($0)]" } ?? ""
        var place = ""
        if let url = item["url"] as? String, url != title {
            place = " · \(url)"
        } else if kind == "session", let id = item["id"] as? String {
            place = " · \(id.prefix(8))"
        }
        return "\(kind): \(title ?? "")\(state)\(place)"
    }

    /// `3F2A9C1B [later] Check the canary · due Saturday 7 November, 18:00`: a reminder or a ping, with the id its commands take.
    private static func notice(_ object: JSONObject) -> String? {
        guard ["session", "reminder"].contains(object["kind"] as? String ?? ""), let state = object["state"] as? String,
              ["ping", "read", "due", "later", "done"].contains(state), let text = object["text"] as? String else { return nil }
        let id = (object["id"] as? String).map { "\($0.prefix(8)) " } ?? ""
        let due = (object["when"] as? String ?? object["due"] as? String).map { " · due \($0)" } ?? ""
        return "\(id)[\(state)] \(text)\(due)"
    }

    /// One line per item, short enough for a card: `T-4 [doing] Title #ui · HQ`. `--json` has every field.
    private static func line(_ object: JSONObject) -> String {
        if let notice = notice(object) { return notice }
        let tags = (object["tags"] as? [String]).flatMap { $0.isEmpty ? nil : " " + $0.map { "#\($0)" }.joined(separator: " ") } ?? ""
        let title = object["title"] as? String ?? object["name"] as? String ?? ""
        if let id = object["id"] as? String, id.hasPrefix("T-"), let status = object["status"] as? String {
            let project = (object["project"] as? String).map { " · \($0)" } ?? ""
            let flow = (object["flow"] as? String).map { " · \($0)" } ?? ""
            return "\(id) [\(status)] \(title)\(tags)\(project)\(flow)"
        }
        if let id = object["id"] as? String, let state = object["state"] as? String {
            // A session: its state, name, role, why it waits, and its folder; in a tree, indented under its parent.
            let indent = String(repeating: "  ", count: object["depth"] as? Int ?? 0)
            let role = (object["role"] as? String).map { " · \($0)" } ?? ""
            let reason = (object["reason"] as? String).map { " · \($0)" } ?? ""
            let folder = (object["cwd"] as? String).flatMap { $0.isEmpty ? nil : " · " + ($0 as NSString).abbreviatingWithTildeInPath } ?? ""
            // What it runs on: "claude-opus-5-5 xhigh 442k" (T-446, T-475).
            let run = [object["model"] as? String, object["effort"] as? String, (object["context"] as? Int).map(ClaudeModel.shortTokens)].compactMap(\.self)
            let runs = run.isEmpty ? "" : " · " + run.joined(separator: " ")
            let me = object["thisSession"] as? Bool == true ? " · this session" : ""
            // A closed one says so: hq session resume brings it back.
            return "\(indent)\(id.prefix(8)) [\(object["closed"] as? Bool == true ? "closed" : state)] \(title)\(role)\(runs)\(reason)\(folder)\(me)"
        }
        if let name = object["name"] as? String, let color = object["color"] as? String, let line = object["line"] as? String {
            // A role: its name, color, line, and how many open sessions have it.
            let users = (object["sessions"] as? [Any])?.count ?? 0
            let shipped = object["builtin"] as? Bool == true ? " · ships with HQ" + (object["changed"] as? Bool == true ? ", changed" : "") : ""
            let run = [object["model"] as? String, object["effort"] as? String].compactMap(\.self).joined(separator: " ")
            return "\(name) [\(color)]\(line.isEmpty ? "" : " \(line)")\(run.isEmpty ? "" : " · " + run)\(shipped) · \(users == 0 ? "no" : "\(users)") open session\(users == 1 ? "" : "s")"
        }
        if let url = object["url"] as? String, let state = object["state"] as? String, let number = object["number"] as? Int {
            // "Reviews: Waiting for you", "Yours: Approved by noor".
            let card = (object["group"] as? String).map { " · \(PRGroupKind(rawValue: $0)?.title ?? $0): \(object["status"] as? String ?? "")" } ?? ""
            let new = (object["new"] as? Int).map { " · \($0) new" } ?? ""
            return "#\(number) [\(state)] \(title)\(card)\(new) · \(url)"
        }
        if object["status"] == nil, object["url"] == nil, let path = object["path"] as? String {
            return "\(object["name"] as? String ?? (path as NSString).lastPathComponent)\(tags)"
        }
        if let url = object["url"] as? String { return "\(title)\(tags) · \(url)" }
        return fields(object)
    }

    private static func fields(_ object: JSONObject) -> String {
        let first = ["id", "title", "name"]
        return object.keys.sorted { a, b in
            (first.firstIndex(of: a) ?? 9, a) < (first.firstIndex(of: b) ?? 9, b)
        }
        .map { key in
            let value = object[key]
            // JSON booleans arrive as NSNumber; show them as yes and no.
            if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                return "\(key): \(number.boolValue ? "yes" : "no")"
            }
            if let list = value as? [Any] { return "\(key): " + list.map { "\($0)" }.joined(separator: ", ") }
            return "\(key): \(value.map { "\($0)" } ?? "")"
        }
        .joined(separator: "  ")
    }

    /// One line on stderr that doesn't stop the command.
    private static func note(_ line: String) {
        FileHandle.standardError.write(Data("hq: \(line)\n".utf8))
    }

    private static func fail(_ error: AgentError, json: Bool) {
        if json {
            print(JSON.string(error.json))
        } else {
            FileHandle.standardError.write(Data("hq: \(error.message)\n".utf8))
        }
    }
}
