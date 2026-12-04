import Foundation

/// What a waiting session needs from the user.
public enum WaitReason: String, Sendable, Hashable, CaseIterable {
    case permission, question, plan
}

/// A session's live state, as the hook events set it (PLAN.md §6).
public enum SessionState: Sendable, Hashable {
    case waiting(WaitReason)
    case failed
    case done
    case working
    case compacting
    case idle
    case ended
}

/// A session's state with when it began.
public struct SessionStatus: Sendable, Hashable {
    public var state: SessionState
    /// Done and not yet opened from HQ.
    public var unread: Bool
    /// When the current state began.
    public var since: Date
    public var lastActivity: Date

    public init(state: SessionState, unread: Bool = false, since: Date, lastActivity: Date? = nil) {
        self.state = state
        self.unread = unread
        self.since = since
        self.lastActivity = lastActivity ?? since
    }

    /// Orange (red when failed): the session waits on the user.
    public var needsYou: Bool {
        switch state {
        case .waiting, .failed: true
        default: false
        }
    }

    /// Blue: done since the user last looked.
    public var isNew: Bool { state == .done && unread }

    /// "Working", "Asks", "Plan ready", … for state lines.
    public var title: String {
        switch state {
        case .waiting(.permission): "Wants permission"
        case .waiting(.question): "Asks"
        case .waiting(.plan): "Plan ready"
        case .failed: "Failed"
        case .done: "Done"
        case .working: "Working"
        case .compacting: "Compacting"
        case .idle: "Idle"
        case .ended: "Ended"
        }
    }
}

extension SessionState {
    /// How the state is stored: "waiting:permission", "done", …
    public var key: String {
        switch self {
        case .waiting(let reason): "waiting:\(reason.rawValue)"
        case .failed: "failed"
        case .done: "done"
        case .working: "working"
        case .compacting: "compacting"
        case .idle: "idle"
        case .ended: "ended"
        }
    }

    public init?(key: String) {
        switch key {
        case "failed": self = .failed
        case "done": self = .done
        case "working": self = .working
        case "compacting": self = .compacting
        case "idle": self = .idle
        case "ended": self = .ended
        default:
            guard key.hasPrefix("waiting:"), let reason = WaitReason(rawValue: String(key.dropFirst(8))) else { return nil }
            self = .waiting(reason)
        }
    }

    var waitsOnQuestionOrPlan: Bool { self == .waiting(.question) || self == .waiting(.plan) }
}

/// A session's live state and what it waits on, moved by hook events (PLAN.md §6).
public struct SessionLive: Sendable, Hashable {
    public var status: SessionStatus
    /// The state before a compaction, to go back to after it.
    public var beforeCompact: SessionState?
    public var tool: String?
    public var toolInput: String?
    public var toolDetail: String?
    public var question: String?
    public var options: [String]
    public var questionCount: Int
    public var planPath: String?
    public var error: String?
    public var lastMessage: String?
    /// The subagent whose question, plan or permission the session waits on; nil: the main thread's.
    public var waiter: String?

    public init(status: SessionStatus, beforeCompact: SessionState? = nil, tool: String? = nil, toolInput: String? = nil,
                toolDetail: String? = nil, question: String? = nil, options: [String] = [], questionCount: Int = 0,
                planPath: String? = nil, error: String? = nil, lastMessage: String? = nil, waiter: String? = nil) {
        self.status = status
        self.beforeCompact = beforeCompact
        self.tool = tool
        self.toolInput = toolInput
        self.toolDetail = toolDetail
        self.question = question
        self.options = options
        self.questionCount = questionCount
        self.planPath = planPath
        self.error = error
        self.lastMessage = lastMessage
        self.waiter = waiter
    }

    public mutating func apply(_ event: HookEvent, now: Date) {
        guard !event.isStale(for: status) else { return }
        status.lastActivity = max(status.lastActivity, now)
        let state = status.state
        switch event.name {
        case .sessionStart:
            // An automatic compaction mid-turn ends with SessionStart(compact): the turn goes on.
            if event.source != "compact" { set(.idle, now) }
        case .userPromptSubmit:
            status.unread = false
            set(.working, now)
        case .preToolUse:
            guard !asks(event, now) else { break }
            guard !elsewhere(event) else { break }
            // A permission prompt that comes only as a Notification is for this tool.
            take(event)
            set(.working, now)
        case .postToolUse, .postToolUseFailure:
            if !elsewhere(event) { set(.working, now) }
        case .permissionRequest, .elicitation:
            // AskUserQuestion and ExitPlanMode raise one too: they stay a question or a plan, even with no PreToolUse
            // before (lost while HQ restarted, T-997).
            guard !state.waitsOnQuestionOrPlan, !(event.name == .permissionRequest && asks(event, now)) else { break }
            take(event)
            if event.name == .elicitation { tool = event.toolName ?? "an MCP tool" }
            wait(.permission, for: event, now)
        case .notification:
            guard event.notificationType == "permission_prompt", !state.waitsOnQuestionOrPlan,
                  state != .waiting(.permission) else { break }
            wait(.permission, for: event, now)
        case .stop:
            lastMessage = event.lastMessage ?? lastMessage
            status.unread = true
            set(.done, now)
        case .stopFailure:
            error = event.error
            lastMessage = event.lastMessage ?? lastMessage
            set(.failed, now)
        case .preCompact:
            if state != .compacting { beforeCompact = state }
            set(.compacting, now)
        case .postCompact:
            set(beforeCompact ?? .idle, now)
            beforeCompact = nil
        case .sessionEnd:
            // /clear too: the new id takes over the card (PLAN.md §6), this one can be resumed.
            set(.ended, now)
        default:
            break
        }
    }

    /// A tool event from another thread than the wait's, or a subagent's during a compaction: it answers nothing.
    private func elsewhere(_ event: HookEvent) -> Bool {
        status.needsYou ? event.agentID != waiter : status.state == .compacting && event.agentID != nil
    }

    /// AskUserQuestion waits on a question, ExitPlanMode on a plan; false for any other tool.
    private mutating func asks(_ event: HookEvent, _ now: Date) -> Bool {
        switch event.toolName {
        case "AskUserQuestion":
            question = event.question
            options = event.options
            questionCount = event.questionCount
            wait(.question, for: event, now)
        case "ExitPlanMode":
            planPath = event.planPath
            wait(.plan, for: event, now)
        default:
            return false
        }
        return true
    }

    /// The tool an event runs, as a permission names it.
    private mutating func take(_ event: HookEvent) {
        tool = event.toolName
        toolInput = event.toolSummary
        toolDetail = event.toolDetail
    }

    private mutating func wait(_ reason: WaitReason, for event: HookEvent, _ now: Date) {
        set(.waiting(reason), now)
        waiter = event.agentID
    }

    /// The process exited without a SessionEnd.
    public mutating func end(_ now: Date) {
        set(.ended, now)
    }

    /// Esc or Ctrl+C stopped the turn at `time`: Claude Code sends no Stop then. A working or waiting session goes idle.
    @discardableResult
    public mutating func interrupt(at time: Date, now: Date) -> Bool {
        guard time >= status.since.addingTimeInterval(-1) else { return false }
        switch status.state {
        case .working, .waiting:
            tool = nil
            toolInput = nil
            toolDetail = nil
            question = nil
            options = []
            questionCount = 0
            set(.idle, now)
            return true
        default:
            return false
        }
    }

    /// Claude Code says it has been idle since `idle` while the session works: the turn ended without a Stop (a prompt
    /// cancelled before any answer, Esc while Claude thinks, a prompt a hook blocked). Both for `grace`, so a Stop just behind wins.
    @discardableResult
    public mutating func claudeIdle(since idle: Date, now: Date, grace: TimeInterval = 3) -> Bool {
        guard status.state == .working, now.timeIntervalSince(status.since) >= grace, now.timeIntervalSince(idle) >= grace else { return false }
        tool = nil
        toolInput = nil
        toolDetail = nil
        set(.idle, now)
        return true
    }

    /// What a status in Claude Code's record means for a wait: "waiting" a dialog waits on the user, "busy" a turn runs,
    /// "shell" a command runs (an approved long Bash), "idle" at its prompt. An unknown one says nothing.
    public static func afterWait(_ claude: String) -> SessionState? {
        switch claude {
        case "busy", "shell": .working
        case "idle": .idle
        default: nil
        }
    }

    /// Claude Code says it no longer waits (written at `since`, after the wait began): the user answered in the terminal,
    /// where no hook reports it. Busy or shell: an approved command or an answer runs, Working; idle: the turn ended
    /// (a refusal).
    @discardableResult
    public mutating func claudeAnswered(_ claude: String, since: Date) -> Bool {
        guard case .waiting = status.state, let next = Self.afterWait(claude), since > status.since else { return false }
        question = nil
        options = []
        questionCount = 0
        set(next, since)
        return true
    }

    private mutating func set(_ state: SessionState, _ now: Date) {
        guard status.state != state else { return }
        status.state = state
        status.since = now
        waiter = nil
    }
}

// Stored in sessions.json: a state as its key.
extension SessionState: Codable {
    public init(from decoder: Decoder) throws {
        let key = try decoder.singleValueContainer().decode(String.self)
        guard let state = SessionState(key: key) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no state \(key)"))
        }
        self = state
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }
}

extension SessionStatus: Codable {}
extension SessionLive: Codable {}
