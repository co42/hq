import Foundation
import HQKit

extension SelfTest {
    /// The CLI as sessions use it: parsing, lists that say when they're cut, partial edits, deep reads, stale writes.
    static func cliFixChecks(_ model: AppModel) async {
        func failure(_ result: JSONObject) -> (code: String, message: String)? {
            (result["error"] as? JSONObject).map { ($0["code"] as? String ?? "", $0["message"] as? String ?? "") }
        }
        func command(_ name: String) -> AgentCommand? { AgentCommands.all.first { $0.name == name } }
        func key(_ result: JSONObject) -> String { result["id"] as? String ?? "" }
        func id(_ result: JSONObject) -> Int { TaskItem.key(key(result)) ?? -1 }
        func body(_ ref: String) -> String { model.task(TaskItem.key(ref))?.body ?? "" }

        // Parsing, as models write flags.
        if let add = command("task add"), let ping = command("ping"), let link = command("task link") {
            let inline = try? AgentCLI.parse(["Title", "--project=HQ", "--status=doing"], for: add)
            check("--name=value is parsed", inline?["project"] == "HQ" && inline?["status"] == "doing" && inline?["title"] == "Title",
                  "\(String(describing: inline))")
            let twice = try? AgentCLI.parse(["Ready", "--link", "T-1", "--link", "T-2"], for: ping)
            check("a list option given twice keeps both", twice?["link"] == "T-1,T-2", "\(String(describing: twice))")
            let scalar = Result { try AgentCLI.parse(["Title", "--project", "A", "--project", "B"], for: add) }
            check("any other option given twice with two values is refused", (try? scalar.get()) == nil)
            let empty = Result { try AgentCLI.parse(["", "https://example.com/a"], for: link) }
            var message = ""
            if case .failure(let error as AgentError) = empty { message = error.message }
            check("an empty argument is reported as empty, not as a missing flag", message.hasPrefix("<task> is empty"), message)
            let routed = failure(agent("task link", ["task": " ", "item": "https://example.com/a"]))
            check("so is one the app gets", routed?.message.hasPrefix("<task> is empty") == true, "\(String(describing: routed))")
            check("a retired flag is dropped, with its value, so the command runs",
                  AgentCLI.retired(["A title", "--type", "bug", "--now", "--project", "HQ"], for: add) == ["A title", "--project", "HQ"])
            check("hq link <item> <task> runs task link <task> <item>",
                  (try? AgentCLI.retired(["link", "https://example.com/a", "T-12"])) == ["task", "link", "T-12", "https://example.com/a"])
        }
        let silent = AgentCommands.all.filter { $0.output.isEmpty }.map(\.name)
        check("every command's help ends with the shape of its JSON", silent.isEmpty && command("ls").map { AgentCLI.usage($0).contains("\nJSON: {") } == true,
              silent.joined(separator: ", "))
        check("hq status gives the build that runs", (agent("status", [:])["version"] as? String).map { !$0.isEmpty } == true
              && agent("status", [:])["startedAt"] != nil)
        check("a build stamp orders two builds", AgentVersion.build("17-dev (202611111020)") == 202_611_111_020 && AgentVersion.build("dev") == nil)

        // Lists say when they're cut, and refuse a filter that doesn't apply.
        let cut = agent("ls", ["kind": "tasks", "limit": "1"])
        let footer = AgentCLI.human(cut)
        check("a cut list says so on its last line", cut["nextOffset"] as? Int == 1
              && footer.components(separatedBy: "\n").last?.hasPrefix("1 of \(cut["total"] as? Int ?? 0): --limit") == true, footer)
        check("--tag on sessions is refused", failure(agent("ls", ["kind": "sessions", "tag": "hq"]))?.code == "usage")
        check("so is --here on tasks", failure(agent("ls", ["kind": "tasks", "here": "true"]))?.code == "usage")
        if let session = model.gridSessions.first(where: { !$0.cwd.isEmpty }) {
            let here = agent("ls", ["kind": "sessions", "here": "true", "_cwd": session.cwd, "_session": session.id])["sessions"] as? [JSONObject] ?? []
            let root = AgentCommands.repository(of: session.cwd)
            check("ls sessions --here lists the sessions in this repository, this one marked", here.contains { $0["id"] as? String == session.id && $0["thisSession"] as? Bool == true }
                  && here.allSatisfy { ($0["cwd"] as? String).map { ($0 as NSString).expandingTildeInPath }.map { $0 == root || $0.hasPrefix(root + "/") } == true }, "\(here.count) in \(root)")
            let nowhere = agent("ls", ["kind": "sessions", "here": "true", "_cwd": "/tmp/hq-nowhere-\(UUID().uuidString.prefix(6))"])["sessions"] as? [JSONObject]
            check("and none from a folder no session runs in", nowhere?.isEmpty == true)
            let shown = agent("session show", ["session": String(session.id.prefix(8))])
            check("session show takes the start of an id", shown["id"] as? String == session.id && shown["cwd"] != nil, "\(shown)")
            check("but not a start too short to be sure", failure(agent("session show", ["session": String(session.id.prefix(3))]))?.code == "not_found")
        }

        // A subtask takes its parent's project; a new task takes its links; -q gives the key.
        let story = agent("task add", ["title": "CLI story", "project": "Registry", "body": "The goal."])
        let child = agent("task add", ["title": "CLI child", "parent": key(story)])
        let other = agent("task add", ["title": "CLI child elsewhere", "parent": key(story), "project": "Billing"])
        check("task add --parent takes the parent's project, unless --project says otherwise",
              child["project"] as? String == "Registry" && other["project"] as? String == "Billing", "\(child) \(other)")
        let listed = agent("ls", ["kind": "tasks", "parent": key(story)])
        check("ls tasks --parent lists the tree under it, uncut", (listed["tasks"] as? [JSONObject])?.compactMap { $0["id"] as? String } == [key(child), key(other)]
              && listed["nextOffset"] == nil, "\(listed)")
        let linked = agent("task add", ["title": "CLI linked", "link": "https://github.com/acme/registry/pull/9,\(key(story))"])
        let linkedShow = agent("task show", ["task": key(linked)])
        check("task add --link links what it names", (linkedShow["linked"] as? [JSONObject])?.count == 2, "\(linkedShow["linked"] ?? "none")")
        check("-q prints the key alone", AgentCLI.keys(linked) == key(linked) && AgentCLI.keys(listed) == "\(key(child))\n\(key(other))")
        let before = model.tasks.count
        check("a link that names nothing creates no task", failure(agent("task add", ["title": "CLI bad link", "link": "nothing-called-this"]))?.code == "not_found"
              && model.tasks.count == before)

        // Notes: one date in the name, found by title.
        let dated = agent("file new", ["title": "2026-11-08 - CLI dated plan", "body": "# CLI dated plan\n\n## Next steps\nNone yet.\n"])
        let today = agent("file new", ["title": "\(Vault.dayString(.now)) - CLI today plan", "body": "# CLI today plan\n"])
        check("file new doesn't double a dated title's date, and takes it as the note's", dated["name"] as? String == "2026-11-08 - CLI dated plan"
              && today["name"] as? String == "\(Vault.dayString(.now)) - CLI today plan" && dated["title"] as? String == "CLI dated plan", "\(dated) \(today)")
        check("file show finds a note by its title", agent("file show", ["file": "CLI dated plan"])["name"] as? String == "2026-11-08 - CLI dated plan")
        agent("file write", ["file": "CLI dated plan", "section": "Next steps", "body": "Ship it."])
        agent("file write", ["file": "CLI dated plan", "replace": "# CLI dated plan", "with": "# CLI dated plan, v2"])
        let note = agent("file show", ["file": "2026-11-08 - CLI dated plan"])["body"] as? String ?? ""
        check("file write --section and --replace change one part", note == "# CLI dated plan, v2\n\n## Next steps\nShip it.\n", note)

        // task show: names, not paths; its reminders; several at once; deep, brief, body.
        agent("task link", ["task": key(story), "item": "2026-11-08 - CLI dated plan"])
        let reminder = model.remind("Look at the CLI story again", at: .now.addingTimeInterval(3600), links: [ModalRoute.task(id(story)).selectionKey])
        let text = AgentCLI.human(agent("task show", ["task": key(story)]))
        check("task show prints a note by the name file show takes, and no vault path", text.contains("file: 2026-11-08 - CLI dated plan")
              && !text.contains("hq/tasks/") && !text.contains("hq/files/"), text)
        check("and the reminders that link the task", text.contains("Reminder: \(reminder.id.uuidString.prefix(8)) [later] Look at the CLI story again"), text)
        check("ls reminders lists them", (agent("ls", ["kind": "reminders"])["reminders"] as? [JSONObject] ?? []).contains { $0["text"] as? String == reminder.text })
        model.removeNotice(reminder.id)
        if let childID = TaskItem.key(key(child)) { model.changeTask(childID, "Edit Task") { $0.body = "Child detail." } }
        if let otherID = TaskItem.key(key(other)) {
            model.changeTask(otherID, "Edit Task") { $0.body = "Done detail." }
            model.setStatus(otherID, .done)
        }
        let deep = agent("task show", ["task": key(story), "deep": "true"])["subtasks"] as? [JSONObject] ?? []
        check("task show --deep gives each open subtask's description, not a done one's", deep.first?["body"] as? String == "Child detail."
              && deep.dropFirst().first?["body"] == nil, "\(deep)")
        check("--deep prints it under the subtask's line", AgentCLI.human(agent("task show", ["task": key(story), "deep": "true"])).contains("\n      Child detail."))
        let brief = agent("task show", ["task": key(story), "brief": "true"])
        check("--brief leaves the description out", brief["body"] == nil && brief["subtasks"] != nil)
        check("--body prints the description only", AgentCLI.human(agent("task show", ["task": key(story), "body": "true"])) == "The goal.")
        let several = agent("task show", ["task": "\(key(story)),\(key(child))"])
        check("task show takes several tasks", (several["shown"] as? [JSONObject])?.count == 2 && AgentCLI.human(several).contains("\n-----\n"))

        // Partial edits: a box, a section, an exact text.
        let checklist = "The goal.\n\n## Done when\n- [x] One\n- [ ] At most 3 attempts\n- [ ] At most 3 retries\n- [ ] Canary green\n\n## Status\nStarted."
        agent("task edit", ["task": key(story), "body": checklist])
        let ticked = agent("task tick", ["task": key(story), "item": "canary"])
        check("task tick ticks the one item that starts so, and says how many are", AgentCLI.human(ticked).hasSuffix("ticked “Canary green”: 2 of 4 ticked")
              && body(key(story)).contains("- [x] Canary green"), AgentCLI.human(ticked))
        check("an item two start is refused, naming them", failure(agent("task tick", ["task": key(story), "item": "At most 3"]))?.code == "usage")
        check("an item none starts is not found", failure(agent("task tick", ["task": key(story), "item": "Nothing like it"]))?.code == "not_found")
        check("a ticked one says so", (agent("task tick", ["task": key(story), "item": "- [ ] Canary green"])["text"] as? String)?.contains("already ticked") == true)
        check("--untick clears it", (agent("task tick", ["task": key(story), "item": "One", "untick": "true"])["text"] as? String)?.hasSuffix("1 of 4 ticked") == true)
        agent("task edit", ["task": key(story), "section": "Status", "body": "## Status\nMerged; watching the canary."])
        agent("task edit", ["task": key(story), "section": "Decisions", "body": "- A budget per upload."])
        check("task edit --section replaces one section and adds a missing one at the end",
              body(key(story)) == checklist.replacingOccurrences(of: "- [x] One", with: "- [ ] One").replacingOccurrences(of: "- [ ] Canary", with: "- [x] Canary")
                .replacingOccurrences(of: "Started.", with: "Merged; watching the canary.") + "\n\n## Decisions\n- A budget per upload.", body(key(story)))
        let replaced = agent("task edit", ["task": key(story), "replace": "The goal.", "with": "The goal, in one line."])
        check("task edit --replace changes the one text, and says what changed", body(key(story)).hasPrefix("The goal, in one line.\n")
              && replaced["note"] as? String == "Changed: description", "\(replaced["note"] ?? "")")
        check("a text found twice is refused", failure(agent("task edit", ["task": key(story), "replace": "At most 3", "with": "x"]))?.code == "usage")
        check("a text not there is not found", failure(agent("task edit", ["task": key(story), "replace": "absent words", "with": "x"]))?.code == "not_found")
        check("--with alone is refused", failure(agent("task edit", ["task": key(story), "with": "x"]))?.code == "usage")
        // An empty --body is refused, naming the section; --clear empties on purpose (T-817).
        let kept = body(key(story))
        let empty = failure(agent("task edit", ["task": key(story), "section": "Status", "body": "\n"]))
        check("an empty --section body is refused, naming the section (T-817)", empty?.code == "usage" && empty?.message.contains("“Status” is empty") == true
              && body(key(story)) == kept, "\(empty?.message ?? "taken") \(body(key(story)))")
        check("so is its heading alone, and an empty whole --body", failure(agent("task edit", ["task": key(story), "section": "Status", "body": "## Status"]))?.code == "usage"
              && failure(agent("task edit", ["task": key(story), "body": " \n"]))?.code == "usage" && body(key(story)) == kept)
        agent("task edit", ["task": key(story), "section": "Decisions", "clear": "true"])
        check("--section --clear takes the section out, its heading too", body(key(story)) == kept.replacingOccurrences(of: "\n\n## Decisions\n- A budget per upload.", with: ""), body(key(story)))
        check("--clear on a section that isn't there is not found", failure(agent("task edit", ["task": key(story), "section": "Decisions", "clear": "true"]))?.code == "not_found")
        agent("task edit", ["task": key(story), "body": kept])
        check("file write refuses an empty section too", failure(agent("file write", ["file": "CLI dated plan", "section": "Next steps", "body": ""]))?.code == "usage")
        check("an edit that changes nothing says so", (agent("task edit", ["task": key(story), "project": "Registry"])["note"] as? String)?.hasPrefix("Nothing changed") == true)
        let reparented = agent("task edit", ["task": key(other), "parent": key(child)])["note"] as? String ?? ""
        check("task edit --parent says the parent changed (T-506)", reparented.hasPrefix("Changed: parent \(key(story)) → \(key(child))"), reparented)
        let back = agent("task edit", ["task": key(other), "parent": key(story)])["note"] as? String ?? ""
        check("and back", back.hasPrefix("Changed: parent \(key(child)) → \(key(story))"), back)

        // task move places a task in its list, as a drag does (T-908).
        let kids = { model.taskTree.children(of: TaskItem.key(key(story)) ?? 0).map { "T-\($0)" } }
        let edits = { (agent("task history", ["task": key(other)])["edits"] as? [JSONObject]) ?? [] }
        let logged = edits().count
        agent("task move", ["task": key(other), "first": "true"])
        check("task move --first puts it first among its siblings", kids() == [key(other), key(child)], "\(kids())")
        check("in one history entry", edits().count == logged + 1 && (edits().first?["command"] as? String) == "task move", "\(edits().first ?? [:])")
        agent("task undo", ["task": key(other), "yes": "true"])
        check("and task undo puts it back", kids() == [key(child), key(other)], "\(kids())")
        agent("task move", ["task": key(other), "before": key(child)])
        check("--before T-m puts it just above", kids() == [key(other), key(child)], "\(kids())")
        agent("task move", ["task": key(other), "last": "true"])
        check("--last puts it last", kids() == [key(child), key(other)], "\(kids())")
        let placed = agent("task add", ["title": "CLI placed"])
        let beside = agent("task move", ["task": key(placed), "after": key(child), "status": "backlog"])
        check("--after T-m in another list takes it there, with a status too", kids() == [key(child), key(placed), key(other)] && beside["status"] as? String == "backlog",
              "\(kids()) \(beside)")
        check("a move with neither a status nor a place is refused", failure(agent("task move", ["task": key(placed)]))?.code == "usage")
        check("so are two places", failure(agent("task move", ["task": key(placed), "first": "true", "after": key(child)]))?.code == "usage")
        check("and a place in its own subtasks", failure(agent("task move", ["task": key(story), "before": key(child)]))?.code == "usage"
              && model.taskTree.parent(of: TaskItem.key(key(story)) ?? 0) == nil)
        if let id = TaskItem.key(key(placed)) { model.deleteTasks([id], tell: false) }

        // The backlog is a status (v16, T-471): task move takes it at any level, and the flags it replaced still run.
        let later = agent("task add", ["title": "CLI later", "status": "backlog"])
        let brought = agent("task move", ["task": key(later), "status": "todo"])
        check("task move todo takes a backlog task out of the backlog, in its place", brought["status"] as? String == "todo" && brought["list"] == nil, "\(brought)")
        let step = agent("task add", ["title": "CLI later step", "parent": key(later)])
        check("task move backlog works on a subtask", agent("task move", ["task": key(step), "status": "backlog"])["status"] as? String == "backlog")
        check("an unknown status names the four", failure(agent("task move", ["task": key(later), "status": "inbox"]))?.message.contains("backlog, todo, doing, done") == true)
        if let move = command("task move"), let add = command("task add") {
            check("--list backlog still runs, as task move T-n backlog", AgentCLI.retired(["T-9", "todo", "--list", "backlog"], for: move) == ["T-9", "backlog"])
            check("--list tasks is dropped", AgentCLI.retired(["T-9", "todo", "--list=tasks"], for: move) == ["T-9", "todo"])
            check("task add --backlog still runs, as --status backlog", AgentCLI.retired(["Later", "--backlog"], for: add) == ["Later", "--status", "backlog"])
        }
        let told = agent("ping", ["text": "CLI story ready", "task": key(story)])
        let set = agent("remind", ["text": "CLI story again", "at": "in 2h", "task": key(story)])
        check("ping and remind take --task", (told["links"] as? [JSONObject])?.first?["id"] as? String == key(story)
              && (set["links"] as? [JSONObject])?.first?["id"] as? String == key(story), "\(told) \(set)")
        let flagged = agent("remind", ["text": "CLI story flagged", "at": "in 2h", "important": "true"])
        check("hq remind --important is accepted and ignored for one release (T-921)", flagged["id"] != nil, "\(flagged)")
        for row in [told, set, flagged] { if let rowID = (row["id"] as? String).flatMap({ UUID(uuidString: $0) }) { model.removeNotice(rowID) } }
        // A deleted task's key isn't given to the next new one, though nothing names it any more (T-516).
        if let gone = model.addTask(status: .todo, title: "Key that goes") {
            model.deleteTasks([gone.id])
            let next = model.addTask(status: .todo, title: "Key after it")
            check("a deleted task's key isn't given again", (next?.id ?? 0) > gone.id, "T-\(gone.id) then T-\(next?.id ?? 0)")
            if let next { model.deleteTasks([next.id]) }
        }
        // A ping is the session's state (T-893): its card says Pinged until the user looks or answers; a second one replaces it,
        // and says so; hq notify --important is its old name, plain hq notify is refused.
        let speaker = "cli-speaker-session"
        model.put(SessionItem(id: speaker, customName: "CLI speaker", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "cli", branch: "main",
                              started: .now, order: model.nextGridOrder))
        @discardableResult func said(_ command: String, _ args: [String: String]) -> JSONObject {
            (try? JSONSerialization.jsonObject(with: AgentRouter.handle(JSON.data(["command": command, "args": args.merging(["_session": speaker]) { a, _ in a }])))) as? JSONObject ?? [:]
        }
        func prompt(_ text: String) -> HookEvent {
            var event = HookEvent(name: "UserPromptSubmit", sessionID: speaker)
            event.prompt = text
            return event
        }
        let first = said("ping", ["text": "Retry budget ready to check"])
        check("a ping is on its session: Pinged on its card, its words in its tooltip", model.session(speaker)?.stateWords == "Pinged"
              && model.session(speaker)?.waitReason == "Pinged: Retry budget ready to check" && model.session(speaker)?.waitsOnUser == true,
              "\(String(describing: model.session(speaker)?.stateWords))")
        let second = said("notify", ["text": "Retry budget merged: restart HQ", "important": "true"])
        check("hq notify --important pings too, and a second ping says it replaced the first; the first doesn't",
              (first["warnings"] as? [String] ?? []).isEmpty && model.session(speaker)?.ping?.text == "Retry budget merged: restart HQ"
              && (second["warnings"] as? [String])?.first?.hasPrefix("replaced your unread ping “Retry budget ready to check”") == true,
              "\(second["warnings"] ?? "none")")
        let news = said("notify", ["text": "Step 2 done"])
        check("plain hq notify is refused, pointing to the task's Status and hq ping", (news["error"] as? JSONObject)?["code"] as? String == "usage"
              && ((news["error"] as? JSONObject)?["message"] as? String)?.contains("hq ping") == true, "\(news)")
        model.receive(prompt("<cross-session-message from=\"x\">Done</cross-session-message>"))
        check("another session's message leaves the ping", model.session(speaker)?.ping != nil)
        model.receive(prompt("Merged, thanks"))
        check("the user's next prompt reads it", model.session(speaker)?.ping == nil && model.session(speaker)?.stateWords != "Pinged")
        said("ping", ["text": "One more thing"])
        let cleared = said("ping", ["clear": "true"])
        check("hq ping --clear ends it", (cleared["result"] as? JSONObject)?["cleared"] as? Int == 1 && model.session(speaker)?.ping == nil, "\(cleared)")
        model.notices.removeAll { $0.source == speaker }
        model.sessions.removeAll { $0.id == speaker }

        // A session's view: its project first, a stale write refused, a needless --not-mine said.
        let session = "5e550000-0000-4000-8000-00000000c71a"
        agent("hook", ["event": "{\"hook_event_name\":\"SessionStart\",\"session_id\":\"\(session)\",\"cwd\":\"/tmp\",\"source\":\"startup\"}", "ghostty": "true"])
        let mine = agent("task add", ["title": "CLI ctx mine", "project": "CtxHome", "status": "doing", "body": "Mine.", "_session": session])
        let sibling = agent("task add", ["title": "CLI ctx sibling", "project": "CtxHome", "status": "doing"])
        let away = agent("task add", ["title": "CLI ctx away", "project": "CtxAway", "status": "doing"])
        let ctx = agent("ctx", ["_session": session])["text"] as? String ?? ""
        check("hq ctx lists what is doing in this session's project, and counts the rest", ctx.contains("CLI ctx sibling") && !ctx.contains("CLI ctx away")
              && ctx.contains("doing in other projects (hq ctx --all)"), ctx)
        check("hq ctx --all lists every project's", (agent("ctx", ["_session": session, "all": "true"])["text"] as? String)?.contains("CLI ctx away") == true)
        let due = model.remind("CLI due one", at: .now.addingTimeInterval(-60), links: [ModalRoute.task(id(mine)).selectionKey])
        let start = model.startContext(session)
        check("the start text names the hq skill and a reminder due on its task", start.contains("Load the hq skill") && !start.contains("hq-tasks")
              && start.contains("A reminder is due on it: CLI due one"), start)
        model.removeNotice(due.id)
        agent("task show", ["task": key(mine), "_session": session])
        model.changeTask(id(mine), "Edit Task") { $0.body = "The user's edit." }
        let stale = failure(agent("task edit", ["task": key(mine), "body": "The session's old copy.", "_session": session]))
        check("task edit --body is refused when the description changed since the session read it", stale?.code == "stale"
              && stale?.message.contains("Read it again") == true && body(key(mine)) == "The user's edit.",
              "\(String(describing: stale))")
        agent("task edit", ["task": key(mine), "section": "Status", "body": "Going.", "_session": session])
        check("a section edit goes through: it changes only its part", body(key(mine)) == "The user's edit.\n\n## Status\nGoing.", body(key(mine)))
        agent("task show", ["task": key(mine), "body": "true", "_session": session])
        agent("task edit", ["task": key(mine), "body": "Read, then written.", "_session": session])
        check("read again, the write goes through", body(key(mine)) == "Read, then written.")
        agent("task edit", ["task": key(mine), "body": "Its own text, again.", "_session": session])
        check("and the session's own write counts as read", body(key(mine)) == "Its own text, again.")
        model.changeTask(id(mine), "Edit Task") { $0.body = "Another edit." }
        agent("task edit", ["task": key(mine), "body": "Forced.", "force": "true", "_session": session])
        check("--force writes over it", body(key(mine)) == "Forced.")
        let needless = (try? JSONSerialization.jsonObject(with: AgentRouter.handle(JSON.data(["command": "task edit", "args":
            ["task": key(mine), "add-tag": "cli", "not-mine": "true", "_session": session]])))) as? JSONObject ?? [:]
        check("a needless --not-mine is said as done, not as a failure (T-510), and the command runs", (needless["warnings"] as? [String])?.first == "done: \(key(mine)) is yours already, so --not-mine wasn't needed"
              && model.task(id(mine))?.tags.contains("cli") == true, "\(needless["warnings"] ?? "none")")
        check("every reply names the build that runs", needless["app"] as? String == AgentVersion.atLaunch)
        // The release notes' top entry, the test copy marked dev (T-546): `17-dev (202611171700)`.
        check("the test copy's version is the release notes' top entry, marked dev", AgentVersion.atLaunch.wholeMatch(of: /\d+(\.\d+)*-dev \(\d{12}\)/) != nil,
              AgentVersion.atLaunch)
        agent("hook", ["event": "{\"hook_event_name\":\"SessionEnd\",\"session_id\":\"\(session)\",\"reason\":\"other\"}"])

        // Leave the seed as it was.
        model.deleteTasks([story, linked, later, mine, sibling, away].map(id))
        for name in ["CLI dated plan", "CLI today plan"] { if let file = model.files.first(where: { $0.title == name }) { model.deleteFile(file.id) } }
    }

    /// A session linked to a PR through hq (T-951): session new --pr, session link and unlink, a refused address, a session that isn't its own.
    private static func cliSessionPRChecks(_ model: AppModel, lead: String, worker: String, other: String) async {
        func failure(_ result: JSONObject) -> (code: String, message: String)? {
            (result["error"] as? JSONObject).map { ($0["code"] as? String ?? "", $0["message"] as? String ?? "") }
        }
        let pr = "https://github.com/acme/registry/pull/418"
        let started = model.sessions.count

        let review = agent("session new", ["name": "CLI review", "pr": pr + "/files?w=1", "_session": lead])
        let reviewID = review["id"] as? String ?? ""
        check("session new --pr starts it linked to the PR, as Start Review Session does", model.session(reviewID)?.links == [pr] && review["links"] as? [String] == [pr]
              && model.session(reviewID)?.startRequest?.pullRequest == pr && (review["started"] as? String)?.contains(", linked to \(pr)") == true
              && model.session(reviewID)?.startRequest?.message.hasPrefix("Review PR \(pr)") == true, "\(review)")
        let refusals = [("an issue", "https://github.com/acme/registry/issues/9"), ("another site", "https://gitlab.com/acme/registry/pull/9"), ("not an address", "T-12")]
            .map { ($0.0, failure(agent("session new", ["name": "CLI refused", "pr": $0.1, "_session": lead])), failure(agent("session link", ["url": $0.1, "_session": lead]))) }
        check("a URL that isn't a GitHub PR is refused, with why, by session new and session link",
              refusals.allSatisfy { $0.1?.code == "invalid" && $0.2?.code == "invalid" && $0.1?.message.contains("A PR is https://github.com/") == true }
              && refusals[0].1?.message.contains("an issue, not a pull request") == true && refusals[1].1?.message.contains("not a GitHub pull request address") == true
              && model.sessions.count == started + 1 && model.session(lead)?.links.isEmpty == true, "\(refusals)")

        let linked = agent("session link", ["url": pr, "_session": lead])
        check("session link links this session", model.session(lead)?.links == [pr] && linked["links"] as? [String] == [pr], "\(linked)")
        check("linking twice changes nothing and says so", (agent("session link", ["url": pr, "_session": lead])["note"] as? String)?.hasPrefix("Nothing changed") == true
              && model.session(lead)?.links == [pr])

        let own = agent("session link", ["url": pr, "session": String(worker.prefix(8)), "_session": lead])
        check("--session links one it started", model.session(worker)?.links == [pr] && own["id"] as? String == worker, "\(own)")
        let theirs = failure(agent("session link", ["url": pr, "session": other, "_session": lead]))
        let alien = failure(agent("session unlink", ["url": pr, "session": other, "_session": lead]))
        check("a session that isn't under this one is refused, naming where it is", theirs?.code == "not_mine" && alien?.code == "not_mine"
              && theirs?.message.contains("isn't under this session") == true && model.session(other)?.links.isEmpty == true, "\(String(describing: theirs))")
        check("outside a session, without --session, it says to run it from one", failure(agent("session link", ["url": pr]))?.code == "usage")

        let unlinked = agent("session unlink", ["url": pr, "session": worker, "_session": lead])
        check("session unlink takes it off", model.session(worker)?.links.isEmpty == true && unlinked["links"] == nil, "\(unlinked)")
        let never = failure(agent("session unlink", ["url": pr, "session": worker, "_session": lead]))
        check("unlinking one that isn't linked is refused, not silent", never?.code == "not_found" && never?.message.contains("isn't linked to \(pr)") == true, "\(String(describing: never))")
        _ = agent("session unlink", ["url": pr, "_session": lead])
        check("without --session it is this session's", model.session(lead)?.links.isEmpty == true)
        check("with no clone of its repository known, --pr opens in the caller's folder and says so", model.session(reviewID)?.cwd == model.session(lead)?.cwd
              && (review["started"] as? String)?.contains("HQ knows no clone of acme/registry") == true, "\(review)")
        model.put({ var item = model.session(other)!; item.origin = "acme/registry"; return item }())
        let cloned = agent("session new", ["name": "CLI cloned review", "pr": pr, "_session": lead])
        let chosen = agent("session new", ["name": "CLI chosen review", "pr": pr, "cwd": NSTemporaryDirectory(), "_session": lead])
        check("with a clone known, --pr opens there, as Start Review Session; --cwd still wins", model.session(cloned["id"] as? String)?.cwd == "/tmp"
              && (cloned["started"] as? String)?.contains("knows no clone") == false
              && model.session(chosen["id"] as? String)?.cwd == (NSTemporaryDirectory() as NSString).standardizingPath, "\(cloned) \(chosen)")
        model.sessions.removeAll { [reviewID, cloned["id"] as? String, chosen["id"] as? String].contains($0.id) }
        model.put({ var item = model.session(other)!; item.origin = nil; return item }())
    }

    /// Teams and roles through hq (T-407, T-414): session new under its caller, beside it, with a role and a history;
    /// session edit --parent; ctx with the team; ls sessions --tree; ls roles; role show, new, edit, delete; each refusal.
    static func cliTeamChecks(_ model: AppModel) async {
        func failure(_ result: JSONObject) -> (code: String, message: String)? {
            (result["error"] as? JSONObject).map { ($0["code"] as? String ?? "", $0["message"] as? String ?? "") }
        }
        let lead = "c11ea100-0000-4000-8000-000000000001", other = "c11ea200-0000-4000-8000-000000000002"
        let folder = NSTemporaryDirectory()
        model.put(SessionItem(id: lead, customName: "CLI lead", status: SessionStatus(state: .idle, since: .now), cwd: folder, repo: "cli", branch: "main",
                              started: .now, tty: "/dev/ttys077", order: model.nextGridOrder, role: "Leader"))
        model.put(SessionItem(id: other, customName: "CLI other lead", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "cli", branch: "other",
                              started: .now, order: model.nextGridOrder))
        guard let task = model.addTask(status: .todo, title: "CLI team piece", session: lead) else { return check("a task for the team", false) }

        // session new: under its caller, in its Ghostty window, with a role.
        var log = model.ghosttyLog.count
        let worker = agent("session new", ["name": "CLI worker", "task": task.key, "role": "worker", "_session": lead])
        let workerID = worker["id"] as? String ?? ""
        check("session new from a session starts under it, with its role, in a tab of its Ghostty window",
              model.session(workerID)?.parent == lead && model.session(workerID)?.role == "Worker" && worker["role"] as? String == "Worker"
              && worker["parent"] as? String == lead && model.ghosttyLog.count == log + 1
              && model.ghosttyLog.last?.hasPrefix("new tab in the window of /dev/ttys077, in \(folder): claude --session-id \(workerID)") == true
              && (worker["started"] as? String)?.contains("it reports to you") == true, "\(worker) \(model.ghosttyLog.last ?? "-")")
        check("a session started by another opens its tab behind: Ghostty keeps the front and its window the tab it showed (T-488)",
              model.ghosttyLog.last?.hasSuffix("(behind)") == true, model.ghosttyLog.last ?? "-")
        let behind = Ghostty.behindTabScript(in: folder, beside: "/dev/ttys077")
        let front = Ghostty.newTabScript(in: folder, beside: nil)
        check("behind, the tab comes from Ghostty's new-tab action, the window's tab shown again, Ghostty never activated; in front, activated",
              behind.contains("perform action \"new_tab\"") && behind.contains("select tab shown")
              && !behind.contains("activate") && front.contains("activate") && !front.contains("select tab shown"), behind)
        check("both wait for the new shell and return its tty, typing nothing: HQ types once the shell is at its prompt (T-507, T-1000)",
              behind.contains("pid of term") && front.contains("pid of term") && !behind.contains("input text") && !front.contains("input text")
              && behind.contains("return tty of term") && front.contains("return tty of term"))
        func compiles(_ script: String) -> String? {
            var error: NSDictionary?
            return NSAppleScript(source: script)?.compileAndReturnError(&error) == true ? nil : "\(error ?? [:])"
        }
        let broken = [behind, front, Ghostty.behindTabScript(in: folder, beside: nil)].compactMap(compiles)
        check("both scripts compile against Ghostty's dictionary", broken.isEmpty, broken.joined(separator: "; "))
        let beside = agent("session new", ["name": "CLI handoff", "beside": "true", "_session": workerID])
        check("--beside starts it at the caller's level: under the caller's parent", model.session(beside["id"] as? String)?.parent == lead, "\(beside)")
        let top = agent("session new", ["name": "CLI top", "parent": "none", "_session": lead])
        check("--parent none starts it at the top level", (top["id"] as? String).map { model.session($0)?.parent == nil && model.session($0) != nil } == true, "\(top)")
        log = model.ghosttyLog.count
        let named = agent("session new", ["name": "CLI under other", "parent": "CLI other lead", "history": String(lead.prefix(8)), "_session": lead])
        check("--parent takes a name, --history a session's conversation and its folder; a parent not in Ghostty opens a tab in the front window",
              model.session(named["id"] as? String)?.parent == other && model.ghosttyLog.count == log + 1
              && model.ghosttyLog.last?.hasPrefix("new tab in \(folder): claude --resume \(lead) --fork-session") == true, model.ghosttyLog.last ?? "-")
        let both = failure(agent("session new", ["name": "CLI both", "beside": "true", "parent": "none", "_session": lead]))
        let alone = failure(agent("session new", ["name": "CLI alone", "beside": "true", "cwd": folder]))
        let noRole = failure(agent("session new", ["name": "CLI no role", "role": "Pilot", "_session": lead]))
        let noParent = failure(agent("session new", ["name": "CLI no parent", "parent": "nobody-at-all", "_session": lead]))
        check("--beside with --parent, or outside a session, is refused", both?.code == "usage" && alone?.code == "usage", "\(String(describing: both)) \(String(describing: alone))")
        check("an unknown role is refused, naming the roles", noRole?.code == "not_found" && noRole?.message.contains("Roles: Leader, Worker") == true, noRole?.message ?? "-")
        check("an unknown session is refused, naming the open ones, the latest first", noParent?.code == "not_found"
              && noParent?.message.contains("Open sessions: ") == true && noParent?.message.contains("CLI worker") == true, noParent?.message ?? "-")
        let refused = model.sessions.filter { ["CLI both", "CLI alone", "CLI no role", "CLI no parent"].contains($0.name) }
        check("and a refused one starts nothing", refused.isEmpty, "\(refused.map(\.name))")

        // session edit --parent: Move Under, Make Root, never under its own team.
        let handoff = beside["id"] as? String ?? ""
        let moved = agent("session edit", ["session": handoff, "parent": String(workerID.prefix(8))])
        check("session edit --parent moves it under another", model.session(handoff)?.parent == workerID && moved["note"] as? String == "Moved under “CLI worker”", "\(moved)")
        let loop = failure(agent("session edit", ["session": lead, "parent": handoff]))
        let itself = failure(agent("session edit", ["session": lead, "parent": lead]))
        check("never under a session of its own team, nor itself", loop?.code == "invalid" && loop?.message.contains("its own team") == true
              && itself?.code == "invalid" && model.session(lead)?.parent == nil, "\(String(describing: loop)) \(String(describing: itself))")
        check("without --parent it says what to change", failure(agent("session edit", ["session": handoff]))?.code == "usage")
        agent("session edit", ["session": handoff, "parent": "none"])
        check("--parent none makes it a root", model.session(handoff)?.parent == nil)
        check("a move that changes nothing says so", (agent("session edit", ["session": handoff, "parent": "none"])["note"] as? String)?.hasPrefix("Nothing changed") == true)
        agent("session edit", ["session": handoff, "parent": lead])

        // session edit --name (T-905): at a running session's prompt, /rename typed and the name shown; its transcript's
        // /rename keeps it; one that waits on the user gets no keys; an ended one is renamed in HQ only.
        log = model.ghosttyLog.count
        let renamed = agent("session edit", ["session": lead, "name": "CLI lead renamed"])
        check("session edit --name types /rename at a running session's prompt, and HQ shows the name",
              model.ghosttyLog.count == log + 1 && model.ghosttyLog.last == "clear the input, then type /rename CLI lead renamed in /dev/ttys077"
              && model.session(lead)?.name == "CLI lead renamed" && (renamed["note"] as? String)?.hasPrefix("Renamed: /rename typed") == true,
              "\(renamed) \(model.ghosttyLog.last ?? "-")")
        if var item = model.session(lead) {
            _ = AppModel.applyTitles(.init(renamed: "CLI lead renamed"), to: &item)
            model.put(item)
        }
        check("its transcript's /rename keeps the name", model.session(lead)?.name == "CLI lead renamed", model.session(lead)?.name ?? "-")
        if var item = model.session(lead) {
            item.status = SessionStatus(state: .waiting(.question), since: .now)
            model.put(item)
        }
        log = model.ghosttyLog.count
        let asking = failure(agent("session edit", ["session": lead, "name": "CLI lead asks"]))
        check("one that waits on the user is refused, no keys typed", asking?.code == "invalid" && model.ghosttyLog.count == log
              && model.session(lead)?.name == "CLI lead renamed", asking?.message ?? "-")
        if var item = model.session(lead) {
            item.status = SessionStatus(state: .idle, since: .now)
            model.put(item)
        }
        if var item = model.session(other) {
            item.status = SessionStatus(state: .ended, since: .now)
            model.put(item)
        }
        let ended = agent("session edit", ["session": other, "name": "CLI other renamed"])
        check("an ended session is renamed in HQ at once, nothing typed", model.session(other)?.name == "CLI other renamed"
              && model.ghosttyLog.count == log && ended["note"] as? String == "Renamed in HQ", "\(ended)")
        _ = agent("session edit", ["session": other, "name": "CLI other lead"])
        if var item = model.session(other) {
            item.status = SessionStatus(state: .idle, since: .now)
            model.put(item)
        }
        _ = agent("session edit", ["session": lead, "name": "CLI lead"])
        if var item = model.session(lead) {
            _ = AppModel.applyTitles(.init(renamed: "CLI lead"), to: &item)
            model.put(item)
        }

        await cliSessionPRChecks(model, lead: lead, worker: workerID, other: other)

        // ctx: the role, who started it, and its sessions with their role, state and task.
        let leadCtx = agent("ctx", ["_session": lead])
        let leadText = leadCtx["text"] as? String ?? ""
        check("hq ctx shows the session's role and its sessions with their role, state and task, indented",
              leadText.hasPrefix("This session: CLI lead · Leader") && leadText.contains("Your sessions (")
              && leadText.contains("\n  \(workerID.prefix(8)) [idle] CLI worker · Worker · \(task.key)")
              && (leadCtx["team"] as? [JSONObject])?.compactMap { $0["id"] as? String }.contains(handoff) == true, leadText)
        let workerText = agent("ctx", ["_session": workerID])["text"] as? String ?? ""
        check("and the session that started it, with how to message it", workerText.contains("Started by: CLI lead (Leader, idle) · \(lead.prefix(8)). You report to it: SendMessage, to “CLI lead”")
              && !workerText.contains("Other open sessions:\n  CLI lead"), workerText)

        // ls sessions --tree, ls roles.
        let tree = agent("ls", ["kind": "sessions", "tree": "true"])
        let rows = (tree["sessions"] as? [JSONObject] ?? []).map { ($0["id"] as? String ?? "", $0["depth"] as? Int ?? -1) }
        let at = rows.firstIndex { $0.0 == lead }
        check("ls sessions --tree lists each team under its top session, with depths", at.map { rows.indices.contains($0 + 1) && rows[$0 + 1] == (workerID, 1) && rows[$0].1 == 0 } == true
              && AgentCLI.human(tree).contains("\n  \(workerID.prefix(8)) [Idle] CLI worker · Worker"), "\(rows.suffix(6))")
        check("--tree is for sessions only", failure(agent("ls", ["kind": "tasks", "tree": "true"]))?.code == "usage")
        let roles = agent("ls", ["kind": "roles"])
        check("ls roles lists them, shipped ones first, with how many open sessions have each", (roles["roles"] as? [JSONObject])?.prefix(2).compactMap { $0["name"] as? String } == ["Leader", "Worker"]
              && AgentCLI.human(roles).hasPrefix("Leader [indigo] Leads a story and keeps its task tree small and current. Never writes the code. · opus xhigh · ships with HQ · "), AgentCLI.human(roles))

        // role show, new, edit, delete.
        let shown = AgentCLI.human(agent("role show", ["role": "worker"]))
        check("role show prints its line, its text and who uses it", shown.hasPrefix("Worker [brown] · opus high · ships with HQ · ") && shown.contains(RoleItem.workerText)
              && shown.contains("\n\nUsed by:\n") && shown.contains("\n  \(workerID.prefix(8)) [idle] CLI worker"), shown)
        let made = agent("role new", ["name": "CLI Reviewer", "line": "Reviews one PR.", "color": "pink", "body": "Read the diff.\n"])
        check("role new makes its note", model.role(named: "CLI Reviewer").map { $0.color == .pink && $0.line == "Reviews one PR." && $0.text == "Read the diff." && $0.path != nil } == true
              && (made["text"] as? String)?.hasPrefix("Made role CLI Reviewer [pink]") == true, "\(made)")
        check("one with that name again is refused", failure(agent("role new", ["name": "cli reviewer"]))?.code == "invalid")
        let badColor = failure(agent("role new", ["name": "CLI Painter", "color": "beige"]))
        check("an unknown color is refused, naming the colors", badColor?.code == "usage" && badColor?.message.contains("indigo") == true, badColor?.message ?? "-")
        check("a name with a slash is refused: it names a note", failure(agent("role new", ["name": "CLI a/b"]))?.code == "usage")
        let edited = agent("role edit", ["role": "CLI Reviewer", "name": "CLI Critic", "line": "Reviews one pull request."])
        check("role edit renames its note and changes its line, saying what changed", model.role(named: "CLI Critic")?.line == "Reviews one pull request."
              && model.role(named: "CLI Reviewer") == nil && edited["text"] as? String == "Changed role CLI Critic: name, line", "\(edited)")
        let written = "Read the diff.\n\n- Say what to fix, with the line."
        _ = agent("role edit", ["role": "CLI Critic", "body": written])
        let again = agent("role show", ["role": "CLI Critic"])
        check("role show --json's text is what role edit --body wrote: show then edit gives the role back",
              again["text"] as? String == written && again["body"] as? String == written
              && AgentCLI.human(again).hasPrefix("CLI Critic [pink]") && AgentCLI.human(again).contains(written), "\(again)")
        check("role edit with nothing to change is refused", failure(agent("role edit", ["role": "CLI Critic"]))?.code == "usage")
        check("so is a name another role has", failure(agent("role edit", ["role": "CLI Critic", "name": "Leader"]))?.code == "invalid")
        check("role show on a role that isn't there names the roles", failure(agent("role show", ["role": "CLI Reviewer"]))?.message.contains("Roles: Leader, Worker") == true)
        let would = agent("role delete", ["role": "CLI Critic"])
        check("role delete without --yes only says what it would do", would["wouldDelete"] as? String == "CLI Critic" && model.role(named: "CLI Critic") != nil)
        let deleted = agent("role delete", ["role": "CLI Critic", "yes": "true"])
        check("with --yes its note goes to the Trash", deleted["deleted"] as? String == "CLI Critic" && model.role(named: "CLI Critic") == nil, "\(deleted)")
        let names = Set(AgentCommands.all.map(\.name))
        check("hq help has each command for teams and roles", ["session new", "session edit", "role show", "role new", "role edit", "role delete"].allSatisfy(names.contains)
              && AgentCommands.all.first { $0.name == "session new" }.map { cmd in ["role", "parent", "beside", "history"].allSatisfy { p in cmd.params.contains { $0.name == p } } } == true)

        model.deleteTasks([task.id])
        let started = Set([workerID, handoff, top["id"] as? String, named["id"] as? String].compactMap { $0 })
        model.sessions.removeAll { started.contains($0.id) || [lead, other].contains($0.id) }
    }
}
