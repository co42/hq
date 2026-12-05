import Foundation
@testable import HQCore
import HQKit

extension SelfTest {
    /// A busy session's tool calls stay quick on a store of a few hundred ended sessions, as the user's: an event reads the
    /// sessions it needs, never a copy of each one (T-1057).
    static func hookCostChecks(_ model: AppModel) {
        let sessions = model.sessions, notices = model.notices
        defer {
            model.sessions = sessions
            model.notices = notices
        }
        var many = sessions
        for index in 0..<400 {
            var item = SessionItem(id: Self.endedID(index), customName: "Ended \(index)",
                                   live: SessionLive(status: SessionStatus(state: .ended, since: .now)), cwd: "/tmp/ended-\(index % 9)",
                                   repo: "ended", branch: "main", started: .now.addingTimeInterval(-Double(index) * 600), order: Double(index))
            item.closedAt = .now.addingTimeInterval(-Double(index) * 60)
            item.links = ["https://github.com/acme/ended/pull/\(index)"]
            many.append(item)
        }
        model.sessions = many
        model.notices = notices + (0..<50).map { index in
            Notice(kind: .session, source: Self.endedID(index * 8), text: "Ping \(index)", at: .now)
        }
        let busy = "1057b000-0000-4000-8000-000000000001"
        // A pid that runs, watched as a Claude's is since its first event: the test copy's own.
        let pid = ProcessInfo.processInfo.processIdentifier
        let watcher = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        watcher.resume()
        model.runtime.exitWatchers[pid] = watcher
        defer { model.runtime.exitWatchers.removeValue(forKey: pid)?.cancel() }
        hook("SessionStart", busy, ",\"source\":\"startup\"", pid: pid)
        hook("UserPromptSubmit", busy, ",\"prompt\":\"Busy\"", pid: pid)
        let work = ThreadWork.millions {
            for round in 0..<50 {
                hook("PreToolUse", busy, ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"echo \(round)\"}", pid: pid)
                hook("PostToolUse", busy, ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"echo \(round)\"}", pid: pid)
            }
        }
        check("100 tool calls of a busy session beside 400 ended ones run under 110 million instructions",
              model.session(busy)?.isWorking == true && ThreadWork.counted && Double(work) < Stall.work(110),
              "\(work)M instructions, working \(model.session(busy)?.isWorking == true)")
        // Questions and answers: each event changes the session, which is stored and its pings applied again.
        let asked = ThreadWork.millions {
            for round in 0..<50 {
                hook("PreToolUse", busy, ",\"tool_name\":\"AskUserQuestion\",\"tool_input\":{\"question\":\"\(round)?\"}", pid: pid)
                hook("PostToolUse", busy, ",\"tool_name\":\"AskUserQuestion\",\"tool_input\":{\"question\":\"\(round)?\"}", pid: pid)
            }
        }
        check("50 questions and answers of a session beside 400 ended ones with unread pings run under 500 million instructions",
              model.session(busy)?.isWorking == true && ThreadWork.counted && Double(asked) < Stall.work(500),
              "\(asked)M instructions, working \(model.session(busy)?.isWorking == true)")
        hook("SessionEnd", busy, pid: pid)
        model.forget(busy)
    }

    /// An ended session's id, a native string as one decoded from the store.
    private static func endedID(_ index: Int) -> String {
        let number = "\(index)"
        return "1057e000-0000-4000-8000-" + String(repeating: "0", count: 12 - number.count) + number
    }
}
