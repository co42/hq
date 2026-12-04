import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: CLI

    static func cliChecks(_ model: AppModel) async {
        func settle(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)) }
        if let add = AgentCommands.all.first(where: { $0.name == "task add" }) {
            let dashed = try? AgentCLI.parse(["--not-mine: a title"], for: add)
            let ended = try? AgentCLI.parse(["--project", "HQ", "--", "--backlog"], for: add)
            let typed = Result { try AgentCLI.parse(["A title", "--type", "bug"], for: add) }
            check("a title may start with --, a bare -- ends the options, and --type is unknown", dashed?["title"] == "--not-mine: a title"
                  && ended?["title"] == "--backlog" && ended?["backlog"] == nil && (try? typed.get()) == nil,
                  "\(String(describing: dashed)) \(String(describing: ended)) \(typed)")
        }
        let session = "5e550000-0000-4000-8000-000000000001"
        let added = agent("task add", ["title": "Dedup layers on push #perf", "project": "Registry", "body": "Goal.", "status": "backlog", "_session": session])
        let key = added["id"] as? String ?? ""
        let id = TaskItem.key(key) ?? -1
        check("task add --status backlog makes a backlog task first in the list, with project, tags and the session; no type, no list",
              added["status"] as? String == "backlog" && added["list"] == nil && model.taskTree.top().first == id && added["type"] == nil
                && added["project"] as? String == "Registry" && (added["tags"] as? [String]) == ["perf"] && model.task(id)?.sessions == [session], "\(added)")
        let now = agent("task add", ["title": "Pair on this"])
        check("task add makes a todo task first in the list", now["status"] as? String == "todo" && model.taskTree.top().first == TaskItem.key(now["id"] as? String ?? ""))
        if let mine = TaskItem.key(now["id"] as? String ?? "") {
            model.setStatus(mine, .done)
            model.setStatus(mine, .todo)
            if let other = model.sessions.first(where: { $0.id != session })?.id {
                let refused = (agent("task edit", ["task": "T-\(mine)", "project": "Registry", "_session": other])["error"] as? JSONObject) ?? [:]
                check("a session's edit of a task it isn't on is refused, naming the task", refused["code"] as? String == "not_mine"
                      && (refused["message"] as? String ?? "").contains("Pair on this") && model.task(mine)?.project == nil, "\(refused)")
                let moveRefused = (agent("task move", ["task": "T-\(mine)", "status": "doing", "_session": other])["error"] as? JSONObject)?["code"] as? String
                check("and so is a move", moveRefused == "not_mine" && model.task(mine)?.status == .todo)
                // Every command that changes a task asks the same (T-323).
                func code(_ result: JSONObject) -> String? { (result["error"] as? JSONObject)?["code"] as? String }
                let subtasks = model.taskTree.children(of: mine).count
                let refusals = [
                    code(agent("task link", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "_session": other])),
                    code(agent("task unlink", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "_session": other])),
                    code(agent("task add", ["title": "Not mine to add", "parent": "T-\(mine)", "_session": other])),
                ]
                check("task link, unlink and add --parent refuse a task the session isn't on", refusals.allSatisfy { $0 == "not_mine" }
                      && model.task(mine)?.links.isEmpty == true && model.taskTree.children(of: mine).count == subtasks, "\(refusals)")
                let linked = agent("task link", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "not-mine": "true", "_session": other])
                let added = agent("task add", ["title": "Named by the user", "parent": "T-\(mine)", "not-mine": "true", "_session": other])
                check("and take --not-mine", code(linked) == nil && model.task(mine)?.links.count == 1 && added["parent"] as? String == "T-\(mine)",
                      "\(linked) \(added)")
                if let child = TaskItem.key(added["id"] as? String ?? "") { model.deleteTasks([child]) }
                agent("task unlink", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "not-mine": "true", "_session": other])
                agent("task edit", ["task": "T-\(mine)", "project": "Registry", "not-mine": "true", "_session": other])
                check("--not-mine lets it through, without linking the session", model.task(mine)?.project == "Registry"
                      && model.task(mine)?.sessions.contains(other) == false)
                // Changed once, not taken: the note says so and how to take it, as the refusal does (T-992).
                let take = "`hq task move T-\(mine) doing --not-mine` takes it"
                let once = agentReply("task edit", ["task": "T-\(mine)", "add-tag": "named", "not-mine": "true", "_session": other])
                let note = (once["warnings"] as? [String])?.first ?? ""
                check("a --not-mine change says the session still isn't on the task, and how to take it (T-992)",
                      note.contains("still isn't on T-\(mine)") && note.contains(take) && (refused["message"] as? String ?? "").contains(take), note)
                agent("task move", ["task": "T-\(mine)", "status": "doing", "not-mine": "true", "_session": other])
                check("starting the task links the session", model.task(mine)?.sessions.contains(other) == true)
                agent("task edit", ["task": "T-\(mine)", "add-tag": "owned", "_session": other])
                check("then it's the session's: no flag needed", model.task(mine)?.tags.contains("owned") == true)
                agent("task edit", ["task": "T-\(mine)", "add-tag": "terminal"])
                check("a terminal needs no flag", model.task(mine)?.tags.contains("terminal") == true)
            }
        }
        let sub = agent("task add", ["title": "Part of it", "parent": key])
        check("task add --parent makes a subtask", sub["parent"] as? String == key && model.taskTree.children(of: id).count == 1)
        // A wrong move is recorded and undone: the session's task under its own, as the EP session did.
        if let stray = TaskItem.key(agent("task add", ["title": "Stray", "_session": session])["id"] as? String ?? "") {
            let before = model.task(stray)
            agent("task edit", ["task": "T-\(stray)", "parent": key, "_session": session])
            check("a session moves its own task under another of its own", model.task(stray)?.parent == id)
            let history = agent("task history", ["task": "T-\(stray)"])
            let changes = ((history["edits"] as? [JSONObject])?.first?["changes"] as? [String]) ?? []
            check("task history shows the move: the parent, old → new", changes.contains("parent none → \(key)"), "\(history)")
            let asked = agent("task undo", ["task": "T-\(stray)"])
            check("task undo without --yes only says what it would put back", asked["wouldRevert"] != nil && model.task(stray)?.parent == id)
            agent("task undo", ["task": "T-\(stray)", "yes": "true"])
            check("task undo --yes puts the task back where it was", model.task(stray)?.parent == nil
                  && model.task(stray)?.order == before?.order, "\(String(describing: model.task(stray)?.parent))")
            agent("task delete", ["task": "T-\(stray)", "yes": "true"])
        }
        let review = agent("task move", ["task": key, "status": "review"])
        check("task move review is refused, pointing to hq ping", (review["error"] as? JSONObject)?["code"] as? String == "usage"
              && ((review["error"] as? JSONObject)?["message"] as? String)?.contains("hq ping") == true, "\(review)")
        let pinged = agent("ping", ["text": "Canary green", "link": key])
        check("hq ping is a ping with its link", pinged["state"] as? String == "ping"
              && ((pinged["links"] as? [JSONObject])?.first?["id"] as? String) == key, "\(pinged)")
        let reminded = agent("remind", ["text": "Check the canary", "at": "in 2h"])
        check("hq remind sets a reminder for later", reminded["state"] as? String == "later" && reminded["due"] != nil, "\(reminded)")
        // T-311: a reminder that links a task marks the task's row until it's done; the one due first wins.
        if let id = TaskItem.key(key) {
            let later = model.remind("Look at T-12 later", at: .now.addingTimeInterval(7200), links: [ModalRoute.task(id).selectionKey])
            let due = model.remind("Look at T-12 now", at: .now.addingTimeInterval(-60), links: [ModalRoute.task(id).selectionKey])
            let shown = model.reminder(for: .task(id))
            check("a task linked by a reminder shows it, the one due first, orange", shown?.id == due.id && model.reminderMark(due).due
                  && !model.reminderMark(later).due, "\(shown?.text ?? "none")")
            model.setDone(due.id, true)
            check("done, the next one shows", model.reminder(for: .task(id))?.id == later.id)
            model.removeNotice(due.id)
            model.removeNotice(later.id)
            check("none left, no mark", model.reminder(for: .task(id)) == nil)
        }
        let unreadable = agent("remind", ["text": "Check", "at": "someday"])
        check("hq remind refuses a time it can't read", (unreadable["error"] as? JSONObject)?["code"] as? String == "usage")
        let mine = agent("remind", ["text": "Look at the canary again", "at": "in 3h", "_session": session])
        let mineID = String((mine["id"] as? String ?? "").prefix(8))
        let others = agent("reminder delete", ["id": String((reminded["id"] as? String ?? "").prefix(8)), "_session": session])
        check("a session can't delete a reminder it didn't set", (others["error"] as? JSONObject)?["code"] as? String == "not_mine", "\(others)")
        let completed = agent("reminder done", ["id": mineID, "_session": session])
        check("hq reminder done completes a reminder this session set", completed["read"] != nil, "\(completed)")
        agent("reminder delete", ["id": mineID, "_session": session])
        check("hq reminder delete removes one this session set", !model.notices.contains { $0.text == "Look at the canary again" })
        let rows = (agent("ls", ["kind": "reminders"])["reminders"] as? [JSONObject]) ?? []
        check("hq ls reminders lists them, later ones as later", rows.contains { $0["text"] as? String == "Check the canary" && $0["state"] as? String == "later" })
        check("hq ls notifications is gone", agent("ls", ["kind": "notifications"])["error"] != nil)
        model.flushNoteWrites()
        if let path = model.task(id)?.path {
            try? (try? String(contentsOfFile: path, encoding: .utf8))?.replacingOccurrences(of: "status:", with: "type: bug\naliases: [dedup]\nstatus:")
                .write(toFile: path, atomically: true, encoding: .utf8)
            await settle(0.8)
            let statusBefore = model.task(id)?.status.rawValue
            agent("task edit", ["task": key, "body": "New description.", "add-tag": "chunks", "remove-tag": "perf"])
            await settle()
            let note = FrontMatter((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
            check("task edit changes what it's given and keeps the rest",
                  note.body == "New description.\n" && note.list("tags") == ["chunks"] && note.string("type") == "bug"
                    && note.list("aliases") == ["dedup"] && note.string("status") == statusBefore, note.text)
        }
        agent("task link", ["task": key, "item": "https://github.com/acme/registry/pull/418"])
        check("task link adds a PR", model.task(id)?.links.map(\.absoluteString) == ["https://github.com/acme/registry/pull/418"])
        // ls tasks lists todo and doing, as the page at rest; --backlog adds the backlog, --search finds any status (T-471).
        let atRest = agent("ls", ["kind": "tasks"])["tasks"] as? [JSONObject] ?? []
        let listed = agent("ls", ["kind": "tasks", "backlog": "true"])["tasks"] as? [JSONObject] ?? []
        let found = agent("ls", ["kind": "tasks", "search": model.task(id)?.title ?? "-"])["tasks"] as? [JSONObject] ?? []
        check("ls tasks lists the open ones, --backlog the backlog too, --search any status",
              atRest.allSatisfy { ["todo", "doing"].contains($0["status"] as? String ?? "") && $0["list"] == nil && $0["type"] == nil }
                && listed.contains { $0["status"] as? String == "backlog" } && found.contains { $0["id"] as? String == key },
              "\(atRest.count) \(listed.count) \(found.count)")
        let file = agent("file new", ["title": "Push path plan", "body": "# Push path plan\n", "_session": session, "task": key])
        check("file new links the file to its task and session", (file["tasks"] as? [String]) == [key] && model.files.contains { $0.tasks == [id] && $0.sessions == [session] })
        check("a note made for a task is in the task's project", model.files.first { $0.title == "Push path plan" }?.project == model.project(ofTask: id),
              "\(String(describing: model.files.first { $0.title == "Push path plan" }?.project)) vs \(String(describing: model.project(ofTask: id)))")
        check("file show takes a name without .md", agent("file show", ["file": "\(Vault.dayString(.now)) - Push path plan"])["body"] as? String == "# Push path plan\n")
        agent("file new", ["title": "Push path, second pass", "body": "# Push path, second pass\n", "_session": session, "task": key])
        let commas = agent("ping", ["text": "Second pass ready", "link": "\(key),\(Vault.dayString(.now)) - Push path, second pass"])
        check("hq ping --link takes a file name with a comma in it", (commas["links"] as? [JSONObject])?.count == 2, "\(commas)")
        if let second = model.files.first(where: { $0.title == "Push path, second pass" }) { model.deleteFile(second.id) }
        if let made = model.files.first(where: { $0.title == "Push path plan" }), let path = made.path {
            model.setProject(of: .file(made.id), "Registry")
            check("a file's row sets its project", model.file(made.id)?.project == "Registry")
            await undoStep(model)
            model.deleteFile(made.id)
            check("Delete on a file moves its note to the Trash", model.file(made.id) == nil && !FileManager.default.fileExists(atPath: path))
            model.undoManager?.undo()
            await expect("Undo brings it back", model.file(made.id) != nil && FileManager.default.fileExists(atPath: path))
            let asked = agent("file delete", ["file": made.id])
            check("file delete without --yes only says what it would delete", asked["wouldDelete"] as? String == made.id && model.file(made.id) != nil)
            agent("file delete", ["file": made.id, "yes": "true"])
            check("file delete --yes moves the note to the Trash", model.file(made.id) == nil && !FileManager.default.fileExists(atPath: path))
        }
        // task delete takes the task and its subtasks, only with --yes.
        if let parent = agent("task add", ["title": "Delete me"])["id"] as? String,
           let child = agent("task add", ["title": "Delete me too", "parent": parent])["id"] as? String {
            let asked = agent("task delete", ["task": parent])
            check("task delete without --yes only says what it would delete", asked["wouldDelete"] as? [String] == [parent, child]
                  && model.task(TaskItem.key(parent)) != nil)
            let deleted = agent("task delete", ["task": parent, "yes": "true"])
            check("task delete --yes deletes the task and its subtasks", deleted["deleted"] as? [String] == [parent, child]
                  && model.task(TaskItem.key(parent)) == nil && model.task(TaskItem.key(child)) == nil)
        }
        await noteStaysChecks(model)

        // A session started with a first message: a prompt file any shell reads whole.
        let message = "Work on \(key): it's \"quoted\", costs $5, runs `ls`,\nhas lines\nand 🦀."
        let before = model.ghosttyLog.count
        let started = agent("session new", ["name": "\(key) Dedup", "task": key, "message": message, "_cwd": "/tmp"])
        let spawned = started["id"] as? String ?? "-"
        let command = model.ghosttyLog.count > before ? model.ghosttyLog[before] : ""
        let promptPath = Store.directory.appending(path: "Prompts/\(spawned).md").path
        check("session new types claude with its id, name and the prompt file",
              command.contains("claude --session-id \(spawned) --name '\(key) Dedup' \"$(cat '\(promptPath)')\""), command)
        check("the prompt file keeps quotes, $, backticks, newlines and emoji",
              (try? String(contentsOfFile: promptPath, encoding: .utf8)) == message)
        check("the new session works on the task, at the end of the grid", model.task(id)?.sessions.contains(spawned) == true && model.gridSessions.last?.id == spawned)
        model.ghosttyFails = true
        model.beginStart(task: id)
        model.startFromDraft()
        await expect("a start Ghostty refuses keeps the form and says why", model.modal == .start && model.startDraft != nil && model.problem == .ghosttyUnreachable)
        model.ghosttyFails = false
        model.closeModal()
        model.problem = nil
        check("session new needs a name", (agent("session new", ["name": " ", "_cwd": "/tmp"])["error"] as? JSONObject)?["code"] as? String == "usage")
    }
}
