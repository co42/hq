import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Links

    /// Links opened from text, linked by hand and unlinked, the task finder and artifact links.
    static func linkChecks(_ model: AppModel) {
        // A task key and an HQ file's [[link]] open over what's open, Back returning (T-368 item 6).
        if let note = require("two tasks and a note to link", model.tasks.count >= 2 ? model.files.first ?? model.addFile(title: "Linked note") : nil) {
            let (first, second) = (model.tasks[0].id, model.tasks[1].id)
            model.open(.task(first))
            let key = model.openMarkdownLink(URL(string: "\(Markdown.taskScheme):\(second)")!)
            let opened = model.modal == .task(second) && model.modalStack == [.task(first)]
            let name = note.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? note.title
            let link = model.openMarkdownLink(URL(string: "\(Markdown.noteScheme):\(name)")!)
            check("a task key in text opens the task over what's open, an HQ file's [[link]] the note, Back returning",
                  key && opened && link && model.modal == .file(note.id) && model.modalStack == [.task(first), .task(second)],
                  "\(String(describing: model.modal)) \(model.modalStack)")
            model.closeModal()
        }
        // Linking by hand: a file, an artifact, a PR and a task; Link… offers what isn't linked yet; each unlinks.
        if let target = require("a link target task", model.addTask(status: .todo, title: "Link target")), let other = require("another task", model.addTask(status: .todo, title: "Other")),
           let file = require("a file note to link", model.addFile(title: "Link me", body: "# Link me\n", session: nil, task: nil)) {
            let artifact = model.importArtifact(URL(string: "https://claude.ai/artifact/selftest-link")!, title: "Linked page")
            let pr = ModalRoute.github("https://github.com/acme/registry/pull/77")
            let routes: [ModalRoute] = [.file(file.id), .artifact(artifact.id), pr, .task(other.id)]
            check("Link… offers files and artifacts not linked yet", LinkPicker.matches(model, task: target.id, query: "Link").contains(.file(file.id))
                  && LinkPicker.matches(model, task: target.id, query: "Linked page") == [.artifact(artifact.id)])
            // T-298: a task by its key or words, a pasted address first; T-299: any web page links and shows.
            let page = "https://www.example.com/docs/page/"
            check("Link… finds a task by its key, and puts a pasted address first", LinkPicker.matches(model, task: target.id, query: other.key).first == .task(other.id)
                  && LinkPicker.matches(model, task: target.id, query: "Oth").contains(.task(other.id))
                  && LinkPicker.matches(model, task: target.id, query: page).first == .web(page)
                  && LinkPicker.matches(model, task: target.id, query: "https://github.com/acme/registry/pull/77").first == pr
                  && !LinkPicker.matches(model, task: target.id, query: target.key).contains(.task(target.id)))
            let viaCLI = agent("task link", ["task": target.key, "item": page])
            check("a web page links to a task and shows under it, named by its address", viaCLI["error"] == nil
                  && model.outputs(ofTask: target.id).contains(.web(page)) && model.title(of: .web(page)) == "example.com/docs/page"
                  && model.shortTitle(of: .web(page)) == "example.com" && ModalRoute(key: ModalRoute.web(page).selectionKey) == .web(page),
                  "\(model.outputs(ofTask: target.id))")
            model.unlink(.web(page), from: target.id)
            check("and unlinks", !model.isLinked(.web(page), to: target.id))
            for route in routes { model.link(route, to: target.id) }
            check("a file, an artifact, a PR and a task link to a task by hand", routes.allSatisfy { model.isLinked($0, to: target.id) }
                  && Set(routes).isSubset(of: Set(model.outputs(ofTask: target.id))), "\(model.outputs(ofTask: target.id))")
            check("and Link… no longer offers them", !LinkPicker.matches(model, task: target.id, query: "").contains(.file(file.id)))
            let unlinked = agent("task unlink", ["task": target.key, "item": other.key])
            check("task unlink unlinks a task", !model.isLinked(.task(other.id), to: target.id) && unlinked["error"] == nil, "\(unlinked)")
            check("and says when there's nothing to unlink", agent("task unlink", ["task": target.key, "item": other.key])["error"] != nil)
            for route in routes { model.unlink(route, from: target.id) }
            check("each unlinks", routes.allSatisfy { !model.isLinked($0, to: target.id) })
            check("a dragged item's key names it again", routes.allSatisfy { ModalRoute(key: $0.selectionKey) == $0 })
            // A file's checkbox ticks from its view, one Undo step.
            model.editFileBody(file.id, "# Link me\n\n- [ ] one\n- [ ] two\n")
            model.toggleFileCheckbox(file.id, at: 1)
            check("a click on a file's checkbox ticks it in the note, one Undo step", (model.fileBody(file.id) ?? "").contains("- [ ] one\n- [x] two")
                  && model.undoManager?.undoActionName == "Tick Checkbox", model.fileBody(file.id) ?? "")
            model.deleteTasks([target.id, other.id])
            model.deleteFile(file.id)
            model.artifacts.removeAll { $0.id == artifact.id }
        }
        // A ping's or a reminder's line links T-12 and [[Note]] as a description does, and every link HQ draws opens them
        // in HQ (T-1150): a reminder's, an expanded table's.
        let line = MarkdownLine.text("Check T-13 and [[Retry budget plan|the plan]]").text
        let links = line.runs.compactMap(\.link)
        check("a ping's and a reminder's line link a task key and a note", links.contains { Markdown.taskID($0) == 13 }
              && links.contains { Markdown.noteName($0) == "Retry budget plan" } && String(line.characters) == "Check T-13 and the plan",
              "\(links)")
        let shown = model.modal
        if let task = require("an open task", model.tasks.first(where: { $0.status.isOpen })), let url = URL(string: "\(Markdown.taskScheme):\(task.id)") {
            World.links(url)
            check("a task key's link opens the task in HQ, from any view", model.modal == .task(task.id), String(describing: model.modal))
            model.closeModal()
        }
        if let shown { model.open(shown) }
        // Remove from HQ takes an artifact off the list; the page stays on claude.ai.
        let elsewhere = ArtifactItem(id: URL(string: "https://claude.ai/artifact/selftest-v3")!, title: "Pitch visuals", session: "s-2",
                                     published: .now, tasks: [])
        model.artifacts.append(elsewhere)
        model.removeArtifact(elsewhere.id)
        check("Remove from HQ takes an artifact off the list", !model.artifacts.contains { $0.id == elsewhere.id })
        // Link to Task…'s finder: a number finds its task first, words find titles.
        if let found = require("a task titled Findable widget", model.addTask(status: .todo, title: "Findable widget")) {
            check("the task finder finds a task by its number and by its title",
                  TaskFinder.matches(model, query: "\(found.id)").first?.id == found.id
                  && TaskFinder.matches(model, query: "findable").contains { $0.id == found.id })
            model.deleteTasks([found.id])
        }
        check("Import Artifact takes only claude.ai artifact links",
              AppModel.artifactURL(" https://claude.ai/artifact/x?sk=k#top\n")?.absoluteString == "https://claude.ai/artifact/x"
                && AppModel.artifactURL("https://claude.ai/chat/x") == nil && AppModel.artifactURL("http://claude.ai/artifact/x") == nil
                && AppModel.artifactURL("not a link") == nil)
    }
}
