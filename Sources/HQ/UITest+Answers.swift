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
        await check("Next shows every answer on Review, its tab named so", ui.anchor("answer-summary") != nil && ui.anchor("answer-tab-review") != nil)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        let done = await waiter.exit(within: 3)
        let object = (try? JSONSerialization.jsonObject(with: Data(done.printed.utf8))) as? [String: Any]
        let input = ((object?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any])?["updatedInput"] as? [String: Any]
        await check("Send gives the waiting hook both answers: the typed text whole, both sizes", done.exited
                    && input?["answers"] as? [String: String] == ["Which **budget**?": "12 3", "Which sizes?": "S, L"], "\(done)")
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
                    && decision?["behavior"] as? String == "deny" && decision?["message"] as? String == "Smaller steps", "\(sent)")
        await check("the window says the feedback went", model.answerNotes[plans] == .sent("Sent back: Smaller steps") && ui.anchor("answer-approve") == nil)
        plan = SelfTest.Waiter(event)
        await check("a new plan replaces the Sent line with its form", ui.anchor("answer-approve") != nil, within: 3)
        await ui.click(await ui.steadyAnchor("answer-approve"), inSheet: true)
        sent = await plan.exit(within: 3)
        decision = Self.decision(sent.printed)
        await check("Approve allows the plan in auto mode", sent.exited && decision?["behavior"] as? String == "allow"
                    && (decision?["updatedPermissions"] as? [[String: Any]])?.first?["mode"] as? String == "auto", "\(sent)")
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
                    && (decision?["updatedPermissions"] as? [[String: Any]])?.first?["destination"] as? String == "localSettings", "\(sent)")
        await check("the window says Always allowed", model.answerNotes[runs] == .sent("Always allowed"))

        // A folder alone still offers Always Allow, saying what it allows; Allow, Switch to Auto Mode outside auto mode (T-990).
        let folders = #"[{"type":"addDirectories","directories":["/Users/me"],"destination":"session"}]"#
        func loop(_ mode: String) -> String {
            #"{"hook_event_name":"PermissionRequest","session_id":"\#(runs)","cwd":"/tmp","permission_mode":"\#(mode)","tool_name":"Bash","tool_input":{"command":"for f in ~/a ~/b; do [ -e \"$f\" ]; done"},"permission_suggestions":\#(folders)}"#
        }
        let outside = SelfTest.Waiter(loop("default"))
        await check("a loop over files in a folder outside the project offers Always Allow, saying it allows access to it",
                    model.prompt(of: runs)?.allows == "access to /Users/me" && ui.anchor("answer-always") != nil && ui.anchor("answer-allows") != nil, within: 3)
        await ui.click(await ui.steadyAnchor("answer-allow-auto"), inSheet: true)
        sent = await outside.exit(within: 3)
        decision = Self.decision(sent.printed)
        await check("Allow, Switch to Auto Mode allows it and sets the session's mode to auto", sent.exited && decision?["behavior"] as? String == "allow"
                    && (decision?["updatedPermissions"] as? [[String: Any]])?.first?["mode"] as? String == "auto", "\(sent)")
        await check("the window says Allowed, auto mode", model.answerNotes[runs] == .sent("Allowed, auto mode"))
        let inAuto = SelfTest.Waiter(loop("auto"))
        await check("a session already in auto mode is offered no switch to it",
                    ui.anchor("answer-allow") != nil && ui.anchor("answer-allow-auto") == nil && model.prompt(of: runs)?.mode == "auto", within: 3)
        await ui.click(await ui.steadyAnchor("answer-allow"), inSheet: true)
        _ = await inAuto.exit(within: 3)
    }

    /// Escape steps back one layer at a time: out of a field, back a question, then the modal closes, the prompt still held;
    /// a held form says nothing of the terminal (2026-12-03, Co).
    static func answerEscape(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55", plans = "83b6ab7a-8155-40ac-b149-16e2b8313b81", runs = "5eed0000-0000-4000-8000-00000000000b"
        func question(_ text: String, _ labels: [String]) -> [String: Any] {
            ["question": text, "header": text, "multiSelect": false, "options": labels.map { ["label": $0, "description": ""] }]
        }
        var typing: Bool { ui.window.attachedSheet?.firstResponder is NSText }
        let asking = SelfTest.Waiter(request(asks, "AskUserQuestion", ["questions": [question("Budget", ["Per upload", "Per part"]),
                                                                                    question("Size", ["Small", "Large"])]]))
        await check("HQ holds the two questions", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await check("a held question says nothing of the terminal", ui.anchor("answer-question-0") != nil && ui.anchor("answer-unheld") == nil, within: 3)

        await ui.click(await ui.steadyAnchor("answer-note"), inSheet: true)
        await ui.type("why")
        await check("the note field has the keyboard", typing)
        await ui.key(.escape)
        await check("Escape in the note leaves the field, the window open", model.modal == .session(asks) && !typing)
        await ui.key("1", code: 18)
        await check("then 1 picks again, moving to the second question", ui.anchor("answer-question-1") != nil)

        await ui.click(await ui.steadyAnchor("answer-own"), inSheet: true)
        await ui.type("Medium")
        await ui.key(.escape)
        await check("Escape in Type something leaves the field, the window open",
                    model.modal == .session(asks) && !typing && ui.anchor("answer-question-1") != nil)
        await ui.key(.up)
        await ui.key(.space)
        await check("then ↑ and Space choose Large, moving to Review", ui.anchor("answer-summary") != nil)

        await ui.key(.escape)
        await check("Escape on Review goes back to the second question", ui.anchor("answer-question-1") != nil && model.modal == .session(asks))
        await ui.key(.escape)
        await check("Escape on the second question's options goes back to the first", ui.anchor("answer-question-0") != nil && model.modal == .session(asks))
        await ui.key(.escape)
        await check("Escape on the first question closes the window, the question still held", model.modal == nil && model.prompt(of: asks) != nil)
        if let prompt = model.prompt(of: asks) { model.dropPrompt(prompt.id) }
        _ = await asking.exit(within: 3)

        // A plan's feedback field, then a permission's reason: Escape leaves the field, a second closes the window.
        for (session, tool, input, field) in [(plans, "ExitPlanMode", ["plan": "# Cache budget"] as [String: Any], "answer-feedback"),
                                              (runs, "Bash", ["command": "make release"], "answer-reason")] {
            let waiting = SelfTest.Waiter(request(session, tool, input))
            await check("HQ holds the \(tool)", model.prompt(of: session) != nil, within: 3)
            model.open(.session(session))
            await check("a held \(tool) says nothing of the terminal", ui.anchor(field) != nil && ui.anchor("answer-unheld") == nil, within: 3)
            await ui.click(await ui.steadyAnchor(field), inSheet: true)
            await ui.type("later")
            await ui.key(.escape)
            await check("Escape in the \(tool)'s field leaves it, the window open", model.modal == .session(session) && !typing)
            await ui.key(.escape)
            await check("a second Escape closes the \(tool)'s window, still held", model.modal == nil && model.prompt(of: session) != nil)
            if let prompt = model.prompt(of: session) { model.dropPrompt(prompt.id) }
            _ = await waiting.exit(within: 3)
        }
        model.open(.session(runs))
        await check("one HQ doesn't hold shows its why line", ui.anchor("answer-unheld") != nil, "\(model.session(runs)?.status.state as Any)", within: 3)
        // Just launched, a prompt the last HQ held may come back: no line sends it to the terminal until then (T-990).
        model.awaitsHandOver = true
        await ui.settle()
        await check("just launched, a waiting session HQ doesn't hold yet shows no terminal line", ui.anchor("answer-unheld") == nil)
        model.awaitsHandOver = false
        await check("then its why line shows", ui.anchor("answer-unheld") != nil, within: 3)
    }

    /// The next prompt of a session answered from its window replaces the Sent line at once, window open or not, with the
    /// events Claude Code sends: PreToolUse, the held PermissionRequest, PostToolUse once answered.
    static func answerNext(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55"
        let question: [String: Any] = ["questions": [["question": "Which budget?", "header": "Budget", "multiSelect": false,
                                                       "options": [["label": "Per upload", "description": ""], ["label": "Per part", "description": ""]]]]]
        let plan: [String: Any] = ["plan": "# Cache budget\n\n1. Measure"]
        func hook(_ name: String, _ tool: String, _ input: [String: Any]) {
            let event: [String: Any] = ["hook_event_name": name, "session_id": asks, "cwd": "/tmp", "tool_name": tool, "tool_input": input]
            let json = (try? JSONSerialization.data(withJSONObject: event)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            SelfTest.agent("hook", ["event": json])
        }
        func ask(_ tool: String, _ input: [String: Any]) -> SelfTest.Waiter {
            hook("PreToolUse", tool, input)
            return SelfTest.Waiter(request(asks, tool, input))
        }
        func answer() async {
            await ui.click(await ui.steadyAnchor("answer-option-1"), inSheet: true)
            await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        }
        var waiting = ask("AskUserQuestion", question)
        await check("HQ holds the first question", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await answer()
        _ = await waiting.exit(within: 3)
        hook("PostToolUse", "AskUserQuestion", question)
        await check("the open window says Sent", ui.anchor("answer-note-line") != nil && model.modal == .session(asks))

        waiting = ask("AskUserQuestion", question)
        await check("the next question replaces Sent in the open window at once", ui.anchor("answer-question-0") != nil && ui.anchor("answer-note-line") == nil,
                    "\(String(describing: model.answerNotes[asks])), \(String(describing: model.session(asks)?.status.state)), held \(model.prompt(of: asks)?.kind as Any)", within: 2)
        await check("its card waits on the user", model.session(asks)?.status.needsYou == true)
        model.answerNotes[asks] = .sent("Per upload")
        await check("a held prompt shows over a Sent line left behind", ui.anchor("answer-question-0") != nil && ui.anchor("answer-note-line") == nil)
        model.answerNotes[asks] = nil
        await answer()
        _ = await waiting.exit(within: 3)
        hook("PostToolUse", "AskUserQuestion", question)

        waiting = ask("ExitPlanMode", plan)
        await check("a plan after a question replaces Sent at once", ui.anchor("answer-approve") != nil && ui.anchor("answer-note-line") == nil,
                    "\(String(describing: model.answerNotes[asks])), \(String(describing: model.session(asks)?.status.state)), held \(model.prompt(of: asks)?.kind as Any)", within: 2)
        await check("its card waits on the plan", model.session(asks)?.status.state == .waiting(.plan))
        await ui.click(await ui.steadyAnchor("answer-approve"), inSheet: true)
        _ = await waiting.exit(within: 3)
        hook("PostToolUse", "ExitPlanMode", plan)

        // Window closed: the next one is held, its card waits, and its face opens the window on it.
        model.closeModal()
        waiting = ask("AskUserQuestion", question)
        await check("the next question, window closed, is held and its card waits",
                    model.prompt(of: asks) != nil && model.session(asks)?.status.needsYou == true, within: 3)
        _ = model.openAnswer(asks)
        await check("its window opens on the new form, not Sent", ui.anchor("answer-question-0") != nil && ui.anchor("answer-note-line") == nil, within: 2)
        if let prompt = model.prompt(of: asks) { model.dropPrompt(prompt.id) }
        _ = await waiting.exit(within: 3)
    }

    /// Type something on a single choice is a choice of its own: choosing or typing in it unpicks the option, an option picked
    /// again keeps the text for later; on a multi-select the text adds to the ticks (2026-12-03, Co).
    static func answerOwn(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55"
        func ask(_ multi: Bool) -> SelfTest.Waiter {
            SelfTest.Waiter(request(asks, "AskUserQuestion", ["questions": [["question": "Which budget?", "header": "Budget", "multiSelect": multi,
                                                                               "options": [["label": "Per upload", "description": ""], ["label": "Per part", "description": ""]]]]]))
        }
        func sent(_ waiting: SelfTest.Waiter) async -> [String: String]? {
            let done = await waiting.exit(within: 3)
            return (decision(done.printed)?["updatedInput"] as? [String: Any])?["answers"] as? [String: String]
        }
        var waiting = ask(false)
        await check("HQ holds the single choice", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        // As the window shows, AppKit lends Type something the keyboard and HQ takes it back: that chooses nothing.
        _ = await ui.steadyAnchor("answer-own")
        if let sheet = ui.window.attachedSheet, let content = sheet.contentView, let frame = ui.anchorFrame("answer-own"),
           let field = content.hitTest(NSPoint(x: frame.midX + frame.width / 4, y: frame.midY)) {
            sheet.makeFirstResponder(field)
            await ui.settle()
            let lent = sheet.firstResponder is NSText
            sheet.makeFirstResponder(nil)
            await ui.settle()
            await check("the keyboard lent to Type something as the window shows chooses nothing",
                        lent && ui.anchor("answer-picked-3") == nil, "lent \(lent) to \(String(describing: type(of: field)))")
        } else {
            await check("Type something's field in the sheet", false, "\(String(describing: ui.anchorFrame("answer-own")))")
        }
        await ui.click(await ui.steadyAnchor("answer-option-2"), inSheet: true)
        await check("Per part is picked", ui.anchor("answer-picked-2") != nil)
        await ui.click(await ui.steadyAnchor("answer-own"), inSheet: true)
        await check("choosing Type something unpicks Per part", ui.anchor("answer-picked-3") != nil && ui.anchor("answer-picked-2") == nil)
        await ui.type("Mine")
        await check("typing keeps Type something the only choice", ui.anchor("answer-picked-3") != nil && ui.anchor("answer-picked-2") == nil)
        await ui.key(.escape)
        await ui.click(await ui.steadyAnchor("answer-option-1"), inSheet: true)
        await check("picking Per upload again makes it the only choice", ui.anchor("answer-picked-1") != nil && ui.anchor("answer-picked-3") == nil)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        let got1 = await sent(waiting)
        await check("Send gives Per upload alone, not the text kept aside", got1 == ["Which budget?": "Per upload"], "\(String(describing: got1))")
        model.closeModal()

        waiting = ask(false)
        await check("HQ holds the next single choice", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await ui.click(await ui.steadyAnchor("answer-option-2"), inSheet: true)
        await ui.click(await ui.steadyAnchor("answer-own"), inSheet: true)
        await ui.type("Mine")
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        let got2 = await sent(waiting)
        await check("Send gives the typed text alone", got2 == ["Which budget?": "Mine"], "\(String(describing: got2))")
        model.closeModal()

        waiting = ask(true)
        await check("HQ holds the multi-select", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await ui.click(await ui.steadyAnchor("answer-option-1"), inSheet: true)
        await ui.click(await ui.steadyAnchor("answer-own"), inSheet: true)
        await ui.type("Per region")
        await check("on a multi-select the text adds to the tick", ui.anchor("answer-picked-1") != nil && ui.anchor("answer-picked-3") != nil)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        let got3 = await sent(waiting)
        await check("Send gives the tick and the text", got3 == ["Which budget?": "Per upload, Per region"], "\(String(describing: got3))")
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
    }

    /// A face focuses its terminal even with a prompt HQ holds; a click on its state capsule opens its window on the form,
    /// on a card and an open team's row (2026-12-03, T-996, Co).
    static func answerFace(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55"
        let question: [String: Any] = ["questions": [["question": "Which budget?", "header": "Budget", "multiSelect": false,
                                                       "options": [["label": "Per upload", "description": ""], ["label": "Per part", "description": ""]]]]]
        // As Claude Code asks: the tool's PreToolUse, then the PermissionRequest HQ holds.
        func ask(_ id: String) -> SelfTest.Waiter {
            let event: [String: Any] = ["hook_event_name": "PreToolUse", "session_id": id, "cwd": "/tmp", "tool_name": "AskUserQuestion", "tool_input": question]
            SelfTest.agent("hook", ["event": (try? JSONSerialization.data(withJSONObject: event)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"])
            return SelfTest.Waiter(request(id, "AskUserQuestion", question))
        }
        let asking = ask(asks)
        await check("HQ holds the card's question", model.prompt(of: asks) != nil, within: 3)
        guard let collection = ui.find(SessionGrid.CardCollection.self), let grid = collection.delegate as? SessionGrid.Coordinator,
              let card = Self.card(asks, collection, grid) else {
            return await check("the asking session's card", false)
        }
        ui.window.layoutIfNeeded()
        func focused(_ id: String, after logged: Int) -> Bool {
            model.ghosttyLog.count == logged + 1 && model.ghosttyLog.last == "focus \(model.session(id)?.tty ?? "-")" && model.modal == nil
        }
        var logged = model.ghosttyLog.count
        await press(collection, at: center(SessionGrid.CardView.face, in: card), ui)
        await check("a waiting card's face focuses its terminal, the question still held", focused(asks, after: logged) && model.prompt(of: asks) != nil,
                    "\(String(describing: model.modal)), \(model.ghosttyLog.suffix(1))")

        await ui.until { card.stateCapsule != nil }
        guard let capsule = card.stateCapsule else { return await check("the card's state capsule", false) }
        logged = model.ghosttyLog.count
        await press(collection, at: center(capsule, in: card), ui)
        await check("a click on its state capsule opens its window on the question, not its terminal",
                    model.modal == .session(asks) && ui.anchor("answer-question-0") != nil && model.ghosttyLog.count == logged,
                    "\(String(describing: model.modal)), \(model.ghosttyLog.suffix(1))", within: 2)
        model.closeModal()
        await ui.until { ui.window.attachedSheet == nil }
        if let prompt = model.prompt(of: asks) { model.dropPrompt(prompt.id) }
        _ = await asking.exit(within: 3)
        await press(collection, at: center(capsule, in: card), ui)
        await check("with no prompt held, the capsule still opens its window", model.modal == .session(asks) && model.ghosttyLog.count == logged,
                    "\(String(describing: model.modal))", within: 2)
        model.closeModal()
        await ui.until { ui.window.attachedSheet == nil }

        // A team's session: its face in the tray and on its open row focuses, its row's capsule opens the form.
        guard let lead = grid.ids.first(where: { !model.team(of: $0).isEmpty && model.session($0)?.isRunning == true }),
              let member = model.team(of: lead).map(\.session).first(where: { $0.isRunning && !$0.waitsOnUser }),
              let leadCard = Self.card(lead, collection, grid) else { return await check("a team with a running session", false) }
        let held = ask(member.id)
        await check("HQ holds the team's session's question", model.prompt(of: member.id) != nil, within: 3)
        await ui.until { leadCard.tray != .zero }
        if let content = leadCard.content, let face = SessionCard.traySpots(content, in: leadCard.tray).faces.first(where: { $0.id == member.id }) {
            logged = model.ghosttyLog.count
            await press(collection, at: center(face.rect, in: leadCard), ui)
            await check("its face in the tray focuses its terminal", focused(member.id, after: logged), "\(model.ghosttyLog.suffix(1))")
        } else {
            await check("its face in the tray", false)
        }
        model.toggleTeam(lead)
        guard let open = await openCard(ui), let row = open.rowFrame(member.id), let depth = model.team(of: lead).first(where: { $0.session.id == member.id })?.depth else {
            return await check("the open team's row", false)
        }
        logged = model.ghosttyLog.count
        await press(open, at: center(SessionCard.rowFace(depth: depth).offsetBy(dx: 0, dy: row.minY), in: open), ui)
        await check("its face on the open row focuses its terminal", focused(member.id, after: logged), "\(model.ghosttyLog.suffix(1))")
        await ui.until { open.stateCapsule(member.id) != nil }
        guard let rowCapsule = open.stateCapsule(member.id) else { return await check("the open row's state capsule", false) }
        await check("the row's capsule sits in its row", row.contains(NSPoint(x: rowCapsule.midX, y: rowCapsule.midY)), "\(rowCapsule) in \(row)")
        await press(open, at: center(rowCapsule, in: open), ui)
        await check("a click on the row's capsule opens its window on the question",
                    model.modal == .session(member.id) && ui.anchor("answer-question-0") != nil, "\(String(describing: model.modal)), held \(model.prompt(of: member.id) != nil), \(String(describing: model.session(member.id)?.status.state)), option \(ui.anchor("answer-option-0") != nil), sheet \(ui.window.attachedSheet != nil)", within: 2)
        model.closeModal()
        await ui.until { ui.window.attachedSheet == nil }
        model.foldTeam()
        if let prompt = model.prompt(of: member.id) { model.dropPrompt(prompt.id) }
        _ = await held.exit(within: 3)
    }

    /// HQ quits at once with an answered form open and another prompt waiting, handed to the next HQ.
    static func answerQuit(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55", plans = "83b6ab7a-8155-40ac-b149-16e2b8313b81"
        let question: [String: Any] = ["questions": [["question": "Which budget?", "header": "Budget", "multiSelect": false,
                                                       "options": [["label": "Per upload", "description": ""], ["label": "Per part", "description": ""]]]]]
        let asking = SelfTest.Waiter(request(asks, "AskUserQuestion", question))
        await check("HQ holds the question", model.prompt(of: asks) != nil, within: 3)
        model.open(.session(asks))
        await ui.click(await ui.steadyAnchor("answer-option-1"), inSheet: true)
        await ui.click(await ui.steadyAnchor("answer-send"), inSheet: true)
        let answered = await asking.exit(within: 3)
        await check("the question is answered, its window open on Sent", answered.exited && ui.anchor("answer-note-line") != nil)
        quitWaiter = SelfTest.Waiter(request(plans, "ExitPlanMode", ["plan": "# Plan"]))
        await check("another prompt waits as the run quits", model.prompt(of: plans) != nil, within: 3)
        // AppKit drops terminate: while a sheet that prevents it is up, before HQ's delegate is asked (T-981).
        await check("the open window never holds Quit back", ui.window.attachedSheet.map { !$0.preventsApplicationTerminationWhenModal } ?? false)
    }

    /// The hook still waiting when the UI run quits.
    nonisolated(unsafe) static var quitWaiter: SelfTest.Waiter?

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
