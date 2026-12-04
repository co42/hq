import Foundation
import HQKit
@testable import HQCore

extension SelfTest {
    /// One check of the CLI: a call as a session or the terminal makes it, or argv as hq parses it, and what must come back.
    struct CLIRow {
        enum Expect {
            case done                                                               // no error
            case refused(code: String? = nil, starts: String = "", has: [String] = [])  // code nil: any
            case unchanged                                                          // a note that starts "Nothing changed"
            case fields([String: Any])                                              // result fields, equal as JSON
            case reply((JSONObject) -> Bool)
            case text((String) -> Bool)                                             // what hq prints
            case printed((JSONObject, String) -> Bool)                              // the result and what hq prints
            case parsed([String: String])                                           // what argv parses to
        }
        var name: String
        var command: String
        var args: [String: String] = [:]
        var argv: [String]?
        var session: String?
        var expect: Expect
        var holds: () -> Bool = { true }

        init(_ name: String, _ command: String, _ args: [String: String], as session: String? = nil, _ expect: Expect, holds: @escaping () -> Bool = { true }) {
            self.name = name
            self.command = command
            self.args = args
            self.session = session
            self.expect = expect
            self.holds = holds
        }

        init(_ name: String, parse command: String, _ argv: [String], _ expect: Expect) {
            self.name = name
            self.command = command
            self.argv = argv
            self.expect = expect
        }
    }

    /// Runs the rows in order, each through `agentReply` (or the CLI's parser), and checks each by its name; `look` adds what the model shows to a failure.
    static func runRows(_ rows: [CLIRow], as session: String? = nil, look: (() -> String)? = nil) {
        for row in rows {
            let (ok, seen) = row.argv.map { parsed(row, $0) } ?? called(row, as: row.session ?? session)
            let held = ok && row.holds()
            check(row.name, held, held ? "" : [seen, look?() ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }

    private static func called(_ row: CLIRow, as session: String?) -> (Bool, String) {
        let reply = agentReply(row.command, session.map { row.args.merging(["_session": $0]) { mine, _ in mine } } ?? row.args)
        let result = reply["result"] as? JSONObject ?? reply
        let error = failure(result)
        let seen = error.map { "\($0.code): \($0.message)" } ?? "\(result)"
        switch row.expect {
        case .done: return (error == nil, seen)
        case .refused(let code, let starts, let has): return (refusal(error, code, starts, has), error == nil ? "taken: \(result)" : seen)
        case .unchanged:
            let note = result["note"] as? String
            return (note?.hasPrefix("Nothing changed") == true, note ?? seen)
        case .fields(let values):
            let shown = values.keys.sorted().map { "\($0): \(result[$0] ?? "none")" }.joined(separator: ", ")
            return (error == nil && values.allSatisfy { (result[$0.key] as? NSObject)?.isEqual($0.value) == true }, error == nil ? shown : seen)
        case .reply(let judge): return (judge(result), seen)
        case .text(let judge):
            let text = reply["text"] as? String ?? ""
            return (judge(text), text)
        case .printed(let judge):
            let text = reply["text"] as? String ?? ""
            return (judge(result, text), "\(result) · \(text)")
        case .parsed: return (false, "a parse row without argv")
        }
    }

    private static func parsed(_ row: CLIRow, _ argv: [String]) -> (Bool, String) {
        guard let command = AgentCommands.all.first(where: { $0.name == row.command }) else { return (false, "no command \(row.command)") }
        do {
            let values = try AgentCLI.parse(argv, for: command).values
            guard case .parsed(let want) = row.expect else { return (false, "parsed: \(values)") }
            return (want.allSatisfy { values[$0.key] == $0.value }, "\(values)")
        } catch {
            let thrown = (error as? AgentError).map { (code: $0.code, message: $0.message) } ?? (code: "", message: "\(error)")
            guard case .refused(let code, let starts, let has) = row.expect else { return (false, "\(thrown.code): \(thrown.message)") }
            return (refusal(thrown, code, starts, has), "\(thrown.code): \(thrown.message)")
        }
    }

    private static func refusal(_ error: (code: String, message: String)?, _ code: String?, _ starts: String, _ has: [String]) -> Bool {
        guard let error else { return false }
        return (code ?? error.code) == error.code && (starts.isEmpty || error.message.hasPrefix(starts)) && has.allSatisfy { error.message.contains($0) }
    }
}
