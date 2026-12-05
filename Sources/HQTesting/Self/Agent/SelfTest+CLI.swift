import Foundation
import HQKit
@testable import HQCore

extension SelfTest {
    /// The CLI as sessions use it: parsing, lists that say when they're cut, partial edits, deep reads, stale writes.
    static func cliFixChecks(_ model: AppModel) async {
        func command(_ name: String) -> AgentCommand? { AgentCommands.all.first { $0.name == name } }
        func key(_ result: JSONObject) -> String { result["id"] as? String ?? "" }
        func id(_ result: JSONObject) -> Int { TaskItem.key(key(result)) ?? -1 }
        func body(_ ref: String) -> String { model.task(TaskItem.key(ref))?.body ?? "" }

        // The parser's rules are HQKit's (CommandSpecTests); here, the tables it reads and the app's own refusals.
        runRows([
            CLIRow("an empty argument the app gets is reported as empty", "task link", ["task": " ", "item": "https://example.com/a"], .refused(starts: "<task> is empty")),
            CLIRow("a retired flag is refused", parse: "task add", ["A title", "--now"], .refused()),
            CLIRow("task add has no --type", parse: "task add", ["A title", "--type", "bug"], .refused()),
        ])
        check("a flag first runs the command; only the app's own flags open it (T-1062)",
              !AgentCLI.opensApp("--json") && !AgentCLI.opensApp("-q") && !AgentCLI.opensApp("--help")
                && AgentCLI.opensApp("-NSDocumentRevisionsDebugMode") && AgentCLI.opensApp("-ApplePersistenceIgnoreState")
                && AgentCLI.opensApp("--selftest") && AgentCLI.opensApp("--uitest"))
        check("project delete is destructive in hq help --json (T-1062)",
              command("project delete").map { AgentCLI.schema($0)["destructive"] as? Bool == true && !$0.params.contains { $0.name == "yes" } } == true)
        runRows([
            CLIRow("ls --limit under 0 is refused, not a crash (T-1062)", "ls", ["kind": "tasks", "limit": "-1"], .refused(code: "usage", has: ["--limit"])),
            CLIRow("so is --offset under 0", "ls", ["kind": "tasks", "offset": "-1"], .refused(code: "usage", has: ["--offset"])),
            CLIRow("task add --status review is refused, as task move's is", "task add", ["title": "Review me", "status": "review"],
                   .refused(code: "usage", starts: "there is no review status")),
            CLIRow("a branch isn't a link, and the refusal says where it goes", "task add", ["title": "Linked to a branch", "link": "v22-some-branch"],
                   .refused(code: "not_found", has: ["a branch or a path isn't a link"])),
        ])
        await hookOffCheck()
        let silent = AgentCommands.all.filter { $0.output.isEmpty }.map(\.name)
        check("every command's help ends with the shape of its JSON", silent.isEmpty && command("ls").map { AgentCLI.usage($0).contains("\nJSON: {") } == true,
              silent.joined(separator: ", "))

        // Lists say when they're cut, and refuse a filter that doesn't apply.
        runRows([
            CLIRow("hq status gives the build that runs", "status", [:], .reply { ($0["version"] as? String).map { !$0.isEmpty } == true && $0["startedAt"] != nil }),
            CLIRow("a cut list says so on its last line", "ls", ["kind": "tasks", "limit": "1"], .printed { cut, text in cut["nextOffset"] as? Int == 1
                && text.components(separatedBy: "\n").last?.hasPrefix("1 of \(cut["total"] as? Int ?? 0): --limit") == true }),
            CLIRow("--tag on sessions is refused", "ls", ["kind": "sessions", "tag": "hq"], .refused(code: "usage")),
            CLIRow("so is --here on tasks", "ls", ["kind": "tasks", "here": "true"], .refused(code: "usage")),
            CLIRow("task add --add-tag names --tag (T-1144)", parse: "task add", ["A title", "--add-tag", "x"], .refused(has: ["did you mean --tag?"])),
            CLIRow("and task edit --tag names --add-tag and --remove-tag", parse: "task edit", ["T-1", "--tag", "x"],
                   .refused(has: ["did you mean --add-tag or --remove-tag?"])),
        ])
        check("an unknown command names the one that does it now (T-1144)",
              AgentCLI.nearCommands(["notification", "done"]) == " (did you mean hq reminder done?)"
                && AgentCLI.nearCommands(["notify", "Ready to check"]) == " (did you mean hq ping?)" && AgentCLI.nearCommands(["frobnicate"]).isEmpty,
              AgentCLI.nearCommands(["notification", "done"]))
        // A reply from an HQ older than this hq has no text: hq prints its JSON and says so, never nothing (T-1146).
        let older: JSONObject = ["ok": true, "result": ["sessions": [JSONObject](), "total": 0]]
        let current: JSONObject = older.merging(["text": "(none)"]) { $1 }
        let printed = AgentCLI.output(AgentResult(reply: older), reply: older, json: false, quiet: false, running: "21.4 (202612041200)")
        let fresh = AgentCLI.output(AgentResult(reply: current), reply: current, json: false, quiet: false, running: nil)
        check("a reply with no text, from an older HQ, prints its JSON and says to restart HQ (T-1146)",
              printed.out == JSON.string(["sessions": [JSONObject](), "total": 0]) && printed.note?.hasPrefix("HQ 21.4 (202612041200) is older than this hq") == true
                && fresh.out == "(none)" && fresh.note == nil, "\(printed)")
        // ls files and ls artifacts take --search, as tasks do (T-1144).
        for (kind, texts) in [("files", model.files.map { ($0.title, $0.searchText) }), ("artifacts", model.artifacts.map { ($0.title, $0.searchText) })] {
            guard let title = require("a seed \(kind) title", texts.first?.0) else { continue }
            let words = title.split(separator: " ").prefix(2).map(String.init)
            let expected = texts.filter { AgentCommands.matches(words, $0.1) }.count
            runRows([
                CLIRow("ls \(kind) --search finds those with every word, case aside", "ls", ["kind": kind, "search": words.joined(separator: " ").uppercased()], .reply { reply in
                    let found = (reply[kind] as? [JSONObject] ?? []).compactMap { $0["title"] as? String }
                    return found.contains(title) && found.count == expected
                }),
                CLIRow("and none when a word is nowhere", "ls", ["kind": kind, "search": "\(words[0]) zqxv"], .reply { ($0[kind] as? [JSONObject])?.isEmpty == true }),
            ])
        }
        if let session = require("a session with a folder", model.gridSessions.first(where: { !$0.cwd.isEmpty })) {
            let root = AgentCommands.repository(of: session.cwd)
            let inRoot = { (row: JSONObject) in (row["cwd"] as? String).map { ($0 as NSString).expandingTildeInPath }.map { $0 == root || $0.hasPrefix(root + "/") } == true }
            runRows([
                CLIRow("ls sessions --here lists the sessions in this repository, this one marked", "ls", ["kind": "sessions", "here": "true", "_cwd": session.cwd], as: session.id,
                       .reply { reply in
                           let here = reply["sessions"] as? [JSONObject] ?? []
                           return here.contains { $0["id"] as? String == session.id && $0["thisSession"] as? Bool == true } && here.allSatisfy(inRoot)
                       }),
                CLIRow("and none from a folder no session runs in", "ls", ["kind": "sessions", "here": "true", "_cwd": "/tmp/hq-nowhere-\(UUID().uuidString.prefix(6))"],
                       .reply { ($0["sessions"] as? [JSONObject])?.isEmpty == true }),
                CLIRow("session show takes the start of an id", "session show", ["session": String(session.id.prefix(8))], .reply { $0["id"] as? String == session.id && $0["cwd"] != nil }),
                CLIRow("but not a start too short to be sure", "session show", ["session": String(session.id.prefix(3))], .refused(code: "not_found")),
                CLIRow("nor in ctx --session (T-1062)", "ctx", ["session": String(session.id.prefix(3))], .refused(code: "not_found")),
                CLIRow("nor as a link", "task add", ["title": "Linked to a short id", "link": String(session.id.prefix(3))], .refused(code: "not_found")),
            ], look: { root })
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
        let quiet = (agentText("task show", ["task": key(linked)]).keys, agentText("ls", ["kind": "tasks", "parent": key(story)]).keys)
        check("-q prints the key alone", quiet.0 == [key(linked)] && quiet.1 == [key(child), key(other)], "\(quiet)")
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
        if let old = require("a note last changed before now", model.files.min { $0.modified < $1.modified }), old.modified < .now.addingTimeInterval(-60) {
            let asked = Date.now.addingTimeInterval(-1)
            let written = agent("file write", ["file": old.name, "append": "true", "body": "One more line."])
            check("file write answers with the note as written, not as it was (T-1062)",
                  (written["modified"] as? String).flatMap { try? Date($0, strategy: .iso8601) }.map { $0 >= asked } == true, "\(written)")
        }

        // task show: names, not paths; its reminders; several at once; deep, brief, body.
        agent("task link", ["task": key(story), "item": "2026-11-08 - CLI dated plan"])
        let reminder = model.remind("Look at the CLI story again", at: .now.addingTimeInterval(3600), links: [ModalRoute.task(id(story)).selectionKey])
        let text = agentText("task show", ["task": key(story)]).text
        check("task show prints a note by the name file show takes, and no vault path", text.contains("file: 2026-11-08 - CLI dated plan")
              && !text.contains("hq/tasks/") && !text.contains("hq/files/"), text)
        check("and the reminders that link the task", text.contains("Reminder: \(reminder.id.uuidString.prefix(8)) [later] Look at the CLI story again"), text)
        model.removeNotice(reminder.id)
        if let childID = TaskItem.key(key(child)) { model.changeTask(childID, "Edit Task") { $0.body = "Child detail." } }
        if let otherID = TaskItem.key(key(other)) {
            model.changeTask(otherID, "Edit Task") { $0.body = "Done detail." }
            model.setStatus(otherID, .done)
        }
        runRows([
            CLIRow("task show --deep gives each open subtask's description, not a done one's", "task show", ["task": key(story), "deep": "true"], .reply {
                let deep = $0["subtasks"] as? [JSONObject] ?? []
                return deep.first?["body"] as? String == "Child detail." && deep.dropFirst().first?["body"] == nil
            }),
            CLIRow("--deep prints it under the subtask's line", "task show", ["task": key(story), "deep": "true"], .text { $0.contains("\n      Child detail.") }),
            CLIRow("--brief leaves the description out", "task show", ["task": key(story), "brief": "true"], .reply { $0["body"] == nil && $0["subtasks"] != nil }),
            CLIRow("--body prints the description only", "task show", ["task": key(story), "body": "true"], .text { $0 == "The goal." }),
            CLIRow("task show takes several tasks", "task show", ["task": "\(key(story)),\(key(child))"],
                   .printed { ($0["shown"] as? [JSONObject])?.count == 2 && $1.contains("\n-----\n") }),
        ])

        // Partial edits: a box, a section, an exact text.
        let checklist = "The goal.\n\n## Done when\n- [x] One\n- [ ] At most 3 attempts\n- [ ] At most 3 retries\n- [ ] Canary green\n\n## Status\nStarted."
        agent("task edit", ["task": key(story), "body": checklist])
        let storyKey = key(story)
        let onStory = { (args: [String: String]) in args.merging(["task": storyKey]) { mine, _ in mine } }
        runRows([
            CLIRow("task tick ticks the one item that starts so, and says how many are", "task tick", onStory(["item": "canary"]),
                   .text { $0.hasSuffix("ticked “Canary green”: 2 of 4 ticked") }, holds: { body(storyKey).contains("- [x] Canary green") }),
            CLIRow("an item two start is refused, naming them", "task tick", onStory(["item": "At most 3"]), .refused(code: "usage")),
            CLIRow("an item none starts is not found", "task tick", onStory(["item": "Nothing like it"]), .refused(code: "not_found")),
            CLIRow("a ticked one says so", "task tick", onStory(["item": "- [ ] Canary green"]), .reply { ($0["text"] as? String)?.contains("already ticked") == true }),
            CLIRow("--untick clears it", "task tick", onStory(["item": "One", "untick": "true"]), .reply { ($0["text"] as? String)?.hasSuffix("1 of 4 ticked") == true }),
        ])
        agent("task edit", onStory(["section": "Status", "body": "## Status\nMerged; watching the canary."]))
        let sectioned = checklist.replacingOccurrences(of: "- [x] One", with: "- [ ] One").replacingOccurrences(of: "- [ ] Canary", with: "- [x] Canary")
            .replacingOccurrences(of: "Started.", with: "Merged; watching the canary.") + "\n\n## Decisions\n- A budget per upload."
        runRows([
            CLIRow("task edit --section replaces one section and adds a missing one at the end", "task edit", onStory(["section": "Decisions", "body": "- A budget per upload."]),
                   .done, holds: { body(storyKey) == sectioned }),
            CLIRow("task edit --replace changes the one text, and says what changed", "task edit", onStory(["replace": "The goal.", "with": "The goal, in one line."]),
                   .fields(["note": "Changed: description"]), holds: { body(storyKey).hasPrefix("The goal, in one line.\n") }),
            CLIRow("a text found twice is refused", "task edit", onStory(["replace": "At most 3", "with": "x"]), .refused(code: "usage")),
            CLIRow("a text not there is not found", "task edit", onStory(["replace": "absent words", "with": "x"]), .refused(code: "not_found")),
            CLIRow("--with alone is refused", "task edit", onStory(["with": "x"]), .refused(code: "usage")),
        ], look: { body(storyKey) })
        // An empty --body is refused, naming the section; --clear empties on purpose (T-817).
        let kept = body(storyKey)
        check("so is its heading alone, and an empty whole --body", failure(agent("task edit", onStory(["section": "Status", "body": "## Status"])))?.code == "usage"
              && failure(agent("task edit", onStory(["body": " \n"])))?.code == "usage" && body(storyKey) == kept)
        runRows([
            CLIRow("an empty --section body is refused, naming the section (T-817)", "task edit", onStory(["section": "Status", "body": "\n"]),
                   .refused(code: "usage", has: ["“Status” is empty"]), holds: { body(storyKey) == kept }),
            CLIRow("--section --clear takes the section out, its heading too", "task edit", onStory(["section": "Decisions", "clear": "true"]),
                   .done, holds: { body(storyKey) == kept.replacingOccurrences(of: "\n\n## Decisions\n- A budget per upload.", with: "") }),
            CLIRow("--clear on a section that isn't there is not found", "task edit", onStory(["section": "Decisions", "clear": "true"]), .refused(code: "not_found")),
            CLIRow("file write refuses an empty section too", "file write", ["file": "CLI dated plan", "section": "Next steps", "body": ""], .refused(code: "usage")),
            CLIRow("an edit that changes nothing says so", "task edit", onStory(["project": "Registry"]), .unchanged),
            CLIRow("task edit --parent says the parent changed (T-506)", "task edit", ["task": key(other), "parent": key(child)],
                   .reply { ($0["note"] as? String ?? "").hasPrefix("Changed: parent \(storyKey) → \(key(child))") }),
            CLIRow("and back", "task edit", ["task": key(other), "parent": storyKey], .reply { ($0["note"] as? String ?? "").hasPrefix("Changed: parent \(key(child)) → \(storyKey)") }),
        ], look: { body(storyKey) })
        agent("task edit", onStory(["body": kept]))

        // task move places a task in its list, as a drag does (T-908).
        let kids = { model.taskTree.children(of: TaskItem.key(key(story)) ?? 0).map { "T-\($0)" } }
        let logged = (agent("task history", ["task": key(other)])["edits"] as? [JSONObject])?.count ?? 0
        let placed = agent("task add", ["title": "CLI placed"])
        runRows([
            CLIRow("task move --first puts it first among its siblings", "task move", ["task": key(other), "first": "true"], .done, holds: { kids() == [key(other), key(child)] }),
            CLIRow("in one history entry", "task history", ["task": key(other)], .reply {
                let edits = $0["edits"] as? [JSONObject] ?? []
                return edits.count == logged + 1 && edits.first?["command"] as? String == "task move"
            }),
            CLIRow("and task undo puts it back", "task undo", ["task": key(other), "yes": "true"], .done, holds: { kids() == [key(child), key(other)] }),
            CLIRow("--before T-m puts it just above", "task move", ["task": key(other), "before": key(child)], .done, holds: { kids() == [key(other), key(child)] }),
            CLIRow("--last puts it last", "task move", ["task": key(other), "last": "true"], .done, holds: { kids() == [key(child), key(other)] }),
            CLIRow("--after T-m in another list takes it there, with a status too", "task move", ["task": key(placed), "after": key(child), "status": "backlog"],
                   .fields(["status": "backlog"]), holds: { kids() == [key(child), key(placed), key(other)] }),
            CLIRow("a move with neither a status nor a place is refused", "task move", ["task": key(placed)], .refused(code: "usage")),
            CLIRow("so are two places", "task move", ["task": key(placed), "first": "true", "after": key(child)], .refused(code: "usage")),
            CLIRow("and a place in its own subtasks", "task move", ["task": key(story), "before": key(child)], .refused(code: "usage"),
                   holds: { model.taskTree.parent(of: TaskItem.key(key(story)) ?? 0) == nil }),
        ], look: { "\(kids())" })
        if let id = TaskItem.key(key(placed)) { model.deleteTasks([id], tell: false) }

        // The backlog is a status (v16, T-471): task move takes it at any level, and the flags it replaced still run.
        let later = agent("task add", ["title": "CLI later", "status": "backlog"])
        let brought = agent("task move", ["task": key(later), "status": "todo"])
        check("task move todo takes a backlog task out of the backlog, in its place", brought["status"] as? String == "todo" && brought["list"] == nil, "\(brought)")
        let step = agent("task add", ["title": "CLI later step", "parent": key(later)])
        check("task move backlog works on a subtask", agent("task move", ["task": key(step), "status": "backlog"])["status"] as? String == "backlog")
        check("an unknown status names the four", failure(agent("task move", ["task": key(later), "status": "inbox"]))?.message.contains("backlog, todo, doing, done") == true)
        let told = agent("ping", ["text": "CLI story ready", "task": key(story)])
        let set = agent("remind", ["text": "CLI story again", "at": "in 2h", "task": key(story)])
        check("ping and remind take --task", (told["links"] as? [JSONObject])?.first?["id"] as? String == key(story)
              && (set["links"] as? [JSONObject])?.first?["id"] as? String == key(story), "\(told) \(set)")
        for row in [told, set] { if let rowID = (row["id"] as? String).flatMap({ UUID(uuidString: $0) }) { model.removeNotice(rowID) } }
        // A deleted task's key isn't given to the next new one, though nothing names it any more (T-516).
        if let gone = require("a task titled Key that goes", model.addTask(status: .todo, title: "Key that goes")) {
            model.deleteTasks([gone.id])
            let next = model.addTask(status: .todo, title: "Key after it")
            check("a deleted task's key isn't given again", (next?.id ?? 0) > gone.id, "T-\(gone.id) then T-\(next?.id ?? 0)")
            if let next { model.deleteTasks([next.id]) }
        }
        // A ping is the session's state (T-893): its card says Pinged until the user looks or answers; a second one replaces it,
        // and says so.
        let speaker = "cli-speaker-session"
        model.put(SessionItem(id: speaker, customName: "CLI speaker", live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: "/tmp", repo: "cli", branch: "main",
                              started: .now, order: model.nextGridOrder))
        @discardableResult func said(_ command: String, _ args: [String: String]) -> JSONObject {
            agentReply(command, args.merging(["_session": speaker]) { a, _ in a })
        }
        func prompt(_ text: String) -> HookEvent {
            var event = HookEvent(name: "UserPromptSubmit", sessionID: speaker)
            event.prompt = text
            return event
        }
        let unpinged = model.session(speaker).map(SessionFace.Shown.init)
        let first = said("ping", ["text": "Retry budget ready to check"])
        check("a ping changes what its face shows, so a PR row draws the badge (T-1064)", model.session(speaker).map(SessionFace.Shown.init) != unpinged)
        check("a ping is on its session: Pinged on its card, its words in its tooltip", model.session(speaker)?.stateWords == "Pinged"
              && model.session(speaker)?.waitReason == "Pinged: Retry budget ready to check" && model.session(speaker)?.waitsOnUser == true,
              "\(String(describing: model.session(speaker)?.stateWords))")
        let second = said("ping", ["text": "Retry budget merged: restart HQ"])
        check("a second ping says it replaced the first; the first doesn't",
              (first["warnings"] as? [String] ?? []).isEmpty && model.session(speaker)?.ping?.text == "Retry budget merged: restart HQ"
              && (second["warnings"] as? [String])?.first?.hasPrefix("replaced your unread ping “Retry budget ready to check”") == true,
              "\(second["warnings"] ?? "none")")
        check("hq notify is gone", said("notify", ["text": "Step 2 done"])["error"] != nil)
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
        let needless = agentReply("task edit", ["task": key(mine), "add-tag": "cli", "not-mine": "true", "_session": session])
        check("a needless --not-mine is said as done, not as a failure (T-510), and the command runs", (needless["warnings"] as? [String])?.first == "done: \(key(mine)) is yours already, so --not-mine wasn't needed"
              && model.task(id(mine))?.tags.contains("cli") == true, "\(needless["warnings"] ?? "none")")
        runRows([
            CLIRow("an argument HQ doesn't take is refused, naming a restart: a newer hq on an older HQ (T-1076)", "task show", ["task": key(mine), "fresh": "true"],
                   .refused(code: "app_outdated", has: ["--fresh", "restart HQ"])),
            CLIRow("so is a command it doesn't have", "task fly", [:], .refused(code: "app_outdated", has: ["\"task fly\"", "restart HQ"])),
            CLIRow("--yes is taken by a destructive command only", "task show", ["task": key(mine), "yes": "true"], .refused(code: "app_outdated")),
        ])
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

        runRows([
            CLIRow("session link links this session", "session link", ["url": pr], .fields(["links": [pr]]), holds: { model.session(lead)?.links == [pr] }),
            CLIRow("linking twice changes nothing and says so", "session link", ["url": pr], .unchanged, holds: { model.session(lead)?.links == [pr] }),
            CLIRow("--session links one it started", "session link", ["url": pr, "session": String(worker.prefix(8))], .fields(["id": worker]),
                   holds: { model.session(worker)?.links == [pr] }),
        ], as: lead)
        let theirs = failure(agent("session link", ["url": pr, "session": other, "_session": lead]))
        let alien = failure(agent("session unlink", ["url": pr, "session": other, "_session": lead]))
        check("a session that isn't under this one is refused, naming where it is", theirs?.code == "not_mine" && alien?.code == "not_mine"
              && theirs?.message.contains("isn't under this session") == true && model.session(other)?.links.isEmpty == true, "\(String(describing: theirs))")
        runRows([
            CLIRow("outside a session, without --session, it says to run it from one", "session link", ["url": pr], .refused(code: "usage")),
            CLIRow("session unlink takes it off", "session unlink", ["url": pr, "session": worker], as: lead, .reply { $0["links"] == nil },
                   holds: { model.session(worker)?.links.isEmpty == true }),
            CLIRow("unlinking one that isn't linked is refused, not silent", "session unlink", ["url": pr, "session": worker], as: lead,
                   .refused(code: "not_found", has: ["isn't linked to \(pr)"])),
            CLIRow("without --session it is this session's", "session unlink", ["url": pr], as: lead, .done, holds: { model.session(lead)?.links.isEmpty == true }),
        ])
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
        let lead = "c11ea100-0000-4000-8000-000000000001", other = "c11ea200-0000-4000-8000-000000000002"
        let folder = NSTemporaryDirectory()
        model.put(SessionItem(id: lead, customName: "CLI lead", live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: folder, repo: "cli", branch: "main",
                              started: .now, tty: "/dev/ttys077", order: model.nextGridOrder, role: "Leader"))
        model.put(SessionItem(id: other, customName: "CLI other lead", live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: "/tmp", repo: "cli", branch: "other",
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
        check("--beside with --parent, or outside a session, is refused", both?.code == "usage" && alone?.code == "usage", "\(String(describing: both)) \(String(describing: alone))")
        runRows([
            CLIRow("an unknown role is refused, naming the roles", "session new", ["name": "CLI no role", "role": "Pilot"], .refused(code: "not_found", has: ["Roles: Leader, Worker"])),
            CLIRow("an unknown session is refused, naming the open ones, the latest first", "session new", ["name": "CLI no parent", "parent": "nobody-at-all"],
                   .refused(code: "not_found", has: ["Open sessions: ", "CLI worker"])),
        ], as: lead)
        let refused = model.sessions.filter { ["CLI both", "CLI alone", "CLI no role", "CLI no parent"].contains($0.name) }
        check("and a refused one starts nothing", refused.isEmpty, "\(refused.map(\.name))")

        // session edit --parent: Move Under, Make Root, never under its own team.
        let handoff = beside["id"] as? String ?? ""
        let loop = failure(agent("session edit", ["session": lead, "parent": handoff]))
        let itself = failure(agent("session edit", ["session": lead, "parent": lead]))
        check("never under a session of its own team, nor itself", loop?.code == "invalid" && loop?.message.contains("its own team") == true
              && itself?.code == "invalid" && model.session(lead)?.parent == nil, "\(String(describing: loop)) \(String(describing: itself))")
        runRows([
            CLIRow("session edit --parent moves it under another", "session edit", ["session": handoff, "parent": String(workerID.prefix(8))],
                   .fields(["note": "Moved under “CLI worker”"]), holds: { model.session(handoff)?.parent == workerID }),
            CLIRow("without --parent it says what to change", "session edit", ["session": handoff], .refused(code: "usage")),
            CLIRow("--parent none makes it a root", "session edit", ["session": handoff, "parent": "none"], .done, holds: { model.session(handoff)?.parent == nil }),
            CLIRow("a move that changes nothing says so", "session edit", ["session": handoff, "parent": "none"], .unchanged),
        ])
        agent("session edit", ["session": handoff, "parent": lead])

        // session edit --name (T-905): at a running session's prompt, /rename typed and the name shown; its transcript's
        // /rename keeps it; one that waits on the user gets no keys; an ended one is renamed in HQ only.
        log = model.ghosttyLog.count
        let renamed = agent("session edit", ["session": lead, "name": "CLI lead renamed"])
        check("session edit --name types /rename at a running session's prompt, and HQ shows the name",
              model.ghosttyLog.count == log + 1 && model.ghosttyLog.last == "clear the input, then type /rename CLI lead renamed in /dev/ttys077"
              && model.session(lead)?.name == "CLI lead renamed" && (renamed["note"] as? String)?.hasPrefix("Renamed: /rename typed") == true,
              "\(renamed) \(model.ghosttyLog.last ?? "-")")
        model.edit(session: lead) { _ = AppModel.applyRename("CLI lead renamed", to: &$0) }
        check("its transcript's /rename keeps the name", model.session(lead)?.name == "CLI lead renamed", model.session(lead)?.name ?? "-")
        model.edit(session: lead) { $0.status = SessionStatus(state: .waiting(.question), since: .now) }
        log = model.ghosttyLog.count
        let asking = agent("session edit", ["session": lead, "name": "CLI lead asks"])
        check("one away from its prompt shows the name at once, no keys typed, /rename queued (T-1062)",
              model.ghosttyLog.count == log && model.session(lead)?.name == "CLI lead asks"
                && (asking["note"] as? String)?.hasPrefix("Renamed in HQ: /rename waits for its next prompt") == true, "\(asking)")
        hook("Stop", lead)
        check("and /rename is typed when it reaches its prompt", model.ghosttyLog.count == log + 1
              && model.ghosttyLog.last == "clear the input, then type /rename CLI lead asks in /dev/ttys077" && model.runtime.queuedRenames[lead] == nil,
              model.ghosttyLog.last ?? "-")
        model.edit(session: lead) { _ = AppModel.applyRename("CLI lead asks", to: &$0) }
        log = model.ghosttyLog.count
        model.edit(session: lead) { $0.status = SessionStatus(state: .idle, since: .now) }
        model.edit(session: other) { $0.status = SessionStatus(state: .ended, since: .now) }
        let ended = agent("session edit", ["session": other, "name": "CLI other renamed"])
        check("an ended session is renamed in HQ at once, nothing typed", model.session(other)?.name == "CLI other renamed"
              && model.ghosttyLog.count == log && ended["note"] as? String == "Renamed in HQ", "\(ended)")
        _ = agent("session edit", ["session": other, "name": "CLI other lead"])
        model.edit(session: other) { $0.status = SessionStatus(state: .idle, since: .now) }
        _ = agent("session edit", ["session": lead, "name": "CLI lead"])
        model.edit(session: lead) { _ = AppModel.applyRename("CLI lead", to: &$0) }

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

        // ls sessions --tree.
        let treeReply = agentReply("ls", ["kind": "sessions", "tree": "true"])
        let tree = treeReply["result"] as? JSONObject ?? [:]
        let rows = (tree["sessions"] as? [JSONObject] ?? []).map { ($0["id"] as? String ?? "", $0["depth"] as? Int ?? -1) }
        let at = rows.firstIndex { $0.0 == lead }
        check("ls sessions --tree lists each team under its top session, with depths", at.map { rows.indices.contains($0 + 1) && rows[$0 + 1] == (workerID, 1) && rows[$0].1 == 0 } == true
              && (treeReply["text"] as? String ?? "").contains("\n  \(workerID.prefix(8)) [Idle] CLI worker · Worker"), "\(rows.suffix(6))")
        // ls roles; role show, new, edit, delete.
        runRows([
            CLIRow("--tree is for sessions only", "ls", ["kind": "tasks", "tree": "true"], .refused(code: "usage")),
            CLIRow("ls roles lists them, shipped ones first, with how many open sessions have each", "ls", ["kind": "roles"], .printed {
                ($0["roles"] as? [JSONObject])?.prefix(2).compactMap { $0["name"] as? String } == ["Leader", "Worker"]
                    && $1.hasPrefix("Leader [indigo] Leads a story and keeps its task tree small and current. Never writes the code. · opus xhigh · ships with HQ · ")
            }),
            CLIRow("role show prints its line, its text and who uses it", "role show", ["role": "worker"], .text {
                $0.hasPrefix("Worker [brown] · opus high · ships with HQ · ") && $0.contains(RoleItem.workerText)
                    && $0.contains("\n\nUsed by:\n") && $0.contains("\n  \(workerID.prefix(8)) [idle] CLI worker")
            }),
            CLIRow("role new makes its note", "role new", ["name": "CLI Reviewer", "line": "Reviews one PR.", "color": "pink", "body": "Read the diff.\n"],
                   .reply { ($0["text"] as? String)?.hasPrefix("Made role CLI Reviewer [pink]") == true },
                   holds: { model.role(named: "CLI Reviewer").map { $0.color == .pink && $0.line == "Reviews one PR." && $0.text == "Read the diff." && $0.path != nil } == true }),
            CLIRow("one with that name again is refused", "role new", ["name": "cli reviewer"], .refused(code: "invalid")),
            CLIRow("an unknown color is refused, naming the colors", "role new", ["name": "CLI Painter", "color": "beige"], .refused(code: "usage", has: ["indigo"])),
            CLIRow("a name with a slash is refused: it names a note", "role new", ["name": "CLI a/b"], .refused(code: "usage")),
            CLIRow("role edit renames its note and changes its line, saying what changed", "role edit", ["role": "CLI Reviewer", "name": "CLI Critic", "line": "Reviews one pull request."],
                   .fields(["text": "Changed role CLI Critic: name, line"]),
                   holds: { model.role(named: "CLI Critic")?.line == "Reviews one pull request." && model.role(named: "CLI Reviewer") == nil }),
        ])
        let written = "Read the diff.\n\n- Say what to fix, with the line."
        _ = agent("role edit", ["role": "CLI Critic", "body": written])
        runRows([
            CLIRow("role show --json's text is what role edit --body wrote: show then edit gives the role back", "role show", ["role": "CLI Critic"], .printed {
                $0["text"] as? String == written && $0["body"] as? String == written
                    && $1.hasPrefix("CLI Critic [pink]") && $1.contains(written)
            }),
            CLIRow("role edit with nothing to change is refused", "role edit", ["role": "CLI Critic"], .refused(code: "usage")),
            CLIRow("so is a name another role has", "role edit", ["role": "CLI Critic", "name": "Leader"], .refused(code: "invalid")),
            CLIRow("role show on a role that isn't there names the roles", "role show", ["role": "CLI Reviewer"], .refused(has: ["Roles: Leader, Worker"])),
            CLIRow("role delete without --yes only says what it would do", "role delete", ["role": "CLI Critic"], .fields(["wouldDelete": "CLI Critic"]),
                   holds: { model.role(named: "CLI Critic") != nil }),
            CLIRow("with --yes its note goes to the Trash", "role delete", ["role": "CLI Critic", "yes": "true"], .fields(["deleted": "CLI Critic"]),
                   holds: { model.role(named: "CLI Critic") == nil }),
        ])
        let names = Set(AgentCommands.all.map(\.name))
        check("hq help has each command for teams and roles", ["session new", "session edit", "role show", "role new", "role edit", "role delete"].allSatisfy(names.contains)
              && AgentCommands.all.first { $0.name == "session new" }.map { cmd in ["role", "parent", "beside", "history"].allSatisfy { p in cmd.params.contains { $0.name == p } } } == true)

        model.deleteTasks([task.id])
        let started = Set([workerID, handoff, top["id"] as? String, named["id"] as? String].compactMap { $0 })
        model.sessions.removeAll { started.contains($0.id) || [lead, other].contains($0.id) }
    }

    /// `hq hook` with no HQ listening exits 0 at once, its event spooled for the next launch, and starts nothing (T-1062).
    static func hookOffCheck() async {
        let store = "/tmp/HQ-hookoff-\(UUID().uuidString.prefix(8))"
        try? FileManager.default.createDirectory(atPath: store + ".d", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: store + ".d") }
        let started = Date.now
        let status = await Task.detached { () -> Int32? in
            let process = Process()
            process.executableURL = AgentBinary.url
            process.arguments = ["hook"]
            process.environment = ["APP_STORE": store, "HOME": NSHomeDirectory()]
            let input = Pipe()
            process.standardInput = input
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            input.fileHandleForWriting.write(Data(#"{"hook_event_name":"Stop","session_id":"0ff0ff00-0000-4000-8000-000000000001","cwd":"/tmp"}"#.utf8))
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
            return process.terminationStatus
        }.value
        let took = Date.now.timeIntervalSince(started)
        let spooled = (try? String(contentsOfFile: store + ".d/" + HookSpool.fileName, encoding: .utf8)) ?? ""
        check("hq hook with HQ off exits 0 within 2 s and spools its event", status == 0 && took < 2 && spooled.contains("0ff0ff00"),
              "exit \(status.map(String.init) ?? "none"), \(String(format: "%.1f", took)) s, spooled \(spooled.count) bytes")
        check("and its socket stays unbound: no HQ started", !FileManager.default.fileExists(atPath: store + ".sock"))
    }
}
