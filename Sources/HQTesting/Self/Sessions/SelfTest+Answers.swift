import AppKit
import HQKit
@testable import HQCore

/// Answers through `hq hook --answer` (PLAN.md §6, Answers): real hook processes on the test copy's socket.
extension SelfTest {
    /// A running `hq hook --answer` with the event on its stdin.
    final class Waiter {
        let process = Process()
        let output = Pipe()
        let started = Date.now
        /// hq launched: a hook that never ran never counts as exited.
        private(set) var launched = false

        init(_ event: String) {
            process.executableURL = AgentBinary.url
            process.arguments = ["hook", "--answer"]
            let input = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            launched = (try? process.run()) != nil
            TestReset.hooks.append(process)
            input.fileHandleForWriting.write(Data(event.utf8))
            try? input.fileHandleForWriting.close()
        }

        /// Its exit within `seconds`, and what it printed.
        func exit(within seconds: Double) async -> (launched: Bool, exited: Bool, printed: String, after: Double) {
            let deadline = Date.now.addingTimeInterval(seconds)
            while process.isRunning, Date.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
            guard launched, !process.isRunning else { return (launched, false, "", Date.now.timeIntervalSince(started)) }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            return (true, true, String(decoding: data, as: UTF8.self), Date.now.timeIntervalSince(started))
        }
    }

    private static func request(_ session: String, _ tool: String, _ input: String) -> String {
        #"{"hook_event_name":"PermissionRequest","session_id":"\#(session)","cwd":"/tmp","tool_name":"\#(tool)","tool_input":\#(input)}"#
    }

    private static func held(_ model: AppModel, _ session: String, within seconds: Double = 2) async -> PendingPrompt? {
        for _ in 0..<Int(seconds * 50) {
            if let prompt = model.prompt(of: session) { return prompt }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    static func answerChecks(_ model: AppModel) async {
        check("sessions.log names which answer went, never its text",
              PromptAnswer.approve(.default).kindLine == "approve default" && PromptAnswer.deny("keep out").kindLine == "deny with a reason"
                && PromptAnswer.feedback("Smaller steps").kindLine == "feedback"
                && PromptAnswer.answers(["Which?": .init(labels: ["A"])]).kindLine == "1 answer")
        let id = "a115e000-0000-4000-8000-000000000001"
        let question = #"{"questions":[{"question":"Which budget?","header":"Budget","multiSelect":false,"options":[{"label":"Per upload","description":"3 in all"},{"label":"Per part","description":"3 each"}]},{"question":"Which sizes?","header":"Size","multiSelect":true,"options":[{"label":"S","description":""},{"label":"L","description":""}]}]}"#
        _ = agent("hook", ["event": #"{"hook_event_name":"SessionStart","session_id":"\#(id)","cwd":"/tmp","source":"startup"}"#, "ghostty": "true"])
        let ask = { _ = agent("hook", ["event": #"{"hook_event_name":"PreToolUse","session_id":"\#(id)","cwd":"/tmp","tool_name":"AskUserQuestion","tool_input":\#(question)}"#]) }
        ask()

        // An answer from HQ: the hook prints the decision with every answer, then exits.
        var waiter = Waiter(request(id, "AskUserQuestion", question))
        let prompt = await held(model, id)
        check("HQ holds a question its session asks, with its options (T-976)",
              prompt?.kind == .question && prompt?.questions.count == 2 && prompt?.questions[0].options.map(\.label) == ["Per upload", "Per part"])
        if let prompt {
            let sent = model.answer(prompt.id, with: .answers(["Which budget?": .init(labels: ["Per upload"], note: "keep it simple"),
                                                                "Which sizes?": .init(labels: ["S", "L"])]))
            let done = await waiter.exit(within: 3)
            let object = (try? JSONSerialization.jsonObject(with: Data(done.printed.utf8))) as? [String: Any]
            let decision = (object?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
            let input = decision?["updatedInput"] as? [String: Any]
            check("the waiting hook prints HQ's answer and exits: allow, answers by question, multi-select joined, the note (T-976)",
                  sent && done.exited && decision?["behavior"] as? String == "allow"
                    && input?["answers"] as? [String: String] == ["Which budget?": "Per upload", "Which sizes?": "S, L"]
                    && ((input?["annotations"] as? [String: Any])?["Which budget?"] as? [String: String])?["notes"] == "keep it simple"
                    && (input?["questions"] as? [Any])?.count == 2,
                  "sent \(sent), \(done)")
            check("an answer sent leaves nothing held", model.prompts.isEmpty && PromptWaits.shared.count == 0)
        }

        // Its face on a card and in who waits focus its terminal while HQ holds the prompt; its state capsule and its banner
        // open its window on the form (T-996).
        ask()
        waiter = Waiter(request(id, "AskUserQuestion", question))
        if require("a held question to open by its face", await held(model, id)) != nil {
            model.closeModal()
            var logged = model.ghosttyLog.count
            model.openFace(id)
            let card = model.modal == nil && model.ghosttyLog.count == logged + 1
            logged = model.ghosttyLog.count
            if let item = model.waitingItems.first(where: { $0.session?.id == id }) { model.focusWaiting(item) }
            let waits = model.modal == nil && model.ghosttyLog.count == logged + 1
            check("a waiting face (card, who waits) focuses its terminal even with a prompt HQ holds (T-996)", card && waits && model.prompt(of: id) != nil,
                  "card \(card), who waits \(waits), \(model.ghosttyLog.suffix(2))")
            logged = model.ghosttyLog.count
            model.openState(id)
            let capsule = model.modal == .session(id)
            model.closeModal()
            model.openFromBanner(clicked: CACurrentMediaTime(), opens: "session:\(id)")
            let banner = model.modal == .session(id) && AppModel.bannerOpened.last == "answer \(id)"
            model.closeModal()
            check("its state capsule or banner opens its window on the prompt HQ holds, never its terminal (T-976, T-996)",
                  capsule && banner && model.ghosttyLog.count == logged, "capsule \(capsule), banner \(banner), \(model.ghosttyLog.suffix(1))")
            if let prompt = model.prompt(of: id) { model.dropPrompt(prompt.id) }
            _ = await waiter.exit(within: 3)
            model.openFace(id)
            check("with no prompt held, its face focuses its terminal", model.modal == nil && model.ghosttyLog.count > logged, "\(model.ghosttyLog.suffix(1))")
        }

        // Answered in the terminal: the tool runs, HQ ends the wait, the hook prints nothing, a late answer reaches nothing.
        ask()
        waiter = Waiter(request(id, "AskUserQuestion", question))
        if let late = require("the question to answer in the terminal", await held(model, id)) {
            _ = agent("hook", ["event": #"{"hook_event_name":"PostToolUse","session_id":"\#(id)","cwd":"/tmp","tool_name":"AskUserQuestion","tool_use_id":"t1"}"#])
            let done = await waiter.exit(within: 3)
            check("answered in the terminal: HQ ends the wait and its hook exits printing nothing (T-976)",
                  done.exited && done.printed.isEmpty && model.prompt(of: id) == nil, "\(done)")
            check("a late answer is never sent", !model.answer(late.id, with: .answers(["Which budget?": .init(labels: ["Per part"])])))
        } else {
            check("answered in the terminal: HQ ends the wait and its hook exits printing nothing (T-976)", false, "not held")
        }

        // Esc in the terminal kills the hook: HQ drops the prompt.
        ask()
        waiter = Waiter(request(id, "AskUserQuestion", question))
        if require("a held question to open by its face", await held(model, id)) != nil {
            waiter.process.terminate()
            var dropped = false
            for _ in 0..<100 where !dropped {
                try? await Task.sleep(for: .milliseconds(20))
                dropped = model.prompt(of: id) == nil && PromptWaits.shared.count == 0
            }
            check("a hook Claude Code kills (Esc, No, /exit) drops its prompt within a second (T-976)", dropped)
        }

        // A PermissionRequest with no PreToolUse before it (lost while HQ restarted, T-997): still a question, or a plan.
        let alone = "a115e000-0000-4000-8000-000000000002"
        _ = agent("hook", ["event": #"{"hook_event_name":"SessionStart","session_id":"\#(alone)","cwd":"/tmp","source":"startup"}"#, "ghostty": "true"])
        let solo = #"{"hook_event_name":"%@","session_id":"\#(alone)","cwd":"/tmp","tool_name":"%@","tool_input":%@}"#
        _ = agent("hook", ["event": String(format: solo, "UserPromptSubmit", "", "{}")])
        waiter = Waiter(request(alone, "AskUserQuestion", question))
        let asking = await held(model, alone)
        let asks = model.session(alone)
        check("a question held without its PreToolUse shows as a question, its options in the form (T-997)",
              asking?.kind == .question && asks?.status.state == .waiting(.question) && asks?.question == "Which budget?"
                && asks?.options == ["Per upload", "Per part"],
              "held \(String(describing: asking?.kind)), \(String(describing: asks?.status.state)), \(String(describing: asks?.options))")
        if let asking { model.dropPrompt(asking.id) }
        _ = await waiter.exit(within: 3)
        _ = agent("hook", ["event": String(format: solo, "PostToolUse", "AskUserQuestion", "{}")])
        waiter = Waiter(request(alone, "ExitPlanMode", ##"{"plan":"# Plan","planFilePath":"/tmp/hq-selftest-alone.md"}"##))
        let planning = await held(model, alone)
        let plans = model.session(alone)
        check("a plan held without its PreToolUse shows as a plan (T-997)",
              planning?.kind == .plan && plans?.status.state == .waiting(.plan) && plans?.planPath == "/tmp/hq-selftest-alone.md",
              "held \(String(describing: planning?.kind)), \(String(describing: plans?.status.state))")
        if let planning { model.dropPrompt(planning.id) }
        _ = await waiter.exit(within: 3)
        _ = agent("hook", ["event": String(format: solo, "SessionEnd", "", "{}")])

        // A plan: Approve allows it and sets the session's mode as the terminal's choice does; feedback denies it with the text.
        let plan = ##"{"plan":"# Plan\n\n1. Do it"}"##
        let answers: [(PromptAnswer, String)] = [(.approve(.auto), "auto"), (.feedback("Smaller steps"), "")]
        for (answer, mode) in answers {
            _ = agent("hook", ["event": #"{"hook_event_name":"PreToolUse","session_id":"\#(id)","cwd":"/tmp","tool_name":"ExitPlanMode","tool_input":\#(plan)}"#])
            waiter = Waiter(request(id, "ExitPlanMode", plan))
            let holding = await held(model, id)
            let sent = holding.map { $0.kind == .plan && model.answer($0.id, with: answer) } ?? false
            let done = await waiter.exit(within: 3)
            let object = (try? JSONSerialization.jsonObject(with: Data(done.printed.utf8))) as? [String: Any]
            let decision = (object?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
            if mode.isEmpty {
                check("a plan's feedback denies it with the user's text (T-976)",
                      sent && decision?["behavior"] as? String == "deny" && decision?["message"] as? String == "Smaller steps", "sent \(sent), \(done)")
            } else {
                let set = (decision?["updatedPermissions"] as? [[String: Any]])?.first
                check("a plan's \(answer.line) allows it with its input and sets the session's mode to \(mode) (T-976)",
                      sent && decision?["behavior"] as? String == "allow"
                        && (decision?["updatedInput"] as? [String: Any])?["plan"] as? String == "# Plan\n\n1. Do it"
                        && set?["type"] as? String == "setMode" && set?["mode"] as? String == mode && set?["destination"] as? String == "session",
                      "sent \(sent), \(done)")
            }
        }

        // A permission: Always Allow with Claude Code's own suggestions, Deny with the reason or a default one. PromptTests holds every answer.
        let suggestions = #"[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"mkdir -p out"}],"behavior":"allow","destination":"localSettings"}]"#
        let permission = #"{"hook_event_name":"PermissionRequest","session_id":"\#(id)","cwd":"/tmp","tool_name":"Bash","tool_input":{"command":"mkdir -p out","description":"Make the folder"},"permission_suggestions":\#(suggestions)}"#
        let rulings: [(PromptAnswer, String)] = [(.alwaysAllow, "allow"), (.deny("Not there"), "Not there"), (.deny(nil), "The user denied this.")]
        for (answer, expected) in rulings {
            waiter = Waiter(permission)
            let holding = await held(model, id)
            let shown = holding.map { $0.kind == .permission && $0.summary == "mkdir -p out" && $0.allows == "mkdir -p out commands" } ?? false
            let sent = holding.map { model.answer($0.id, with: answer) } ?? false
            let done = await waiter.exit(within: 3)
            let decision = ((try? JSONSerialization.jsonObject(with: Data(done.printed.utf8))) as? [String: Any])
                .flatMap { ($0["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any] }
            let added = (decision?["updatedPermissions"] as? [[String: Any]])?.first?["destination"] as? String
            let right = switch answer {
            case .alwaysAllow: decision?["behavior"] as? String == expected && added == "localSettings"
            default: decision?["behavior"] as? String == "deny" && decision?["message"] as? String == expected
            }
            check("a permission's \(answer.line) gives Claude Code its decision (T-976)", shown && sent && right, "shown \(shown), sent \(sent), \(done)")
        }

        // Quit hands every held prompt to the next HQ: its hook waits, asks again, and the new HQ holds it with the
        // session as it was; this run plays the next HQ (T-990).
        ask()
        waiter = Waiter(request(id, "AskUserQuestion", question))
        if let before = require("the question held before the quit", await held(model, id)) {
            let since = model.session(id)?.status.since
            model.saveForQuit()
            let handed = model.prompts.isEmpty && PromptWaits.shared.count == 0
            let quitting = await waiter.exit(within: 0.5)
            PromptWaits.shared.resume()
            check("Quit hands every held prompt over: HQ lets it go, its hook keeps waiting for the next HQ (T-990)",
                  quitting.launched && handed && !quitting.exited, "\(quitting)")
            let again = await held(model, id, within: 4)
            check("the hook asks the next HQ again: held again, the session as it was (T-990)",
                  again != nil && again?.id != before.id && model.session(id)?.status.since == since, "\(String(describing: again?.id))")
            let sent = again.map { model.answer($0.id, with: .answers(["Which budget?": .init(labels: ["Per part"])])) } ?? false
            let done = await waiter.exit(within: 3)
            check("an answer from the next HQ reaches the hook that waited across the restart (T-990)",
                  sent && done.exited && done.printed.contains("Per part"), "\(done)")
        }

        // A hook whose prompt HQ held came back after its session stopped waiting: not held, it exits with nothing.
        ask()
        waiter = Waiter(request(id, "AskUserQuestion", question))
        if require("a held question to open by its face", await held(model, id)) != nil {
            model.saveForQuit()
            PromptWaits.shared.resume()
            _ = agent("hook", ["event": #"{"hook_event_name":"PostToolUse","session_id":"\#(id)","cwd":"/tmp","tool_name":"AskUserQuestion","tool_input":\#(question)}"#])
            let late = await waiter.exit(within: 4)
            check("a prompt that came back after its session stopped waiting isn't held: its hook exits with nothing (T-990)",
                  late.exited && late.printed.isEmpty && model.prompt(of: id) == nil, "\(late)")
        }

        // Another session's events go through while a prompt waits; a request HQ won't hold exits at once with nothing.
        ask()
        waiter = Waiter(request(id, "AskUserQuestion", question))
        _ = await held(model, id)
        let otherID = "a115e000-0000-4000-8000-0000000000ff"
        let other = Waiter(request(otherID, "Bash", #"{"command":"ls"}"#))
        let otherSent = await held(model, otherID).map { model.answer($0.id, with: .allow) } ?? false
        let quick = await other.exit(within: 3)
        // In order: it exits while the first hook still waits, which only Stop below ends.
        let firstWaited = waiter.process.isRunning
        check("another session's request goes through while one waits: held at once, answered on its own (T-976)",
              otherSent && quick.exited && quick.printed.contains("allow") && firstWaited && model.prompt(of: id) != nil,
              String(format: "%.2f s", quick.after) + ", the first still waiting: \(firstWaited)")
        _ = agent("hook", ["event": #"{"hook_event_name":"SessionEnd","session_id":"\#(otherID)","cwd":"/tmp","reason":"other"}"#])
        let unreadID = otherID.replacingOccurrences(of: "ff", with: "fe")
        let unread = await Waiter(request(unreadID, "AskUserQuestion", #"{"questions":[]}"#)).exit(within: 3)
        // In order: before its session ends, while the first hook still waits, and never held.
        let unreadFirst = waiter.process.isRunning && model.prompt(of: unreadID) == nil
        check("a request HQ doesn't hold (a question it can't read) exits at once, printing nothing (T-976)",
              unread.exited && unread.printed.isEmpty && unreadFirst, String(format: "%.2f s", unread.after) + ", before the others: \(unreadFirst)")
        _ = agent("hook", ["event": #"{"hook_event_name":"SessionEnd","session_id":"a115e000-0000-4000-8000-0000000000fe","cwd":"/tmp","reason":"other"}"#])
        _ = agent("hook", ["event": #"{"hook_event_name":"Stop","session_id":"\#(id)","cwd":"/tmp"}"#])
        let stopped = await waiter.exit(within: 3)
        check("Stop ends every wait of its session", stopped.exited && stopped.printed.isEmpty && model.prompts.isEmpty)
        _ = agent("hook", ["event": #"{"hook_event_name":"SessionEnd","session_id":"\#(id)","cwd":"/tmp","reason":"other"}"#])
        await unheldChecks(model)
    }

    /// A prompt HQ doesn't hold: its window says why, its title says only what it asks, and the tool's description shows (T-985).
    private static func unheldChecks(_ model: AppModel) async {
        let id = "a115e000-0000-4000-8000-000000000002"
        let bash = #""tool_name":"Bash","tool_input":{"command":"kubectl delete pod check-xid -n gpu","description":"Delete check pod and uncordon the node"}"#
        func hook(_ name: String, _ extra: String = "", _ args: [String: String] = [:]) {
            _ = agent("hook", args.merging(["event": "{\"hook_event_name\":\"\(name)\",\"session_id\":\"\(id)\",\"cwd\":\"/tmp\"\(extra)}"]) { $1 })
        }
        hook("SessionStart", #","source":"startup""#, ["ghostty": "true"])
        hook("PreToolUse", "," + bash)
        // An old hook: plain `hq hook` on PermissionRequest.
        hook("PermissionRequest", "," + bash)
        let item = model.session(id)
        check("a permission HQ doesn't hold keeps its description, its title only what it asks, and says why (T-985)",
              item?.status.state == .waiting(.permission) && item?.toolDetail == "Delete check pod and uncordon the node"
                && item?.toolInput == "kubectl delete pod check-xid -n gpu" && item?.askTitle == "Wants to run Bash"
                && model.prompt(of: id) == nil && model.unheld[id] == .oldHook,
              "\(String(describing: item?.askTitle)), \(String(describing: item?.toolDetail)), \(String(describing: model.unheld[id]))")
        hook("PermissionRequest", "," + bash, ["at": ISO8601DateFormatter().string(from: .now)])
        check("one asked while HQ wasn't running says so", model.unheld[id] == .wasOff, "\(String(describing: model.unheld[id]))")
        hook("PostToolUse", #","tool_name":"Bash""#)
        check("the reason goes once the session no longer waits", model.unheld[id] == nil)

        hook("PreToolUse", #","tool_name":"Bash","tool_input":{"command":"echo 2"}"#)
        check("a tool call in a working session is kept aside with its tool: nothing stored, nothing redrawn (T-986)",
              model.activity[id] != nil && model.heldTools[id]?.input == "echo 2" && model.session(id)?.toolInput != "echo 2",
              "\(String(describing: model.heldTools[id]))")
        // Only a Notification: the tool and its description come from its PreToolUse.
        hook("PreToolUse", "," + bash)
        hook("Notification", #","notification_type":"permission_prompt","message":"Claude needs your permission to use Bash""#)
        let notified = model.session(id)
        check("a permission seen only as a Notification shows its tool and description from its PreToolUse (T-985)",
              notified?.status.state == .waiting(.permission) && notified?.tool == "Bash" && notified?.toolDetail == "Delete check pod and uncordon the node",
              "\(String(describing: notified?.tool)), \(String(describing: notified?.toolDetail))")
        hook("PostToolUse", #","tool_name":"Bash""#)

        // A question and a plan through an old hook: the same short title and why as a permission.
        let ask = #""tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which **cache**?","header":"Cache","multiSelect":false,"options":[{"label":"LRU","description":"a"},{"label":"LFU","description":"b"}]},{"question":"Ship when?","header":"When","multiSelect":false,"options":[{"label":"Today","description":"c"},{"label":"Monday","description":"d"}]}]}"#
        hook("PreToolUse", "," + ask)
        hook("PermissionRequest", "," + ask)
        let asked = model.session(id)
        check("a question HQ doesn't hold is titled only what it asks, keeps its first question, and says why (T-985)",
              asked?.status.state == .waiting(.question) && asked?.askTitle == "Asks 2 questions" && asked?.question == "Which **cache**?"
                && asked?.options == ["LRU", "LFU"] && model.prompt(of: id) == nil && model.unheld[id] == .oldHook,
              "\(String(describing: asked?.askTitle)), \(String(describing: asked?.question)), \(String(describing: model.unheld[id]))")
        hook("PostToolUse", #","tool_name":"AskUserQuestion""#)
        let plan = ##""tool_name":"ExitPlanMode","tool_input":{"plan":"# Plan","planFilePath":"/tmp/hq-selftest-plan.md"}"##
        hook("PreToolUse", "," + plan)
        hook("PermissionRequest", "," + plan)
        let planned = model.session(id)
        check("a plan HQ doesn't hold is titled Plan ready for review and says why (T-985)",
              planned?.status.state == .waiting(.plan) && planned?.askTitle == "Plan ready for review"
                && model.prompt(of: id) == nil && model.unheld[id] == .oldHook,
              "\(String(describing: planned?.askTitle)), \(String(describing: model.unheld[id]))")
        hook("SessionEnd", #","reason":"other""#)
    }
}
