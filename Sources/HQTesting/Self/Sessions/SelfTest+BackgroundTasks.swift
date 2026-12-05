import Foundation
import HQKit
@testable import HQCore

/// Closing a session whose Claude runs background tasks (T-830): its transcript's count, the alert before any key, "1"
/// for Claude's question once forced, the net when the count missed them, from the page and from hq; Close Team and
/// Restart Session too.
extension SelfTest {
    static func backgroundTaskChecks(_ model: AppModel) async {
        let lead = "b7a00001-0000-4000-8000-000000000001", worker = "b7b00002-0000-4000-8000-000000000002"
        let quiet = "b7c00003-0000-4000-8000-000000000003"
        let transcript = NSTemporaryDirectory() + "HQ-background-\(worker).jsonl"
        let launches = [
            #"{"type":"user","toolUseResult":{"stdout":"","backgroundTaskId":"bselftest1"}}"#,
            #"{"type":"user","toolUseResult":{"isAsync":true,"status":"async_launched","agentId":"aselftest2"}}"#,
        ]
        try? (launches.joined(separator: "\n") + "\n").write(toFile: transcript, atomically: true, encoding: .utf8)
        let people: [(String, String, String?, Int32, String)] = [
            (lead, "Tasks lead", nil, 999_701, "/dev/ttys071"), (worker, "T-12 Worker", lead, 999_702, "/dev/ttys072"),
            (quiet, "Quiet worker", lead, 999_703, "/dev/ttys073"),
        ]
        for (id, name, parent, pid, tty) in people {
            var item = SessionItem(id: id, customName: name, live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: NSTemporaryDirectory(), repo: "tasks",
                                   branch: "main", started: .now, pid: pid, tty: tty, order: model.nextGridOrder, parent: parent)
            item.transcriptPath = id == worker ? transcript : "/tmp/HQ-background-none-\(id).jsonl"
            model.put(item)
        }
        let saved = (AppModel.quitWait, AppModel.answerWait, RecordedWorld.claudeRuns)
        AppModel.quitWait = .milliseconds(150)
        AppModel.answerWait = .milliseconds(100)
        // These Claudes never quit on their own: each one's /exit is answered here.
        RecordedWorld.claudeRuns = { (999_701...999_703).contains($0) }
        defer { (AppModel.quitWait, AppModel.answerWait, RecordedWorld.claudeRuns) = saved }

        model.readSessionFiles(worker, transcript: transcript)
        await expect("a session's background tasks are counted from its transcript: launched, not ended", model.runningBackgroundTasks(worker) == 2,
                     "\(String(describing: model.runningBackgroundTasks(worker)))")

        // Close Session asks first, with the count, and types nothing.
        var log = model.ghosttyLog.count
        model.closeSession(worker)
        check("Close Session on one with background tasks asks first, with their count, and types nothing",
              model.ghosttyLog.count == log + 1 && model.ghosttyLog.last == "ask close anyway \(worker): 2 background tasks"
              && model.runtime.closingTerminals[999_702] == nil, "\(model.ghosttyLog.suffix(2))")
        // Close Anyway: /exit, then "1" answers Claude's question (Exit and stop tasks) while it still runs.
        model.closeSession(worker, force: true)
        check("Close Anyway types /exit", model.ghosttyLog.last == "clear the input, then type /exit in /dev/ttys072", model.ghosttyLog.last ?? "-")
        await expect("then \"1\" answers Claude's question, Exit and stop tasks, while it still runs", model.ghosttyLog.last == "press 1 in /dev/ttys072",
                     model.ghosttyLog.last ?? "-")
        model.processExited(999_702)
        check("once it quits, its terminal closes and its count goes", model.ghosttyLog.last == "close /dev/ttys072"
              && model.runningBackgroundTasks(worker) == nil, model.ghosttyLog.last ?? "-")
        check("its transcript's reader stays, its tasks ended, for a resume to read on",
              model.runtime.transcripts[worker].map { $0.offset > 0 && $0.facts.tasks.launched.count == 2 } == true)

        // The net: no count, and Claude still runs after /exit: it asks about work the transcript didn't show.
        model.closeSession(quiet)
        await expect("a Claude still running after /exit with no count asks the user, without a count",
                     model.ghosttyLog.last == "ask close anyway \(quiet): still running", model.ghosttyLog.last ?? "-")
        model.answerBackgroundQuestion(quiet, stop: false, restart: false)
        check("Cancel presses Esc in its terminal: Stay, and its terminal no longer closes", model.ghosttyLog.last == "press escape in /dev/ttys073"
              && model.runtime.closingTerminals[999_703] == nil, model.ghosttyLog.last ?? "-")
        model.answerBackgroundQuestion(quiet, stop: true, restart: false)
        check("Close Anyway presses 1, and its terminal closes once it quits", model.ghosttyLog.last == "press 1 in /dev/ttys073"
              && model.runtime.closingTerminals[999_703] == "/dev/ttys073", model.ghosttyLog.last ?? "-")
        model.runtime.closingTerminals[999_703] = nil

        // Restart Session asks the same.
        let leads = transcript + ".lead"
        try? (launches.joined(separator: "\n") + "\n").write(toFile: leads, atomically: true, encoding: .utf8)
        model.edit(session: lead) { $0.transcriptPath = leads }
        model.readSessionFiles(lead, transcript: leads)
        await expect("its lead counts the same transcript's tasks", model.runningBackgroundTasks(lead) == 2)
        model.restartSession(lead)
        check("Restart Session on one with background tasks asks first, and types nothing",
              model.ghosttyLog.last == "ask restart anyway \(lead): 2 background tasks" && model.runtime.sessionRestarts[999_701] == nil, model.ghosttyLog.last ?? "-")
        model.restartSession(lead, force: true)
        await expect("Restart Anyway types /exit, then 1", model.ghosttyLog.suffix(2) == ["restart: clear the input, then type /exit in /dev/ttys071",
                                                                                       "press 1 in /dev/ttys071"], "\(model.ghosttyLog.suffix(2))")
        model.runtime.sessionRestarts[999_701] = nil
        model.edit(session: lead) { $0.restarting = false }

        // hq session close: refused with the count, --force closes it; the net from hq presses Esc and says so.
        model.edit(session: worker) { item in
            item.status = SessionStatus(state: .idle, since: .now)
            item.pid = 999_702
            item.closedAt = nil
        }
        model.readSessionFiles(worker, transcript: transcript)
        await expect("a resumed session reads on from where its Claude quit: what it stopped isn't running", model.runningBackgroundTasks(worker) == nil)
        try? (launches[0] + "\n").write(toFile: transcript + ".2", atomically: true, encoding: .utf8)
        model.edit(session: worker) { $0.transcriptPath = transcript + ".2" }
        model.readSessionFiles(worker, transcript: transcript + ".2")
        await expect("and counts what it starts", model.runningBackgroundTasks(worker) == 1)
        log = model.ghosttyLog.count
        let refused = agent("session close", ["session": String(worker.prefix(8)), "_session": lead])
        let message = failure(refused)?.message ?? ""
        check("hq session close refuses one with background tasks, with the count and --force, and types nothing",
              message == "“T-12 Worker” (\(worker.prefix(8))) has 1 background task running: closing it stops it. hq session close \(worker.prefix(8)) --force closes it anyway"
              && model.ghosttyLog.count == log, message)
        let forced = agent("session close", ["session": String(worker.prefix(8)), "_session": lead, "force": "true"])
        check("--force closes it: /exit, and the command doesn't wait", forced["quitting"] == nil
              && (forced["note"] as? String)?.contains("HQ answering Exit and stop tasks") == true
              && model.ghosttyLog.last == "clear the input, then type /exit in /dev/ttys072", "\(forced)")
        await expect("then 1", model.ghosttyLog.last == "press 1 in /dev/ttys072", model.ghosttyLog.last ?? "-")
        model.processExited(999_702)
        let waits = agent("session close", ["session": String(quiet.prefix(8)), "_session": lead])
        check("without a count, hq session close types /exit and tells the command to wait for it to quit", waits["quitting"] as? Bool == true)
        await expect("a Claude still running after /exit gets Esc from hq, and the session says it kept running",
                     model.ghosttyLog.last == "press escape in /dev/ttys073" && model.runtime.keptRunning.contains(quiet)
                     && model.runtime.closingTerminals[999_703] == nil, model.ghosttyLog.last ?? "-")
        let shown = agent("session show", ["session": String(quiet.prefix(8))])
        check("session show says so: what the waiting command reads", shown["keptRunning"] as? Bool == true, "\(shown)")

        // Close Team: one question for all, naming the ones with background tasks; each closes as if forced.
        model.edit(session: lead) { $0.restarting = false }
        log = model.ghosttyLog.count
        model.closeTeam(lead)
        check("Close Team asks once, naming the one with background tasks",
              model.ghosttyLog.dropFirst(log).first == "confirm close team \(lead), 2 sessions “Tasks lead” has 2 background tasks running: closing stops them.",
              "\(model.ghosttyLog.suffix(from: log))")
        await expect("and closes them all, answering 1 for each Claude still running",
                     model.ghosttyLog.suffix(from: log).filter { $0.hasPrefix("press 1") }.count == 2, "\(model.ghosttyLog.suffix(from: log))")
        model.runtime.keptRunning.removeAll()
        // Dropped without forget, as a start that failed drops it: what HQ held for it goes too (T-1155).
        model.runtime.closingTerminals[999_702] = nil
        model.sessions.removeAll { $0.id == worker }
        check("a session dropped from the model any way takes its transcript's reader and watches with it",
              model.runtime.transcripts[worker] == nil && model.runtime.titleWatchers[worker] == nil && model.runtime.backgroundHandles[worker] == nil,
              "reader \(model.runtime.transcripts[worker] != nil), watch \(model.runtime.titleWatchers[worker] != nil)")
        for (id, _, _, pid, _) in people where id != worker {
            model.runtime.closingTerminals[pid] = nil
            model.forget(id)
        }
        check("a session forgotten takes its transcript's reader with it", people.allSatisfy { model.runtime.transcripts[$0.0] == nil })
        try? FileManager.default.removeItem(atPath: transcript)
        try? FileManager.default.removeItem(atPath: transcript + ".2")
        try? FileManager.default.removeItem(atPath: transcript + ".lead")
    }
}
