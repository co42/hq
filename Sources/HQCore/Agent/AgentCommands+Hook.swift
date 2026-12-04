import Foundation
import HQKit

extension AgentCommands {
    static let hook: [AgentCommand] = [
        AgentCommand(name: "hook", summary: "Report a Claude Code hook event (used by the hq plugin). Always exits 0; while HQ is off, the event waits for its next launch.",
                     params: [.init(name: "event", help: "the hook's JSON, read from stdin by the CLI"),
                              .init(name: "pid", kind: .integer, help: "Claude's process, added by the CLI"),
                              .init(name: "tty", help: "Claude's terminal, added by the CLI"),
                              .init(name: "ghostty", kind: .boolean, help: "true when Claude runs in Ghostty, added by the CLI"),
                              .init(name: "at", help: "when it happened (ISO 8601), for an event HQ replays after being off"),
                              .init(name: "answer", kind: .boolean, help: "a PermissionRequest HQ may answer: the reply says which prompt the connection waits for, and it waits for the user's answer"),
                              .init(name: "again", kind: .boolean, help: "with answer: the same request again, after the HQ that held it quit; held again only while its session still waits")],
                     example: "echo '{\"hook_event_name\":\"Stop\",\"session_id\":\"…\"}' | hq hook", output: "{received, context (SessionStart), wait (answer)}", internal: true) { args, model in
            model.lastHookEvent = .now
            guard let json = args.string("event"),
                  var event = HookEvent(json: Data(json.utf8), pid: args.string("pid").flatMap(Int32.init),
                                        tty: args.string("tty"), inGhostty: try args.bool("ghostty")) else {
                return AgentResult(["received": false], text: "")
            }
            event.at = args.string("at").flatMap { try? Date($0, strategy: .iso8601) }
            let answers = try args.bool("answer") == true
            // Asked again after a restart: the session's state is already the store's, only the prompt comes back.
            if answers, try args.bool("again") == true {
                return AgentResult(model.openPrompt(Data(json.utf8), for: event, again: true).map { ["received": true, "wait": $0.uuidString] } ?? ["received": true], text: "")
            }
            model.receive(event)
            // SessionStart's stdout reaches Claude: a short note on what it works on.
            if event.name == .sessionStart { return AgentResult(["received": true, "context": model.startContext(event.sessionID)], text: "") }
            if answers, event.at == nil, let id = model.openPrompt(Data(json.utf8), for: event) {
                model.unheld[event.sessionID] = nil
                return AgentResult(["received": true, "wait": id.uuidString], text: "")
            }
            if event.name == .permissionRequest, model.session(event.sessionID)?.status.needsYou == true {
                model.unheld[event.sessionID] = event.at != nil ? .wasOff : answers ? .cantAnswer : .oldHook
            }
            return AgentResult(["received": true], text: "")
        },
    ]
}
