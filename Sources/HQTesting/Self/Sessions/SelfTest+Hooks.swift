import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    static func sessionChecks(_ model: AppModel) async {
        // Empty sessions (T-354): a spare the claude daemon starts outside Ghostty stays off the grid, and one that ends with
        // nothing in it leaves no record; one with a prompt stays in Closed Sessions.
        let spare = "5e550000-0000-4000-8000-0000000000a1"
        hook("SessionStart", spare, #","source":"startup""#, ghostty: false)
        check("a Claude outside Ghostty with no prompt yet stays off the grid", model.session(spare) != nil && !model.gridSessions.contains { $0.id == spare })
        hook("SessionEnd", spare, #","reason":"other""#)
        check("an empty session that ends leaves no record", model.session(spare) == nil && !model.closedSessions.contains { $0.id == spare })
        let quick = "5e550000-0000-4000-8000-0000000000a2"
        hook("SessionStart", quick, #","source":"startup""#, ghostty: true)
        check("a Claude in Ghostty shows on the grid before its first prompt", model.gridSessions.contains { $0.id == quick })
        hook("UserPromptSubmit", quick, #","prompt":"Look at the logs""#)
        hook("SessionEnd", quick, #","reason":"prompt_input_exit""#)
        check("a session with a prompt stays in Closed Sessions", model.closedSessions.first?.id == quick)
        var stale = SessionItem(id: "5e550000-0000-4000-8000-0000000000a3", status: SessionStatus(state: .ended, since: .now), cwd: "/tmp",
                                repo: "", branch: "", origin: nil, started: .now, order: 1)
        stale.closedAt = .now
        model.put(stale)
        model.forgetEmptySessions()
        check("an empty session already closed goes at the next sweep", model.session(stale.id) == nil && model.session(quick) != nil)
        model.sessions.removeAll { $0.id == quick }
        let id = "5e550000-0000-4000-8000-000000000001"
        let end = model.gridSessions.count
        hook("SessionStart", id, #","source":"startup""#)
        check("a new session joins the end of the grid", model.gridSessions.last?.id == id && model.gridSessions.count == end + 1)
        hook("UserPromptSubmit", id, #","prompt":"Harden the registry push path\nwith retries""#)
        check("the first prompt names the session", model.session(id)?.name == "Harden the registry push path")
        hook("PermissionRequest", id, #","tool_name":"Bash","tool_input":{"command":"kubectl rollout restart deploy/api"}"#)
        check("a permission request needs the user, with the command", model.session(id)?.reason == "Wants to run Bash · kubectl rollout restart deploy/api")
        hook("PostToolUse", id, #","tool_name":"Bash","tool_input":{"command":"gh pr create --fill"},"tool_response":{"stdout":"https://github.com/acme/registry/pull/999\n"}"#)
        check("a PR the session opens links to it", model.session(id)?.links == ["https://github.com/acme/registry/pull/999"])
        // The artifacts connector's publishes land as the Artifact tool's did; a republish dates and renames it; a read adds nothing (T-1029).
        func connector(_ tool: String, _ url: String, _ title: String) {
            let answer = #"[{"type":"text","text":"{\"slug\":\"0000\",\"title\":\"\#(title)\",\"url\":\"\#(url)\"}"},{"type":"text","text":"Watching."}]"#
            hook("PostToolUse", id, #","tool_name":"mcp__claude-artifacts__\#(tool)","tool_input":{},"tool_response":\#(answer)"#)
        }
        let made = URL(string: "https://claude.ai/artifact/selftest-connector")!
        connector("publish_files", made.absoluteString, "Push retries")
        let captured = model.artifacts.first { $0.id == made }
        check("a publish through the artifacts connector lands with its title and session",
              captured?.title == "Push retries" && captured?.session == id, "\(String(describing: captured))")
        if let index = model.artifacts.firstIndex(where: { $0.id == made }) { model.artifacts[index].published = .distantPast }
        connector("edit_version", made.absoluteString, "Push retries v2")
        let republished = model.artifacts.first { $0.id == made }
        check("a republish through the connector dates and renames it", republished?.title == "Push retries v2"
              && (republished?.published ?? .distantPast) > .now.addingTimeInterval(-60), "\(String(describing: republished))")
        connector("get_artifact", "https://claude.ai/artifact/selftest-read", "Read only")
        check("reading an artifact through the connector adds nothing", !model.artifacts.contains { $0.id.lastPathComponent == "selftest-read" })
        model.artifacts.removeAll { $0.id == made }
        hook("Stop", id, #","last_assistant_message":"Done.""#)
        check("Stop leaves the session done and unread, not orange", model.session(id)?.status.isNew == true && model.session(id)?.status.needsYou == false)
        // A /rename writes the transcript only: HQ sees it without waiting for the next prompt.
        let transcript = Store.url.path + "-transcript.jsonl"
        try? "{\"type\":\"ai-title\",\"aiTitle\":\"Registry push path\"}\n".write(toFile: transcript, atomically: false, encoding: .utf8)
        hook("Stop", id, ",\"transcript_path\":\"\(transcript)\"")
        await settleReads(model)
        check("Stop reads the transcript's title", model.session(id)?.name == "Registry push path", model.session(id)?.name ?? "-")
        func append(_ text: String) {
            guard let handle = FileHandle(forWritingAtPath: transcript) else { return }
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        }
        // A name HQ gave the session gives way to a /rename.
        model.renameSession(id, to: "Named by HQ")
        append("{\"type\":\"custom-title\",\"customTitle\":\"Registry retries\"}\n")
        await expect("a /rename shows within a second or two, over a name HQ gave", model.session(id)?.name == "Registry retries", model.session(id)?.name ?? "-")
        // Far past the end HQ reads, Claude's next title doesn't undo the /rename.
        append(String(repeating: "{\"type\":\"progress\"}\n", count: 4_000) + "{\"type\":\"ai-title\",\"aiTitle\":\"Something else\"}\n")
        hook("Stop", id, ",\"transcript_path\":\"\(transcript)\"")
        await settleReads(model)
        check("a /rename stays when Claude retitles later", model.session(id)?.name == "Registry retries", model.session(id)?.name ?? "-")
        check("the last /rename is found however far back", TranscriptTitle.lastRename(transcript) == "Registry retries")
        // The user renames it in HQ after: the old /rename doesn't come back.
        model.renameSession(id, to: "My own name")
        append("{\"type\":\"custom-title\",\"customTitle\":\"Registry retries\"}\n")
        hook("Stop", id, ",\"transcript_path\":\"\(transcript)\"")
        await settleReads(model)
        check("an old /rename doesn't undo the user's rename in HQ", model.session(id)?.name == "My own name", model.session(id)?.name ?? "-")
        // Esc or Ctrl+C in the terminal: no Stop comes; the transcript's interrupt makes the session idle.
        hook("UserPromptSubmit", id, #","prompt":"Go on""#)
        check("a prompt makes it work", model.session(id)?.status.state == .working)
        if let handle = FileHandle(forWritingAtPath: transcript) {
            let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(.now)
            handle.seekToEndOfFile()
            handle.write(Data(#"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]},"timestamp":"\#(stamp)"}"#.utf8))
            handle.write(Data("\n".utf8))
            try? handle.close()
        }
        await expect("Esc in its terminal stops Working within a second or two", model.session(id)?.status.state == .idle,
              String(describing: model.session(id)?.status.state))
        let order = model.gridSessions.map(\.id)
        await undoStep(model)
        _ = model.placeSession(id, at: SessionPlace(parent: nil, before: model.gridRoots.first?.id))
        check("a card moves to where it's dropped", model.gridSessions.first?.id == id)
        model.undoManager?.undo()
        await expect("Undo puts the cards back", model.gridSessions.map(\.id) == order, "\(model.gridSessions.map { $0.id.prefix(4) })")
        hook("SessionEnd", id, #","reason":"prompt_input_exit""#)
        check("an ended session leaves the grid for Closed", !model.gridSessions.contains { $0.id == id } && model.closedSessions.first?.id == id)
        let before = model.ghosttyLog.count
        model.open(id)
        check("Resume opens a Ghostty tab and puts the card at the end", model.ghosttyLog.count == before + 1
              && model.ghosttyLog.last?.contains("claude --resume \(id)") == true && model.gridSessions.last?.id == id)
        check("HQ's own Resume brings Ghostty forward with the new tab (T-488)", model.ghosttyLog.last?.hasSuffix("(behind)") == false, model.ghosttyLog.last ?? "-")
        hook("SessionStart", id, #","source":"resume""#)
        check("a resumed session runs again", model.session(id)?.isRunning == true && model.session(id)?.closedAt == nil)
        // Running in no terminal HQ knows: focusing it opens its modal, which says so, instead of nothing.
        if var lone = model.session(id) {
            let saved = lone
            lone.tty = nil
            model.put(lone)
            model.closeModal()
            let logged = model.ghosttyLog.count
            model.openFace(id)
            check("a running session with no known terminal opens its modal on a face click", model.modal == .session(id)
                  && model.ghosttyLog.count == logged, String(describing: model.modal))
            model.closeModal()
            model.put(saved)
        }
        // The task dropped on a card links to its session.
        model.link(task: 45, session: id)
        check("a task dropped on a card works on its session", model.tasks(of: id).map(\.id) == [45] && model.sessions(on: 45).contains { $0.id == id })
        // Ended, its face stays on the task, dimmed; a double-click on it asks before resuming.
        hook("SessionEnd", id, #","reason":"prompt_input_exit""#)
        check("an ended session's face stays on its task, after the open ones",
              !model.sessions(on: 45).contains { $0.id == id } && model.sessions(on: 45, includeEnded: true).last?.id == id)
        let asks = model.ghosttyLog.count
        model.openFace(id)
        check("a double-click on an ended face asks before resuming", model.ghosttyLog.last == "ask resume \(id)" && model.ghosttyLog.count == asks + 1)
        hook("SessionStart", id, #","source":"resume""#)
        // Close Session: /exit in its terminal, then the terminal closes once Claude has quit.
        if var item = model.session(id) {
            item.pid = 999_999
            item.tty = "/dev/ttys099"
            model.put(item)
            model.closeSession(id)
            model.processExited(999_999)
            check("Close Session types /exit, then closes its terminal once Claude quits",
                  model.ghosttyLog.suffix(2) == ["clear the input, then type /exit in /dev/ttys099", "close /dev/ttys099"], "\(model.ghosttyLog.suffix(2))")
            hook("SessionStart", id, #","source":"resume""#)
        }
        // A background session (claude --bg) has no Ghostty terminal: Focus attaches it in a new tab, Close Session stops it.
        if var item = model.session(id) {
            item.pid = 999_998
            item.tty = "/dev/ttys098"
            model.put(item)
            model.backgroundHandles[id] = "bg123456"
            let logged = model.ghosttyLog.count
            model.open(id)
            check("a background session's face looks for the tab that shows it, and never opens one",
                  model.ghosttyLog.last == "focus the tab titled \(item.name)" && !model.ghosttyLog.dropFirst(logged).contains { $0.hasPrefix("new tab") },
                  model.ghosttyLog.last ?? "-")
            model.closeSession(id)
            check("Close Session stops a background session, with no /exit typed", model.ghosttyLog.last == "claude stop bg123456"
                  && model.closingTerminals[999_998] == nil, model.ghosttyLog.last ?? "-")
            model.processExited(999_998)
            check("an ended background session forgets its handle", model.backgroundHandles[id] == nil)
            hook("SessionStart", id, #","source":"resume""#)
        }
        // Start Session from Its History… (Fork Session went, T-408): the form at its level, named ⑂, its conversation so far.
        if let original = model.session(id) {
            model.beginStart(history: id)
            let draft = model.startDraft
            model.startFromDraft()
            let started = model.sessions.last { $0.name == "\(original.name) ⑂" }
            check("Start Session from Its History… fills the form (that session's history and level, ⑂) and resumes its conversation as a new session HQ knows",
                  draft?.history == id && draft?.parent == original.parent && draft?.folder == original.cwd
                  && started.map { model.ghosttyLog.last?.contains("claude --resume \(id) --fork-session --session-id \($0.id)") == true } == true,
                  "\(String(describing: draft)), \(model.ghosttyLog.last ?? "-")")
            if let started { model.sessions.removeAll { $0.id == started.id } }
            model.closeModal()
        }
        // A review session shows on its PR from the start.
        let review = model.startSession(named: "Review #7", in: NSTemporaryDirectory(), pullRequest: "https://github.com/acme/registry/pull/7")
        check("a review session is linked to its PR", model.session(review)?.links == ["https://github.com/acme/registry/pull/7"])
        model.sessions.removeAll { $0.id == review }
    }
}
