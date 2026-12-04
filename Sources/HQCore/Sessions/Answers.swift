import AppKit
import HQKit

/// The connections `hq hook --answer` holds open, one per prompt, each waiting on its own socket thread for the user's
/// answer (PLAN.md §6, Answers). The main actor only puts an answer or a cancel in; it never waits.
nonisolated final class PromptWaits: @unchecked Sendable {
    static let shared = PromptWaits()

    /// One prompt's wait: its connection holds it from the reply on, so an answer that comes first still reaches it.
    final class Wait: @unchecked Sendable {
        let id: UUID
        let done = DispatchSemaphore(value: 0)
        /// Its connection wrote what it had to say, or found its hook gone.
        let written = DispatchSemaphore(value: 0)
        var answer: Data?

        init(_ id: UUID) { self.id = id }
    }

    private let lock = NSLock()
    private var boxes: [UUID: Wait] = [:]
    /// HQ quits: a prompt asked now is handed over at once.
    private var quitting = false

    func open(_ id: UUID) {
        lock.withLock {
            let box = Wait(id)
            if quitting {
                box.answer = Self.handOverLine
                box.done.signal()
            }
            boxes[id] = box
        }
    }

    /// What a waiting hook reads as "HQ quits, ask the next one": an empty line.
    static let handOverLine = Data()

    /// HQ quits: every waiting hook gets the hand-over line, and one asked from now on too. Returns once each was
    /// written, at most `within` seconds.
    func handOver(within seconds: TimeInterval) {
        let all = lock.withLock {
            quitting = true
            defer { boxes.removeAll() }
            return Array(boxes.values)
        }
        for box in all {
            box.answer = Self.handOverLine
            box.done.signal()
        }
        let deadline = DispatchTime.now() + seconds
        for box in all { _ = box.written.wait(timeout: deadline) }
    }

    /// A test run goes on after its quit: prompts are held again.
    func resume() {
        lock.withLock { quitting = false }
    }

    /// The wait a connection holds, taken where the prompt opens: on the main thread, before any answer.
    func claim(_ id: UUID) -> Wait? {
        lock.withLock { boxes[id] }
    }

    /// Hands `answer` (nil: nothing to say) to the waiting hook. False when its connection is gone.
    @discardableResult
    func finish(_ id: UUID, with answer: Data?) -> Bool {
        guard let box = lock.withLock({ boxes.removeValue(forKey: id) }) else { return false }
        box.answer = answer
        box.done.signal()
        return true
    }

    var count: Int { lock.withLock { boxes.count } }

    /// The prompt a reply to `hq hook --answer` makes the connection wait for.
    static func waitID(in reply: Data) -> UUID? {
        guard reply.count < 4_096, reply.range(of: Data(#""wait""#.utf8)) != nil, let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
              let id = (object["result"] as? [String: Any])?["wait"] as? String else { return nil }
        return UUID(uuidString: id)
    }

    /// On the request's own thread: until the answer or a cancel comes, or the hook hangs up (Claude Code killed it:
    /// Esc, No, /exit, its timeout). Returns what to write, nil for nothing.
    func wait(_ box: Wait, client: Int32, hungUp: @escaping @Sendable () -> Void) -> Data? {
        while true {
            if box.done.wait(timeout: .now() + 0.5) == .success { return box.answer }
            var byte: UInt8 = 0
            let peeked = recv(client, &byte, 1, MSG_PEEK | MSG_DONTWAIT)
            if peeked == 0 || (peeked < 0 && errno != EAGAIN && errno != EWOULDBLOCK) {
                guard lock.withLock({ boxes.removeValue(forKey: box.id) }) != nil else {
                    box.done.wait()
                    return box.answer
                }
                hungUp()
                return nil
            }
        }
    }
}

/// The keys of the answer form on screen: 1–9, ↑ ↓, Space and Tab, as the terminal's dialog takes them.
struct AnswerKeys {
    let prompt: UUID
    let session: String
    /// True for a key it took, no field having the keyboard; Escape it doesn't take closes the modal.
    var take: (NSEvent) -> Bool = { _ in false }
}

extension AnswerKeys {
    /// Only in the session's own window while it is the modal on top, no alert over it: a field's Escape leaves the field,
    /// the keys going back to the form; else the form's keys. Anywhere else (the page, Quick Open, a popover, a menu,
    /// another sheet) the key goes on untouched.
    func takes(_ event: NSEvent, modal: ModalRoute?) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags.subtracting(.shift).isEmpty, modal == .session(session), let window = event.window,
              let sheet = window.attachedSheet ?? (window.sheetParent != nil ? window : nil), sheet.attachedSheet == nil else { return false }
        guard sheet.firstResponder is NSText else { return take(event) }
        guard event.keyCode == 53, flags.isEmpty else { return false }
        sheet.makeFirstResponder(nil)
        return true
    }
}

/// Why HQ doesn't hold the prompt a session waits on: its window says so, and the terminal answers it.
enum UnheldWhy: Equatable {
    /// Its hook is from before HQ answered prompts: a session started before the install.
    case oldHook
    /// Asked while HQ wasn't running: the event came back from the spool.
    case wasOff
    /// A prompt HQ doesn't answer, or one it couldn't read.
    case cantAnswer

    var line: String {
        switch self {
        case .oldHook: "Started before HQ could answer it: answer in its terminal."
        case .wasOff: "Asked while HQ wasn't running: answer in its terminal."
        case .cantAnswer: "HQ can't answer this one: answer in its terminal."
        }
    }
}

/// The line a session's window shows after the user answered from HQ.
enum AnswerNote: Equatable {
    case sent(String)
    /// The terminal answered first: nothing was sent.
    case late
}

extension PendingPrompt {
    /// The needs-you box's title over its form: what it asks, never the text the form shows below it.
    var title: String {
        switch kind {
        case .question: Self.asks(questions.count)
        case .plan: "Plan ready for review"
        case .permission: "Wants to run \(toolName)"
        }
    }

    nonisolated static func asks(_ count: Int) -> String { count > 1 ? "Asks \(count) questions" : "Asks" }
}

extension PromptAnswer {
    /// Which answer it was, for the log: never what the user typed.
    var kindLine: String {
        switch self {
        case .answers(let answers): answers.count == 1 ? "1 answer" : "\(answers.count) answers"
        case .decline: "decline"
        case .approve(.auto): "approve auto"
        case .approve(.default): "approve default"
        case .feedback: "feedback"
        case .allow: "allow"
        case .allowAuto: "allow, auto mode"
        case .alwaysAllow: "always allow"
        case .deny(let reason): reason == nil ? "deny" : "deny with a reason"
        }
    }

    /// "Per upload · S, L", "Approved", "Denied: keep out/".
    var line: String {
        switch self {
        case .answers(let answers): answers.values.map(\.text).filter { !$0.isEmpty }.sorted().joined(separator: " · ")
        case .decline: "Declined"
        case .approve(.auto): "Approved, auto mode"
        case .approve(.default): "Approved, asking before edits"
        case .feedback(let text): "Sent back: \(text)"
        case .allow: "Allowed"
        case .allowAuto: "Allowed, auto mode"
        case .alwaysAllow: "Always allowed"
        case .deny(let reason): reason.map { "Denied: \($0)" } ?? "Denied"
        }
    }
}

extension AppModel {
    /// What HQ answers today; the others stay the terminal's.
    static let answerable: Set<PendingPrompt.Kind> = [.question, .plan, .permission]

    /// A PermissionRequest from `hq hook --answer`: HQ holds it when it can answer it. Its id, nil to let the terminal answer.
    /// `again`: the HQ that held it quit, and its hook asks this one.
    func openPrompt(_ json: Data, for event: HookEvent, again: Bool = false) -> UUID? {
        guard let item = session(event.sessionID), item.isRunning, case .waiting = item.status.state,
              let prompt = PendingPrompt(event: json, kinds: Self.answerable) else {
            if again { AppLog.write("answers: a prompt held before a restart came back, its session no longer waits", to: "sessions.log") }
            return nil
        }
        // A new request from the same thread: the one before it was answered or dropped.
        for old in prompts where old.sessionID == prompt.sessionID && old.agentID == prompt.agentID { dropPrompt(old.id, why: "a new one replaces it") }
        PromptWaits.shared.open(prompt.id)
        prompts.append(prompt)
        // Its form replaces the line of the one answered before, whatever events came between.
        if answerNotes.removeValue(forKey: prompt.sessionID) != nil {
            AppLog.write("answers: \(item.name) still showed Sent as \(prompt.id.uuidString.prefix(8)) came", to: "sessions.log")
        }
        let held = again ? "held again after a restart:" : "waits on"
        AppLog.write("answers: \(item.name) \(held) \(prompt.kind.rawValue) \(prompt.id.uuidString.prefix(8)) (\(prompt.toolName)\(prompt.kind == .permission ? Self.suggests(prompt) : ""))", to: "sessions.log")
        return prompt.id
    }

    /// "; mode default, suggests addDirectories, addRules": what Always Allow and the auto mode switch were built from.
    private static func suggests(_ prompt: PendingPrompt) -> String {
        "; mode \(prompt.mode ?? "unknown"), suggests \(prompt.suggested.isEmpty ? "nothing" : prompt.suggested.joined(separator: ", "))"
    }

    /// The oldest prompt HQ holds for a session.
    func prompt(of session: String) -> PendingPrompt? {
        prompts.first { $0.sessionID == session }
    }

    /// Sends the user's answer to the prompt it was drawn for, only while that one still waits.
    @discardableResult
    func answer(_ id: UUID, with answer: PromptAnswer) -> Bool {
        guard let prompt = prompts.first(where: { $0.id == id }), let output = prompt.output(answer) else { return false }
        prompts.removeAll { $0.id == id }
        let sent = PromptWaits.shared.finish(id, with: output)
        answerNotes[prompt.sessionID] = sent ? .sent(answer.line) : .late
        AppLog.write("answers: \(sent ? "sent" : "too late for") \(prompt.kind.rawValue) \(id.uuidString.prefix(8)): \(answer.kindLine)", to: "sessions.log")
        return sent
    }

    /// A banner clicked: the session's window on its answer form, HQ in front. False when HQ holds no prompt for it, and
    /// the click goes to its terminal.
    func openAnswer(_ id: SessionItem.ID) -> Bool {
        guard prompt(of: id) != nil else { return false }
        if !Store.background { NSApp.activate() }
        open(.session(id))
        return true
    }

    /// A session's state capsule clicked: its window, on the answer form when HQ holds its prompt.
    func openState(_ id: SessionItem.ID) {
        if !openAnswer(id) { open(.session(id)) }
    }

    /// Ends a wait without an answer: its hook exits with nothing and the terminal's dialog stays the way.
    func dropPrompt(_ id: UUID, why: String = "dropped") {
        guard let prompt = prompts.first(where: { $0.id == id }) else {
            PromptWaits.shared.finish(id, with: nil)
            return
        }
        prompts.removeAll { $0.id == id }
        AppLog.write("answers: \(why), \(prompt.kind.rawValue) \(id.uuidString.prefix(8)) let go", to: "sessions.log")
        PromptWaits.shared.finish(id, with: nil)
    }

    /// The answer's line goes once its turn ends or it waits again.
    func clearAnswerNote(after event: HookEvent) {
        guard answerNotes[event.sessionID] != nil, ([.stop, .stopFailure, .userPromptSubmit, .sessionEnd, .permissionRequest] as [HookEvent.Name]).contains(event.name)
                || (event.name == .preToolUse && ["AskUserQuestion", "ExitPlanMode"].contains(event.toolName ?? "")) else { return }
        answerNotes[event.sessionID] = nil
    }

    /// The session's own events say its wait ended: no longer waiting, or the tool ran (answered in the terminal).
    func endPrompts(after event: HookEvent?, of item: SessionItem) {
        guard prompts.contains(where: { $0.sessionID == item.id }) else { return }
        let waiting = if case .waiting = item.status.state { true } else { false }
        for prompt in prompts where prompt.sessionID == item.id {
            let ran = event.map { [.postToolUse, .postToolUseFailure].contains($0.name) } ?? false
                && event?.toolName == prompt.toolName && event?.agentID == prompt.agentID
            if !waiting || ran { dropPrompt(prompt.id, why: ran ? "it ran, answered in the terminal" : "its session no longer waits") }
        }
    }
}
