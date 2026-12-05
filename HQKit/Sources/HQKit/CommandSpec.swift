import Foundation

/// What an `hq` command takes and says about itself, without what it does: its name ("<noun> <verb>"), params and help.
public struct CommandSpec: Sendable {
    public struct Param: Sendable {
        public enum Kind: String, Sendable { case string, integer, boolean }
        public var name: String
        public var kind: Kind
        public var required: Bool
        /// Given without its --name, right after the command: `task show T-12`.
        public var positional: Bool
        /// Comma-separated: given twice, the values join.
        public var list: Bool
        /// The values it takes, when they are few: `hq help --json` gives them as its `enum`.
        public var values: [String]
        /// Taken only with these values of the command's first positional: `ls`'s `--search` with `tasks`.
        public var onlyWith: [String]
        public var help: String

        public init(name: String, kind: Kind = .string, required: Bool = false, positional: Bool = false, list: Bool = false,
                    values: [String] = [], onlyWith: [String] = [], help: String) {
            (self.name, self.kind, self.required, self.positional, self.list) = (name, kind, required, positional, list)
            (self.values, self.onlyWith, self.help) = (values, onlyWith, help)
        }
    }

    /// The flags every command takes, read where an option may stand: never a value, never after a bare --.
    public enum Global: String, Sendable {
        case json = "--json", quiet = "-q", longQuiet = "--quiet", noLaunch = "--no-launch", help = "--help", shortHelp = "-h"
    }

    /// What `parse` read: the command's values, and the global flags given.
    public struct Parsed: Sendable {
        public var values: [String: String] = [:]
        public var globals: Set<Global> = []

        public var quiet: Bool { globals.contains(.quiet) || globals.contains(.longQuiet) }
        public var help: Bool { globals.contains(.help) || globals.contains(.shortHelp) }
    }

    /// The Claude session running the command and its folder: the CLI adds them to every request.
    public static let sessionArg = "_session"
    public static let cwdArg = "_cwd"
    /// Flags a release retired, accepted and dropped on every command for one more: sessions on the last plugin still pass them.
    public static let retired: Set<String> = ["not-mine"]

    public var name: String
    public var summary: String
    public var params: [Param]
    public var example: String
    /// The shape of its `--json` result, for `hq help <command>`.
    public var output: String
    /// Only reads. Agents may run it without asking.
    public var readOnly: Bool
    /// Removes data or cannot be undone. Without --yes it only reports what it would do.
    public var destructive: Bool
    /// HQ's own plumbing (`hook`): no actor, no edit log, and only `hq help <name>` and `--json` list it.
    public var `internal`: Bool

    public init(name: String, summary: String, params: [Param] = [], example: String, output: String = "", readOnly: Bool = false,
                destructive: Bool = false, internal: Bool = false) {
        (self.name, self.summary, self.params, self.example, self.output) = (name, summary, params, example, output)
        (self.readOnly, self.destructive, self.`internal`) = (readOnly, destructive, `internal`)
    }

    /// A key a request may carry: a param, --yes when destructive, and the session and folder the CLI adds.
    public func takes(_ key: String) -> Bool {
        params.contains { $0.name == key } || (destructive && key == "yes") || key == Self.sessionArg || key == Self.cwdArg
    }

    /// --name value, --name=value, --flag, and positional values, checked against the params; the global flags where an option may stand.
    public func parse(_ words: [String]) throws -> Parsed {
        var parsed = Parsed()
        var positional = params.filter(\.positional)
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
                parsed.globals.insert(global)
                index += 1
                continue
            }
            if !optionsDone, let (name, inline) = Self.option(word) {
                if Self.retired.contains(name) { index += 1; continue }
                if name == "yes", destructive { parsed.values["yes"] = "true"; index += 1; continue }
                guard let param = params.first(where: { $0.name == name }) else {
                    let near = Self.near(name, params.filter { !$0.positional }.map(\.name)).map { "--" + $0 }
                    let hint = near.isEmpty ? "" : " (did you mean \(near.joined(separator: " or "))?)"
                    throw AgentError.usage("\(self.name) has no option --\(name)\(hint). Run `hq \(self.name) --help`")
                }
                if let inline {
                    try Self.set(param, param.kind == .boolean && inline.isEmpty ? "true" : inline, in: &parsed.values)
                    index += 1
                    continue
                }
                let next = index + 1 < words.count ? words[index + 1] : nil
                if param.kind == .boolean, next == nil || next!.hasPrefix("--") || !["true", "false", "yes", "no"].contains(next!.lowercased()) {
                    try Self.set(param, "true", in: &parsed.values)
                    index += 1
                } else {
                    guard let next else { throw AgentError.usage("--\(name) needs a value") }
                    try Self.set(param, next, in: &parsed.values)
                    index += 2
                }
            } else {
                guard let param = positional.first else { throw AgentError.usage("unexpected \"\(word)\". Run `hq \(name) --help`") }
                // A list takes every word left: `task show T-12 T-13`.
                if param.list, let old = parsed.values[param.name] { parsed.values[param.name] = old + "," + word } else { parsed.values[param.name] = word }
                if !param.list { positional.removeFirst() }
                index += 1
            }
        }
        // `--help` shows the usage: nothing is required.
        if parsed.help { return parsed }
        for param in params where param.required {
            let shown = param.positional ? "<\(param.name)>" : "--\(param.name)"
            guard let value = parsed.values[param.name] else { throw AgentError.usage("missing \(shown). Example: \(example)") }
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AgentError.usage("\(shown) is empty: check the variable you passed. Example: \(example)")
            }
        }
        return parsed
    }

    /// A list option given twice keeps both; any other, twice with two values, is a mistake.
    private static func set(_ param: Param, _ value: String, in values: inout [String: String]) throws {
        guard let old = values[param.name] else { values[param.name] = value; return }
        if param.list {
            values[param.name] = old + "," + value
        } else if old != value {
            throw AgentError.usage("--\(param.name) is given twice (\"\(old)\" and \"\(value)\"): give it once")
        }
    }

    /// The names that share a hyphenated word with one given: --add-tag for --tag, --tag for --add-tag.
    public static func near(_ name: String, _ names: [String]) -> [String] {
        let words = Set(name.lowercased().split(separator: "-"))
        return names.filter { $0 != name && !words.isDisjoint(with: $0.lowercased().split(separator: "-")) }
    }

    /// `--project=HQ` → ("project", "HQ"); `--all` → ("all", nil); anything else isn't an option.
    private static func option(_ word: String) -> (String, String?)? {
        guard word.hasPrefix("--"), word.count > 2 else { return nil }
        let body = word.dropFirst(2)
        let name = body.prefix { $0 != "=" }
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0 == "-" }) else { return nil }
        return (String(name), name.count < body.count ? String(body.dropFirst(name.count + 1)) : nil)
    }
}
