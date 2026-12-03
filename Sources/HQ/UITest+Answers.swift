import AppKit
import HQKit

/// A question HQ holds is answered in its session's window (T-976): keys and real clicks in the form, and the waiting
/// `hq hook --answer` prints the decision.
extension UITest {
    static func answerForm(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55"
        let questions = #"{"questions":[{"question":"Which **budget**?","header":"Budget","multiSelect":false,"options":[{"label":"Per upload","description":"3 in all"},{"label":"Per part","description":"3 each","preview":"```\nper part\n```"}]},{"question":"Which sizes?","header":"Sizes","multiSelect":true,"options":[{"label":"S","description":"Small"},{"label":"L","description":"Large"}]}]}"#
        let waiter = SelfTest.Waiter(#"{"hook_event_name":"PermissionRequest","session_id":"\#(asks)","cwd":"/tmp","tool_name":"AskUserQuestion","tool_input":\#(questions)}"#)
        await check("HQ holds the seed session's question", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await check("its window opens on the form, its keys taken", ui.anchor("answer-question-0") != nil && model.answerKeys?.prompt == model.prompt(of: asks)?.id)

        // 1 picks the first option and moves on to the multi-select question, as the terminal does.
        await ui.key("1", code: 18)
        await check("1 picks Per upload and moves to the next question", ui.anchor("answer-question-1") != nil)

        // Back on the first question, Type something gets every digit and space: no option picked, no question moved.
        await ui.click(await ui.steadyAnchor("answer-tab-0"), inSheet: true)
        await ui.click(await ui.steadyAnchor("answer-own"), inSheet: true)
        await ui.type("12 3")
        await ui.settle()
        await check("typing 12 3 in Type something stays on its question", ui.anchor("answer-question-0") != nil && ui.anchor("answer-question-1") == nil)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        await check("Next goes to the second question", ui.anchor("answer-question-1") != nil)
        await ui.key("1", code: 18)
        await ui.click(await ui.steadyAnchor("answer-option-2"), inSheet: true)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        await check("Next shows every answer on Submit", ui.anchor("answer-summary") != nil)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        let done = await waiter.exit(within: 3)
        let object = (try? JSONSerialization.jsonObject(with: Data(done.printed.utf8))) as? [String: Any]
        let input = ((object?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any])?["updatedInput"] as? [String: Any]
        await check("Send gives the waiting hook both answers: the typed text whole, both sizes", done.exited
                    && input?["answers"] as? [String: String] == ["Which **budget**?": "12 3", "Which sizes?": "S, L"], done.printed)
        await check("the window says Sent with the answers", model.answerNotes[asks] == .sent("12 3 · S, L") && ui.anchor("answer-note-line") != nil)
        await check("the form's keys go with it", model.answerKeys == nil)
        model.closeModal()

        // A plan: Return in its feedback field sends the feedback, never an approval; Approve sets auto mode.
        let plans = "83b6ab7a-8155-40ac-b149-16e2b8313b81"
        let event = ##"{"hook_event_name":"PermissionRequest","session_id":"\##(plans)","cwd":"/tmp","tool_name":"ExitPlanMode","tool_input":{"plan":"# Cache budget\n\n1. Measure"}}"##
        var plan = SelfTest.Waiter(event)
        await check("HQ holds the seed session's plan", model.prompt(of: plans)?.kind == .plan, within: 3)
        model.open(.session(plans))
        await check("its window shows the plan with Approve", ui.anchor("answer-plan") != nil && ui.anchor("answer-approve") != nil)
        await ui.click(await ui.steadyAnchor("answer-feedback"), inSheet: true)
        await ui.type("Smaller steps")
        await ui.key(.return)
        var sent = await plan.exit(within: 3)
        var decision = Self.decision(sent.printed)
        await check("Return in the feedback field sends the feedback, not an approval", sent.exited
                    && decision?["behavior"] as? String == "deny" && decision?["message"] as? String == "Smaller steps", sent.printed)
        await check("the window says the feedback went", model.answerNotes[plans] == .sent("Sent back: Smaller steps") && ui.anchor("answer-approve") == nil)
        plan = SelfTest.Waiter(event)
        await check("a new plan replaces the Sent line with its form", ui.anchor("answer-approve") != nil, within: 3)
        await ui.click(await ui.steadyAnchor("answer-approve"), inSheet: true)
        sent = await plan.exit(within: 3)
        decision = Self.decision(sent.printed)
        await check("Approve allows the plan in auto mode", sent.exited && decision?["behavior"] as? String == "allow"
                    && (decision?["updatedPermissions"] as? [[String: Any]])?.first?["mode"] as? String == "auto", sent.printed)
        await check("the window says Approved", model.answerNotes[plans] == .sent("Approved, auto mode"))
        model.closeModal()

        // A permission: Always Allow adds the rules Claude Code suggested.
        let runs = "5eed0000-0000-4000-8000-00000000000b"
        let rules = #"[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"kubectl rollout restart"}],"behavior":"allow","destination":"localSettings"}]"#
        let request = SelfTest.Waiter(#"{"hook_event_name":"PermissionRequest","session_id":"\#(runs)","cwd":"/tmp","tool_name":"Bash","tool_input":{"command":"kubectl rollout restart deploy/registry-api"},"permission_suggestions":\#(rules)}"#)
        await check("HQ holds the seed session's permission", model.prompt(of: runs)?.kind == .permission, within: 3)
        model.open(.session(runs))
        await check("its window shows the command with Allow and Always Allow",
                    ui.anchor("answer-input") != nil && ui.anchor("answer-allow") != nil && ui.anchor("answer-always") != nil)
        await ui.click(await ui.steadyAnchor("answer-always"), inSheet: true)
        sent = await request.exit(within: 3)
        decision = Self.decision(sent.printed)
        await check("Always Allow allows it and adds the suggested rule", sent.exited && decision?["behavior"] as? String == "allow"
                    && (decision?["updatedPermissions"] as? [[String: Any]])?.first?["destination"] as? String == "localSettings", sent.printed)
        await check("the window says Always allowed", model.answerNotes[runs] == .sent("Always allowed"))
        model.closeModal()
    }

    /// A long question and a long plan: their bodies scroll in the form, the buttons stay in the window.
    static func answerScroll(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55", plans = "83b6ab7a-8155-40ac-b149-16e2b8313b81"
        let steps = (1...40).map { "\($0). A step of a long question, with enough words in it to wrap across the column of the form." }
        let preview = "```\n" + (1...60).map { "line \($0)" }.joined(separator: "\n") + "\n```"
        let question: [String: Any] = ["questions": [["question": steps.joined(separator: "\n"), "header": "Long", "multiSelect": false,
                                                       "options": [["label": "One", "description": "The first", "preview": preview],
                                                                   ["label": "Two", "description": "The second"]]]]]
        let asking = SelfTest.Waiter(request(asks, "AskUserQuestion", question))
        await check("HQ holds the long question", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await check("a long question's body scrolls in the form, its buttons in the window",
                    inSheet("answer-send", ui) && inSheet("answer-decline", ui) && taller("answer-question-0", than: "answer-body", ui), within: 3)
        await ui.click(await ui.steadyAnchor("answer-decline"), inSheet: true)
        let declined = await asking.exit(within: 3)
        await check("Decline ends the long question", declined.exited)
        model.closeModal()

        let plan = "# A long plan\n\n" + steps.map { "- " + $0 }.joined(separator: "\n")
        let planning = SelfTest.Waiter(request(plans, "ExitPlanMode", ["plan": plan]))
        await check("HQ holds the long plan", model.prompt(of: plans) != nil, within: 3)
        model.open(.session(plans))
        await check("a long plan scrolls in the form, Approve and its feedback in the window",
                    inSheet("answer-approve", ui) && inSheet("answer-feedback", ui) && taller("answer-plan", than: "answer-body", ui), within: 3)
        await ui.click(await ui.steadyAnchor("answer-approve-ask"), inSheet: true)
        let approved = await planning.exit(within: 3)
        await check("Approve, Ask Before Edits ends the long plan", approved.exited)
        model.closeModal()
    }

    /// A PermissionRequest for a hook to wait on.
    static func request(_ session: String, _ tool: String, _ input: [String: Any]) -> String {
        let event: [String: Any] = ["hook_event_name": "PermissionRequest", "session_id": session, "cwd": "/tmp", "tool_name": tool, "tool_input": input]
        return (try? JSONSerialization.data(withJSONObject: event)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// The anchored view lies whole in the sheet, the page not scrolled to it.
    private static func inSheet(_ name: String, _ ui: Driver) -> Bool {
        guard let sheet = ui.window.attachedSheet, let bounds = sheet.contentView?.bounds, let frame = ui.anchorFrame(name) else { return false }
        return bounds.contains(frame)
    }

    /// The content is taller than what shows of it.
    private static func taller(_ content: String, than shown: String, _ ui: Driver) -> Bool {
        guard let inner = ui.anchorFrame(content), let outer = ui.anchorFrame(shown) else { return false }
        return inner.height > outer.height + 1
    }

    /// The decision a waiting hook printed.
    private static func decision(_ printed: String) -> [String: Any]? {
        let object = (try? JSONSerialization.jsonObject(with: Data(printed.utf8))) as? [String: Any]
        return (object?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
    }
}
