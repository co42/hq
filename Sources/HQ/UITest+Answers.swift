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
    }
}
