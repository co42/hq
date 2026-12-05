import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: CLI rows

    /// Tasks through hq: add, edit, move, link, block, show and --parent; artifact add and project edit.
    static func cliRowChecks(_ model: AppModel) {
        guard let task = require("a task for the CLI's rows", model.addTask(status: .todo, title: "CLI rows")) else { return }
        let untyped = agent("task add", ["title": "No type yet", "status": "backlog"])
        check("a task has no type", untyped["type"] == nil && untyped["id"] != nil, "\(untyped)")
        if let key = require("the untyped task's key", untyped["id"] as? String), let id = require("its id", TaskItem.key(key)) {
            agent("task edit", ["task": key, "title": "Typed now #infra #bug"])
            check("task edit --title applies its #words; #bug is a tag (T-220)", model.task(id)?.tags == ["infra", "bug"]
                  && model.task(id)?.title == "Typed now", "\(String(describing: model.task(id)))")
            let sub = agent("task add", ["title": "Its first part", "parent": key])
            let moved = agent("task move", ["task": key, "status": "doing"])
            check("a backlog task turned doing is doing, in its place", model.task(id)?.status == .doing)
            check("task move doing names the subtasks still todo", (moved["next"] as? String)?.contains("\(sub["id"] as? String ?? "?") Its first part") == true,
                  "\(moved["next"] ?? "none")")
            if let artifact = require("an artifact", model.artifacts.first) {
                agent("task link", ["task": key, "item": artifact.id.absoluteString])
                check("task link with an artifact's URL links the artifact", model.outputs(ofTask: id).contains(.artifact(artifact.id))
                      && model.task(id)?.links.isEmpty == true)
            }
            let unknown = URL(string: "https://claude.ai/artifact/selftest-unknown")!
            agent("task link", ["task": key, "item": unknown.absoluteString + "?sk=share"])
            check("task link with an artifact HQ doesn't know records it as an artifact (T-1029)",
                  model.artifacts.contains { $0.id == unknown && $0.tasks == [id] } && model.outputs(ofTask: id).contains(.artifact(unknown))
                  && model.task(id)?.links.isEmpty == true, "\(model.task(id)?.links ?? [])")
            model.artifacts.removeAll { $0.id == unknown }
            let doing = agent("task add", ["title": "Start now #doing"])
            check("#doing in a new task's title makes it doing; a task has no list", doing["list"] == nil && doing["status"] as? String == "doing", "\(doing)")
            // A subtask turning doing takes its backlog story to todo (T-471).
            let later = agent("task add", ["title": "A story for later", "status": "backlog"])
            if let story = require("the later story's key", (later["id"] as? String).flatMap(TaskItem.key)) {
                let step = agent("task add", ["title": "Its first step", "parent": "T-\(story)"])
                agent("task move", ["task": step["id"] as? String ?? "", "status": "doing"])
                check("a subtask turning doing takes its backlog story to todo", model.task(story)?.status == .todo, "\(String(describing: model.task(story)?.status))")
                model.deleteTasks([story])
            }
            if let other = (doing["id"] as? String).flatMap(TaskItem.key) { model.deleteTasks([other]) }
            model.deleteTasks([id])
        }
        // Links between tasks, one way.
        guard let other = model.addTask(status: .todo, title: "Linked") else { return check("a task to link", false) }
        let linked = agent("task link", ["task": task.key, "item": other.key])
        check("task link T-a T-b shows T-b under T-a, not T-a under T-b",
              (linked["related"] as? [String]) == [other.key] && model.outputs(ofTask: task.id).contains(.task(other.id))
                && !model.outputs(ofTask: other.id).contains(.task(task.id)) && model.tasksWithOutputs.contains(task.id), "\(linked)")
        check("a task can't link to itself", (agent("task link", ["task": task.key, "item": task.key])["error"] as? JSONObject) != nil)
        model.link(.task(task.id), to: other.id)
        model.unlink(.task(other.id), from: task.id)
        check("Unlink removes the link from that task only",
              !model.outputs(ofTask: task.id).contains(.task(other.id)) && model.outputs(ofTask: other.id).contains(.task(task.id)))
        model.unlink(.task(task.id), from: other.id)
        // Blocked, blocked by and after: in the note, through hq, read back as written.
        let blocked = agent("task block", ["task": other.key, "reason": "Waiting on a decision"])
        _ = agent("task link", ["task": task.key, "blocked-by": other.key])
        let afterLinked = agent("task link", ["task": other.key, "after": task.key])
        check("a link that would go in a circle is refused", failure(afterLinked) != nil, "\(afterLinked)")
        model.flushNoteWrites()
        let note = model.task(task.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
        let blockedNote = model.task(other.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
        check("Blocked and blocked by go to the notes' front matter", (blocked["blocked"] as? Bool) == true
              && blockedNote.contains("blocked: true") && blockedNote.contains("blocked_reason: Waiting on a decision")
              && note.contains("blocked_by: [\(other.key)]"), note + blockedNote)
        if let path = require("the task's note", model.task(task.id)?.path), let read = require("the task read back", Vault.task(at: URL(fileURLWithPath: path), modified: .now)),
           let path2 = require("the other task's note", model.task(other.id)?.path), let read2 = require("the other task read back", Vault.task(at: URL(fileURLWithPath: path2), modified: .now)) {
            check("the notes read back as written", read.blockedBy == [other.id] && read2.blocked && read2.blockedReason == "Waiting on a decision")
        }
        check("a task blocked by a Blocked one is held, and says so", model.taskFlow.state(task.id) == .blockedBy
              && model.flowText(task.id) == "blocked by \(other.key)" && model.flowText(other.id) == "Blocked: Waiting on a decision")
        // A reason takes no line break (T-780): one typed or sent through hq folds to a space.
        model.setBlockedReason(other.id, "Waiting on\na decision")
        let edited = model.task(other.id)?.blockedReason
        _ = agent("task block", ["task": other.key, "reason": "Waiting on\r\na decision"])
        check("a Block reason with a line break keeps one line, edited or through hq (T-780)",
              edited == "Waiting on a decision" && model.task(other.id)?.blockedReason == "Waiting on a decision",
              "\(edited ?? "none") / \(model.task(other.id)?.blockedReason ?? "none")")
        model.setStatus(other.id, .done)
        check("done lets both go: Blocked clears, the link holds nothing", model.task(other.id)?.blocked == false && model.taskFlow.state(task.id) != .blockedBy)
        _ = agent("task unlink", ["task": task.key, "blocked-by": other.key])
        check("task unlink --blocked-by takes the link off", model.task(task.id)?.blockedBy.isEmpty == true)
        model.setStatus(other.id, .todo)
        let imported = agent("artifact add", ["url": "https://claude.ai/artifact/AbC123?sk=secret", "title": "Bench", "date": "2026-11-03", "task": task.key])
        agent("artifact add", ["url": "https://claude.ai/artifact/AbC123", "title": "Bench speed"])
        let artifacts = model.artifacts.filter { $0.id.absoluteString == "https://claude.ai/artifact/AbC123" }
        check("artifact add imports an artifact once, without its share key, with its date and task",
              imported["url"] as? String == "https://claude.ai/artifact/AbC123" && artifacts.count == 1 && artifacts.first?.title == "Bench speed"
                && artifacts.first?.tasks == [task.id] && artifacts.first.map { NoteDate.day($0.published) } == "2026-11-03", "\(imported)")
        // Projects: a folder and repositories, where sessions on their tasks and PRs start.
        let folder = FileManager.default.temporaryDirectory.path
        let projectLinked = agent("project edit", ["project": "Registry", "folder": folder, "repo": "https://github.com/acme/registry.git, acme/image-sync"])
        check("project edit sets a project's folder and repositories", projectLinked["folder"] as? String == (folder as NSString).abbreviatingWithTildeInPath
              && (projectLinked["repos"] as? [String]) == ["acme/registry", "acme/image-sync"], "\(projectLinked)")
        check("ls projects lists it", ((agent("ls", ["kind": "projects"])["projects"] as? [JSONObject]) ?? []).contains { $0["name"] as? String == "Registry" })
        model.setProject(task.id, "Registry")
        if let sub = require("a task titled Part", model.addSubtask(to: task.id, title: "Part")) {
            model.beginStart(task: sub.id)
            check("Start Session on a subtask starts in its parent's project's folder",
                  model.startDraft?.folder == (folder as NSString).abbreviatingWithTildeInPath || model.startDraft?.folder == folder, model.startDraft?.folder ?? "-")
            model.closeModal()
            model.deleteTasks([sub.id])
        }
        check("a PR's repository finds its project", model.project(ofRepo: "Acme/image-sync") == "Registry")
        model.setLinks("Registry", folder: .some(nil), repos: [])
        // task show: the tasks it's part of, its subtasks and what's linked, in JSON and as text.
        if let middle = require("a task titled Middle", model.addSubtask(to: task.id, title: "Middle")), let leaf = require("a task titled Leaf", model.addSubtask(to: middle.id, title: "Leaf")) {
            model.link(task: middle.id, url: URL(string: "https://github.com/acme/registry/pull/9")!)
            let shown = agent("task show", ["task": middle.key])
            let parents = (shown["parents"] as? [JSONObject])?.compactMap { $0["id"] as? String }
            let subtasks = (shown["subtasks"] as? [JSONObject])?.compactMap { $0["id"] as? String }
            let linked = (shown["linked"] as? [JSONObject])?.compactMap { $0["url"] as? String }
            check("task show carries its parents, subtasks and links", parents == [task.key] && subtasks == [leaf.key]
                  && linked == ["https://github.com/acme/registry/pull/9"], "\(shown)")
            let text = agentText("task show", ["task": middle.key]).text
            check("and prints them", text.contains("\nPart of: \(task.key) [") && text.contains("Subtasks (") && text.contains("\n  \(leaf.key) [")
                  && text.contains("Linked:\n  ") && text.contains("pull/9"), text)
            model.deleteTasks([middle.id])
        }
        // --parent moves a task under another, or out to the top.
        if let child = require("a task titled Child", model.addTask(status: .todo, title: "Child")) {
            let moved = agent("task edit", ["task": child.key, "parent": task.key])
            check("task edit --parent makes it the last subtask", model.taskTree.parent(of: child.id) == task.id && model.taskTree.children(of: task.id).last == child.id,
                  "\(moved)")
            let refused = agent("task edit", ["task": task.key, "parent": child.key])
            check("and refuses a parent inside its own subtree", refused["error"] != nil && model.taskTree.parent(of: task.id) == nil, "\(refused)")
            _ = agent("task edit", ["task": child.key, "parent": "none"])
            check("--parent none makes it top level", model.taskTree.parent(of: child.id) == nil)
            model.deleteTasks([child.id])
        }
        model.deleteTasks([task.id, other.id])
    }
}
