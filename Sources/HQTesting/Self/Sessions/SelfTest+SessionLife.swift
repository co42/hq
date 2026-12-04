import Foundation
import HQKit
@testable import HQCore

extension SelfTest {
    /// A Leader closes and resumes its team through hq (T-450): session close and session resume act on the sessions under
    /// the caller, at any depth, and refuse anything else, naming it; ctx lists every session it started, closed ones too;
    /// ls sessions --tree --all shows closed ones in their teams.
    static func cliSessionLifeChecks(_ model: AppModel) async {
        func failure(_ result: JSONObject) -> (code: String, message: String)? {
            (result["error"] as? JSONObject).map { ($0["code"] as? String ?? "", $0["message"] as? String ?? "") }
        }
        let lead = "c1a00001-0000-4000-8000-000000000001", worker = "c1b00002-0000-4000-8000-000000000002"
        let helper = "c1c00003-0000-4000-8000-000000000003", asking = "c1d00004-0000-4000-8000-000000000004"
        let stranger = "c1e00005-0000-4000-8000-000000000005", ghost = "c1f00006-0000-4000-8000-000000000006"
        let folder = NSTemporaryDirectory()
        let people: [(String, String, String?, SessionState, Int32?, String?)] = [
            (lead, "Life lead", nil, .idle, 999_801, "/dev/ttys081"), (worker, "Life worker", lead, .working, 999_802, "/dev/ttys082"),
            (helper, "Life helper", worker, .idle, 999_803, "/dev/ttys083"), (asking, "Life asking", lead, .waiting(.question), 999_804, "/dev/ttys084"),
            (stranger, "Life stranger", nil, .idle, 999_805, "/dev/ttys085"), (ghost, "Life ghost", lead, .idle, nil, nil),
        ]
        for (id, name, parent, state, pid, tty) in people {
            var item = SessionItem(id: id, customName: name, status: SessionStatus(state: state, since: .now), cwd: folder, repo: "life", branch: "main",
                                   started: .now, pid: pid, tty: tty, order: model.nextGridOrder, parent: parent, role: parent == nil ? "Leader" : "Worker")
            // A session that ran has a conversation to resume; the ghost never reported.
            if pid != nil { item.transcriptPath = "/tmp/HQ-life-\(id).jsonl" }
            model.put(item)
        }
        @discardableResult
        func close(_ id: String, from caller: String? = lead) -> JSONObject {
            agent("session close", ["session": String(id.prefix(8))].merging(caller.map { ["_session": $0] } ?? [:]) { first, _ in first })
        }
        @discardableResult
        func resume(_ id: String, from caller: String? = lead) -> JSONObject {
            agent("session resume", ["session": String(id.prefix(8))].merging(caller.map { ["_session": $0] } ?? [:]) { first, _ in first })
        }

        // session close: as Close Session, Escape while it works, its input emptied, then /exit; nothing opens in front of the user.
        var log = model.ghosttyLog.count
        let closed = close(worker)
        check("session close on a session under the caller types /exit in its terminal, Escape and its input emptied first",
              model.ghosttyLog.count == log + 1 && model.ghosttyLog.last == "escape, then clear the input, then type /exit in /dev/ttys082"
              && (closed["note"] as? String)?.hasPrefix("Closing “Life worker”: Escape to stop its turn, then its input emptied and /exit typed") == true
              && (closed["note"] as? String)?.contains("hq session resume \(worker.prefix(8))") == true && model.modal == nil,
              "\(model.ghosttyLog.suffix(1)) \(closed)")
        model.processExited(999_802)
        check("once its Claude quits, its terminal closes and it's closed, its conversation kept for a resume",
              model.ghosttyLog.last == "close /dev/ttys082" && model.session(worker)?.closedAt != nil, model.ghosttyLog.last ?? "-")
        log = model.ghosttyLog.count
        close(helper)
        model.processExited(999_803)
        check("and at any depth: a session under one the caller started", model.ghosttyLog.count == log + 2
              && model.ghosttyLog[log] == "clear the input, then type /exit in /dev/ttys083" && model.session(helper)?.closedAt != nil, "\(model.ghosttyLog.suffix(2))")
        let gone = close(ghost)
        check("one that never started goes, with nothing to resume", model.session(ghost) == nil
              && (gone["note"] as? String)?.hasPrefix("“Life ghost” never started") == true, "\(gone)")

        // Every refusal, naming the session; nothing typed.
        log = model.ghosttyLog.count
        let waits = failure(close(asking))
        check("a session that waits on the user is refused, with the reason, and gets no keys", waits?.code == "invalid"
              && waits?.message.contains("“Life asking”") == true && waits?.message.contains("waits on the user") == true
              && model.ghosttyLog.count == log && model.session(asking)?.closedAt == nil, waits?.message ?? "-")
        let foreign = failure(close(stranger))
        check("a session not under the caller is refused, naming it and where it is", foreign?.code == "not_mine"
              && foreign?.message.hasPrefix("“Life stranger” (\(stranger.prefix(8))) isn't under this session: it's at the top level") == true, foreign?.message ?? "-")
        let mine = failure(close(lead))
        check("so is the caller itself", mine?.code == "not_mine" && mine?.message.contains("it's this session") == true, mine?.message ?? "-")
        let upward = failure(close(lead, from: helper))
        let sideways = failure(close(asking, from: worker))
        check("and the session above the caller, or beside it", upward?.code == "not_mine" && sideways?.code == "not_mine"
              && sideways?.message.contains("it's under “Life lead”") == true, "\(String(describing: upward)) \(String(describing: sideways))")
        check("without a calling session it's refused: it acts on that session's team", failure(close(asking, from: nil))?.code == "usage")
        let twice = failure(close(worker))
        check("one closed already is refused, saying how to resume it", twice?.code == "invalid"
              && twice?.message.contains("closed already: hq session resume \(worker.prefix(8))") == true, twice?.message ?? "-")
        check("an unknown session is refused, naming the open ones", failure(agent("session close", ["session": "nobody-at-all", "_session": lead]))?.code == "not_found")
        check("and nothing was typed for any of them", model.ghosttyLog.count == log && model.session(stranger)?.closedAt == nil && model.session(lead)?.closedAt == nil)

        // ctx: every session the caller started and theirs, closed ones too, since when.
        let context = agent("ctx", ["_session": lead])
        let text = context["text"] as? String ?? ""
        check("hq ctx lists every session it started, closed ones too, with how long since, role and state",
              text.contains("\n  \(worker.prefix(8)) [closed <1m ago] Life worker · Worker") && text.contains("\n    \(helper.prefix(8)) [closed <1m ago] Life helper · Worker")
              && text.contains("\n  \(asking.prefix(8)) [asks] Life asking · Worker") && text.contains("(1 open, 2 closed: hq session resume brings one back")
              && (context["team"] as? [JSONObject])?.contains { $0["id"] as? String == worker && $0["closed"] as? Bool == true && $0["closedAt"] != nil } == true, text)

        // ls sessions --tree --all: closed ones in their teams; without --all, not there.
        let all = agent("ls", ["kind": "sessions", "tree": "true", "all": "true"])
        let rows = (all["sessions"] as? [JSONObject] ?? []).map { ($0["id"] as? String ?? "", $0["depth"] as? Int ?? -1) }
        let at = rows.firstIndex { $0.0 == lead }
        check("ls sessions --tree --all shows closed ones in their teams, marked closed",
              at.map { rows.indices.contains($0 + 2) && rows[$0 + 1] == (worker, 1) && rows[$0 + 2] == (helper, 2) } == true
              && AgentCLI.human(all).contains("\n  \(worker.prefix(8)) [closed] Life worker · Worker"), "\(rows.filter { $0.0.hasPrefix("c1") })")
        let open = (agent("ls", ["kind": "sessions", "tree": "true"])["sessions"] as? [JSONObject] ?? []).compactMap { $0["id"] as? String }
        check("and without --all, only the open ones", !open.contains(worker) && open.contains(asking))

        // session resume: a new tab in its parent's Ghostty window, its place in the team kept.
        let order = model.session(worker)?.order
        log = model.ghosttyLog.count
        let resumed = resume(worker)
        check("session resume opens claude --resume in a new tab of its parent's Ghostty window, behind (T-488), its place in the team kept",
              model.ghosttyLog.count == log + 1 && model.ghosttyLog.last == "new tab in the window of /dev/ttys081, in \(folder): claude --resume \(worker) (behind)"
              && model.session(worker)?.closedAt == nil && model.session(worker)?.order == order && model.session(worker)?.parent == lead
              && (resumed["note"] as? String)?.hasPrefix("Resuming “Life worker”: claude --resume in a new tab of its parent's Ghostty window") == true,
              "\(model.ghosttyLog.suffix(1)) \(resumed)")
        log = model.ghosttyLog.count
        let running = failure(resume(asking))
        check("resuming one that runs is refused", running?.code == "invalid" && running?.message.contains("is running: nothing to resume") == true, running?.message ?? "-")
        if var item = model.session(stranger) {
            item.closedAt = .now
            item.status = SessionStatus(state: .ended, since: .now)
            model.put(item)
        }
        check("resuming one not under the caller is refused, naming it", failure(resume(stranger))?.code == "not_mine")
        check("and without a calling session", failure(resume(helper, from: nil))?.code == "usage")
        check("and nothing opened for any of them", model.ghosttyLog.count == log && model.session(stranger)?.closedAt != nil)

        // session clear (T-757): /clear at its prompt, its input emptied first; refused anywhere else, nothing typed.
        let idle = "c1a00007-0000-4000-8000-000000000007"
        model.put(SessionItem(id: idle, customName: "Life idle", status: SessionStatus(state: .idle, since: .now), cwd: folder, repo: "life", branch: "main",
                              started: .now, pid: 999_807, tty: "/dev/ttys087", order: model.nextGridOrder, parent: lead, role: "Worker"))
        log = model.ghosttyLog.count
        let cleared = agent("session clear", ["session": String(idle.prefix(8)), "_session": lead])
        check("session clear types /clear at its prompt, its input emptied first, and says it goes on under a new id on its card",
              model.ghosttyLog.count == log + 1 && model.ghosttyLog.last == "clear the input, then type /clear in /dev/ttys087"
              && (cleared["note"] as? String)?.hasPrefix("Clearing “Life idle”: its input emptied and /clear typed") == true, "\(model.ghosttyLog.suffix(1)) \(cleared)")
        // T-1044: the command waits for the id it goes on under and prints it, or says where it shows.
        let next = "c1a00007-0000-4000-8000-0000000000a7"
        var asked = 0
        let waited = AgentCLI.awaitClear(cleared, pause: 0) { id in
            asked += 1
            return id == idle ? (asked < 3 ? ["id": idle] : ["id": idle, "continuedAs": next]) : ["id": id, "name": "Life idle"]
        }
        check("hq session clear waits for the new id and prints it", cleared["clearing"] as? Bool == true && waited["id"] as? String == next
              && (waited["note"] as? String)?.hasPrefix("Cleared “Life idle”: it goes on as c1a00007 on the same card") == true, "\(waited)")
        let never = AgentCLI.awaitClear(cleared, pause: 0) { _ in ["id": idle] }
        check("one whose Claude doesn't start again says where its new id will show", never["id"] as? String == idle
              && (never["note"] as? String)?.contains("hq session show c1a00007 names its new id") == true, "\(never)")
        log = model.ghosttyLog.count
        let asks = failure(agent("session clear", ["session": String(asking.prefix(8)), "_session": lead]))
        check("one that waits on the user is refused, saying why", asks?.code == "invalid" && asks?.message.contains("At its prompt only") == true, asks?.message ?? "-")
        check("as is one not under the caller, and nothing was typed",
              failure(agent("session clear", ["session": String(stranger.prefix(8)), "_session": lead]))?.code == "not_mine" && model.ghosttyLog.count == log)

        // hq help: the commands, with the shape of their JSON.
        let commands = ["session close", "session resume", "session clear"].compactMap { name in AgentCommands.all.first { $0.name == name } }
        check("hq help has session close, session resume and session clear, each with its JSON",
              commands.count == 3 && commands.allSatisfy { AgentCLI.usage($0).contains("\nJSON: {") })

        model.sessions.removeAll { [lead, worker, helper, asking, stranger, ghost, idle].contains($0.id) }
    }

    /// A slow start (T-887): at the deadline with no Claude on its terminal, HQ types the command once more and waits again;
    /// Didn't start only after that, and a report from it, however late, brings the card back.
    static func lateStartChecks(_ model: AppModel) async {
        let deadline = AppModel.startDeadline
        AppModel.startDeadline = 0.2
        RecordedWorld.claudeRunsOnTTY = false
        defer { AppModel.startDeadline = deadline }
        let id = "c2a00001-0000-4000-8000-000000000001", tty = "/dev/ttys091"
        model.put(SessionItem(id: id, customName: "Slow start", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "", branch: "",
                              started: .now, order: model.nextGridOrder))
        let typed = { model.ghosttyLog.filter { $0 == "type again cd '/tmp' && claude --session-id \(id) in \(tty)" }.count }
        model.awaitStart(id, tty: tty, typing: AppModel.typing("claude --session-id \(id)", in: "/tmp"))
        await expect("at the deadline with no Claude on its terminal, HQ types its command again and waits", typed() == 1
                     && model.session(id)?.awaitingStart != nil && model.session(id)?.startTrouble == nil, "\(model.ghosttyLog.suffix(2))")
        await expect("Didn't start only after the second wait, typed no more", model.session(id)?.startTrouble == .didntStart && typed() == 1,
                     String(describing: model.session(id)?.startTrouble))
        agent("hook", ["event": "{\"hook_event_name\":\"SessionStart\",\"session_id\":\"\(id)\",\"cwd\":\"/tmp\",\"source\":\"startup\"}"])
        await expect("a report after the deadline brings it back: running, not Didn't start", model.session(id)?.startTrouble == nil
                     && model.session(id)?.stateWords != "Didn't start" && model.session(id)?.closedAt == nil, model.session(id)?.stateWords ?? "gone")
        model.awaitStart(id, tty: tty, typing: "claude")
        RecordedWorld.claudeRunsOnTTY = true
        await expect("Claude running there without reporting: Not reporting at once, nothing typed", model.session(id)?.startTrouble == .notReporting
                     && !model.ghosttyLog.contains("type again claude in \(tty)"), String(describing: model.session(id)?.startTrouble))
        RecordedWorld.claudeRunsOnTTY = false
        model.sessions.removeAll { $0.id == id }

        // A resume (T-1000): its watch waits on the tab it opened, never on the tty its previous tab had, which another
        // session may run on now; and it types nothing into a tty an open card claims.
        let resumed = "c2a00001-0000-4000-8000-000000000002", holder = "c2a00001-0000-4000-8000-000000000003"
        let old = "/dev/ttys094", fresh = "/dev/ttys095"
        model.put(SessionItem(id: resumed, customName: "Resumed", status: SessionStatus(state: .ended, since: .now), cwd: "/tmp", repo: "",
                              branch: "", started: .now, tty: old, order: model.nextGridOrder, closedAt: .now))
        model.put(SessionItem(id: holder, customName: "On its old tty", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "",
                              branch: "", started: .now, tty: old, order: model.nextGridOrder))
        RecordedWorld.newTabTTY = fresh
        defer { RecordedWorld.newTabTTY = nil }
        let into = { (tty: String) in model.ghosttyLog.filter { $0 == "type again cd '/tmp' && claude --resume \(resumed) in \(tty)" }.count }
        model.resume(resumed)
        await expect("a resume's card takes its new tab's tty, and at the deadline its command is typed again there", into(fresh) == 1
                     && model.session(resumed)?.tty == fresh, "\(model.session(resumed)?.tty ?? "-") \(model.ghosttyLog.suffix(2))")
        await expect("never into the tty its previous tab had", model.session(resumed)?.startTrouble == .didntStart && into(old) == 0,
                     "\(model.ghosttyLog.suffix(3))")
        model.put(SessionItem(id: holder, customName: "On its new tty", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "",
                              branch: "", started: .now, tty: fresh, order: model.nextGridOrder))
        if var item = model.session(resumed) {
            item.status = SessionStatus(state: .ended, since: .now)
            item.startTrouble = nil
            model.put(item)
        }
        model.resume(resumed)
        await expect("a tab whose tty an open card claims gets nothing typed again: Didn't start", model.session(resumed)?.startTrouble == .didntStart
                     && into(fresh) == 1, "\(model.ghosttyLog.suffix(3))")
        model.sessions.removeAll { [resumed, holder].contains($0.id) }

        // A new tab's command waits for its shell's line editor (T-1000): a terminal out of canonical mode.
        var primary: Int32 = -1, secondary: Int32 = -1
        if openpty(&primary, &secondary, nil, nil, nil) == 0, let name = ttyname(secondary).map({ String(cString: $0) }) {
            defer { close(primary); close(secondary) }
            let canonical = await Task.detached { Ghostty.waitForPrompt(on: name, within: 0.3) }.value
            let waiting = Task.detached { Ghostty.waitForPrompt(on: name, within: 3) }
            try? await Task.sleep(for: .milliseconds(200))
            var mode = termios()
            tcgetattr(secondary, &mode)
            mode.c_lflag &= ~tcflag_t(ICANON)
            tcsetattr(secondary, TCSANOW, &mode)
            let editing = await waiting.value
            check("a new tab's command waits until its shell reads its own input: never while its terminal is canonical, at once after",
                  !canonical && editing, "canonical \(canonical), editing \(editing)")
        } else {
            check("a pseudo-terminal for the prompt wait", false)
        }

        // A second HQ asks the socket before it binds (T-715): this one answers on its own; nothing does on a dead path.
        let socket = AgentSocket.path
        let answered = await Task.detached { AgentSocket.answer(on: socket) }.value
        let dead = await Task.detached { AgentSocket.answer(on: socket + "-none") }.value
        check("the socket answers status with this HQ's version, a path with no HQ answers nothing", answered?.contains("dev") == true && dead == nil,
              "\(answered ?? "nothing") / \(dead ?? "nothing")")
    }
}
