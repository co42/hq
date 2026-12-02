import Foundation
import HQKit

/// Answers from a session's window (T-965): the key each button types per wait, one key and only once, nothing when the wait
/// changed or HQ can't tell its dialog; a press reads the wait and its ping.
extension SelfTest {
    static func answerChecks(_ model: AppModel) async {
        let id = "5e550000-0000-4000-8000-0000000000c5", tty = "/dev/ttys0c5"
        event("SessionStart", id, #","source":"startup""#)
        event("UserPromptSubmit", id, #","prompt":"Rotate the secrets""#)
        guard var item = model.session(id) else { return check("answers from its window", false, "no session") }
        item.pid = 999_965
        item.tty = tty
        model.put(item)
        let question = #","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which identity?","multiSelect":false,"options":[{"label":"Per pool"},{"label":"Shared"}]}]}"#
        func since() -> Date { model.session(id)?.status.since ?? .distantPast }
        func answers() -> [WaitAnswer] { model.session(id)?.live.answers ?? [] }
        func typed(_ answer: WaitAnswer, at: Date? = nil) -> String? {
            let count = model.ghosttyLog.count
            model.answer(id, answer, since: at ?? since())
            return model.ghosttyLog.count > count ? model.ghosttyLog.last : nil
        }

        event("PreToolUse", id, question)
        _ = agent("ping", ["text": "Which identity?", "_session": id])
        await expect("its ping's banner is out before the answer", model.ghosttyLog.contains { $0.hasPrefix("banner Rotate the secrets: Which identity?") })
        check("a single-choice question's options are its answers", answers() == [.option(1), .option(2)], "\(answers())")
        check("before a press its card blinks and its ping waits", model.blinks(model.session(id)!) && model.session(id)?.ping != nil)
        check("an option types its digit alone: no Return, no emptying the input", typed(.option(2)) == "press 2 in \(tty)",
              model.ghosttyLog.last ?? "-")
        check("a press reads the wait as a look at its terminal: no blink, its ping read",
              !model.blinks(model.session(id)!) && model.session(id)?.ping == nil)
        check("a second click types nothing", typed(.option(1)) == nil && answers().isEmpty, model.ghosttyLog.last ?? "-")

        event("PostToolUse", id, #","tool_name":"AskUserQuestion""#)
        event("PreToolUse", id, question)
        let asked = since()
        event("PostToolUse", id, #","tool_name":"AskUserQuestion""#)
        check("answered in its terminal: a button left on screen types nothing", typed(.option(1), at: asked) == nil)
        event("PreToolUse", id, question)
        check("a new question: the old one's button types nothing", since() != asked && typed(.option(1), at: asked) == nil)
        event("PostToolUse", id, #","tool_name":"AskUserQuestion""#)

        event("PreToolUse", id, #","tool_name":"ExitPlanMode","tool_input":{"plan":"1. Rotate","planFilePath":"/tmp/HQ-selftest-plan.md"}"#)
        check("a plan's Approve types 1, its first Yes", answers() == [.approve] && typed(.approve) == "press 1 in \(tty)", model.ghosttyLog.last ?? "-")
        event("PostToolUse", id, #","tool_name":"ExitPlanMode""#)

        let bash = #","tool_name":"Bash","tool_input":{"command":"kubectl rollout restart deploy/api"}"#
        event("PermissionRequest", id, bash)
        check("a permission's Allow types 1", answers() == [.allow, .deny] && typed(.allow) == "press 1 in \(tty)", model.ghosttyLog.last ?? "-")
        event("PostToolUse", id, bash)
        event("PermissionRequest", id, bash)
        check("its Deny presses Escape", typed(.deny) == "press escape in \(tty)", model.ghosttyLog.last ?? "-")
        event("PostToolUse", id, bash)

        // What HQ can't tell: no buttons, nothing typed.
        event("PermissionRequest", id, bash)
        event("PermissionRequest", id, #","tool_name":"Edit","tool_input":{"file_path":"/tmp/x"}"#)
        check("two permissions at once: none, the dialog's one unknown", answers().isEmpty && typed(.allow) == nil)
        event("PostToolUse", id, bash)
        event("PreToolUse", id, #","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"A?","options":[{"label":"x"},{"label":"y"}]},{"question":"B?","options":[{"label":"z"},{"label":"w"}]}]}"#)
        check("two questions: none, its dialog needs Submit", answers().isEmpty && typed(.option(1)) == nil)
        event("PostToolUse", id, #","tool_name":"AskUserQuestion""#)
        event("Elicitation", id, #","mcp_server_name":"linear","message":"Pick a team""#)
        check("an MCP form: none", answers().isEmpty && typed(.allow) == nil)
        model.sessions.removeAll { $0.id == id }
    }
}
