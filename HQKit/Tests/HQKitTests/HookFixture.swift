import Foundation
import Testing
@testable import HQKit

/// Hook events as Claude Code sends them (code.claude.com/docs/en/hooks): its common fields, and `agent_id` and
/// `agent_type` on events that fire inside a subagent.
enum HookFixture {
    static let session = "8c1e4f2a-5b7d-4e19-9a3c-2f6b8d0e1a47"
    static let transcript = "/Users/me/.claude/projects/-Users-me-code-registry/8c1e4f2a-5b7d-4e19-9a3c-2f6b8d0e1a47.jsonl"
    /// A subagent's id, as Claude Code names its transcript (`subagents/agent-<id>.jsonl`).
    static let agent = "a30b76807c386c37b"
    static let otherAgent = "ad533424ac1f40667"

    static func common(_ name: String, agent: String? = nil) -> String {
        var fields = #""session_id":"\#(session)","transcript_path":"\#(transcript)","cwd":"/Users/me/code/registry","#
            + #""permission_mode":"default","hook_event_name":"\#(name)","prompt_id":"550e8400-e29b-41d4-a716-446655440000""#
        if let agent { fields += #","agent_id":"\#(agent)","agent_type":"general-purpose""# }
        return fields
    }

    static func event(_ json: String, at: Date? = nil) throws -> HookEvent {
        var event = try #require(HookEvent(json: Data(json.utf8), pid: 4242, tty: "/dev/ttys012", inGhostty: true), "\(json.prefix(80))")
        event.at = at
        return event
    }

    /// A hook event's JSON from its fields: `extra` over its name, its session and its tool's name, input and response.
    static func json(_ name: String, session: String = "s1", tool: String? = nil, input: [String: Any]? = nil, response: Any? = nil,
                     extra: [String: Any] = [:]) throws -> Data {
        var object: [String: Any] = ["hook_event_name": name, "session_id": session]
        if let tool { object["tool_name"] = tool }
        if let input { object["tool_input"] = input }
        if let response { object["tool_response"] = response }
        return try JSONSerialization.data(withJSONObject: object.merging(extra) { _, new in new })
    }

    /// The event `json` makes, as HQ reads it.
    static func event(named name: String, session: String = "s1", tool: String? = nil, input: [String: Any]? = nil, response: Any? = nil,
                      extra: [String: Any] = [:]) throws -> HookEvent {
        try #require(HookEvent(json: json(name, session: session, tool: tool, input: input, response: response, extra: extra)))
    }

    static func sessionStart(source: String) -> String {
        #"{\#(common("SessionStart")),"source":"\#(source)","model":"claude-opus-5-5"}"#
    }
    static let prompt = #"{\#(common("UserPromptSubmit")),"prompt":"Add retries to the push path"}"#
    static let question = #"{\#(common("PreToolUse")),"tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Redis or Postgres?","header":"Store","multiSelect":false,"options":[{"label":"Redis","description":"Fast"},{"label":"Postgres","description":"Durable"}]}]},"tool_use_id":"toolu_01Q","effort":{"level":"high"}}"#
    static let questionAnswered = #"{\#(common("PostToolUse")),"tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Redis or Postgres?"}]},"tool_response":{"answers":{"Redis or Postgres?":"Redis"}},"tool_use_id":"toolu_01Q","duration_ms":41250}"#
    static let plan = #"{\#(common("PreToolUse")),"tool_name":"ExitPlanMode","tool_input":{"plan":"1. Retry budget","planFilePath":"/Users/me/.claude/plans/retry.md"},"tool_use_id":"toolu_01P"}"#
    static func permission(agent: String? = nil) -> String {
        #"{\#(common("PermissionRequest", agent: agent)),"tool_name":"Bash","tool_input":{"command":"kubectl rollout restart deploy/api","description":"Restart the API"},"permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"kubectl rollout restart:*"}],"behavior":"allow","destination":"localSettings"}]}"#
    }
    static let permissionPrompt = #"{\#(common("Notification")),"message":"Claude needs your permission to use Bash","notification_type":"permission_prompt"}"#
    static let elicitation = #"{\#(common("Elicitation")),"mcp_server_name":"linear","message":"Pick a team","mode":"form"}"#
    static func toolDone(_ tool: String = "Read", agent: String? = nil) -> String {
        #"{\#(common("PostToolUse", agent: agent)),"tool_name":"\#(tool)","tool_input":{"file_path":"/Users/me/code/registry/push.go"},"tool_response":{"type":"text","file":{"filePath":"/Users/me/code/registry/push.go","numLines":120}},"tool_use_id":"toolu_01R","duration_ms":12,"effort":{"level":"high"}}"#
    }
    static func toolFailed(agent: String? = nil) -> String {
        #"{\#(common("PostToolUseFailure", agent: agent)),"tool_name":"Bash","tool_input":{"command":"go test ./...","description":"Run tests"},"tool_use_id":"toolu_01F","error":"Exit code 1","is_interrupt":false,"duration_ms":4187}"#
    }
    static let stop = #"{\#(common("Stop")),"stop_hook_active":false,"last_assistant_message":"Retries are in. Tests pass."}"#
    static let stopFailure = #"{\#(common("StopFailure")),"error":"rate_limit","last_assistant_message":"API Error: 429"}"#
    static let preCompact = #"{\#(common("PreCompact")),"trigger":"auto","custom_instructions":""}"#
    static let postCompact = #"{\#(common("PostCompact")),"trigger":"auto"}"#
    static func sessionEnd(reason: String) -> String { #"{\#(common("SessionEnd")),"reason":"\#(reason)"}"# }
}
