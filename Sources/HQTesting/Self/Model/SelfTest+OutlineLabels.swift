import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Outline labels

    /// The outline: a project passed down to new tasks, search, and the Backlog and Done toggles.
    static func outlineLabelChecks(_ model: AppModel) {
        // A task added below one with a project takes it; a first child has it from its parent.
        if let above = require("a task titled Above", model.addTask(status: .todo, title: "Above")) {
            model.setProject(above.id, "Registry")
            let below = model.addTask(after: above.id)
            check("a task added below one with a project takes its project", below?.project == "Registry", "\(String(describing: below?.project))")
            let child = model.addSubtask(to: above.id)
            check("a subtask takes its parent's project", child?.project == "Registry")
            if let child, let first = require("a task added after Above", model.addTask(after: above.id)) {
                // N on a task open with subtasks: its new first child, with the project too.
                check("a new first child takes the project in effect", first.project == "Registry" && model.taskTree.parent(of: first.id) == above.id,
                      "\(String(describing: first.project)) under \(String(describing: model.taskTree.parent(of: first.id)))")
                _ = child
            }
            model.deleteTasks([above.id] + (below.map { [$0.id] } ?? []))
        }
        // A search shows the tasks whose title has it, and their parents: not their siblings.
        if let parent = require("a task titled Searchable parent", model.addTask(status: .todo, title: "Searchable parent")), let hit = require("a task titled Needle here", model.addSubtask(to: parent.id, title: "Needle here")),
           require("a task titled Hay", model.addSubtask(to: parent.id, title: "Hay")) != nil {
            model.taskSearch = "needle"
            let snapshot = OutlineSnapshot.make(model)
            check("a search shows the tasks that match and their parents, not their siblings",
                  snapshot.children(of: .header).contains(.task(parent.id)) && snapshot.children(of: .task(parent.id)) == [.task(hit.id)],
                  "\(snapshot.children(of: .task(parent.id)))")
            // It finds backlog and done tasks while they're hidden, and a project or a tag by its name (T-471).
            model.setStatus(parent.id, .backlog)
            model.setStatus(hit.id, .done)
            check("a search finds hidden backlog and done tasks", OutlineSnapshot.make(model).children(of: .task(parent.id)) == [.task(hit.id)])
            model.setProject(parent.id, "Needlework")
            model.setStatus(hit.id, .todo)
            model.taskSearch = "needlework"
            check("a search finds a project by its name", OutlineSnapshot.make(model).children(of: .header).contains(.task(parent.id)))
            model.taskSearch = ""
            model.deleteTasks([parent.id])
        }
        // The Backlog and Done toggles (T-471): each hides its tasks at every level, a backlog one with all under it; a done
        // task with an open one under it stays.
        if let open = require("a task titled Open now", model.addTask(status: .todo, title: "Open now")), let openDone = require("a task titled Done here", model.addSubtask(to: open.id, title: "Done here")),
           let openLater = require("a task titled Later here", model.addSubtask(to: open.id, title: "Later here")),
           let later = require("a task titled A story for later", model.addTask(status: .backlog, title: "A story for later")), let laterStep = require("a task titled Its step", model.addSubtask(to: later.id, title: "Its step")),
           let finished = require("a task titled Finished, but not all", model.addTask(status: .todo, title: "Finished, but not all")), let leftover = require("a task titled Left over", model.addSubtask(to: finished.id, title: "Left over")) {
            model.setStatus(openDone.id, .done)
            model.setStatus(openLater.id, .backlog)
            model.setStatus(finished.id, .done)
            let saved = (model.settings.showBacklog, model.settings.showDone)
            (model.settings.showBacklog, model.settings.showDone) = (false, false)
            var snapshot = OutlineSnapshot.make(model)
            let tops = snapshot.children(of: .header)
            check("at rest: no backlog or done task at any level, a backlog story with its steps",
                  tops.contains(.task(open.id)) && !tops.contains(.task(later.id)) && snapshot.children(of: .task(open.id)).isEmpty
                  && OutlineSnapshot.matches(model).contains(open.id), "\(snapshot.children(of: .task(open.id)))")
            check("a done task with an open one under it stays, so no open task hides",
                  tops.contains(.task(finished.id)) && snapshot.children(of: .task(finished.id)) == [.task(leftover.id)])
            model.settings.showBacklog = true
            snapshot = OutlineSnapshot.make(model)
            check("Backlog shows them where they sit, steps too", snapshot.children(of: .header).contains(.task(later.id))
                  && snapshot.children(of: .task(later.id)) == [.task(laterStep.id)] && snapshot.children(of: .task(open.id)) == [.task(openLater.id)])
            (model.settings.showBacklog, model.settings.showDone) = (false, true)
            snapshot = OutlineSnapshot.make(model)
            check("Done shows done tasks where they sit", snapshot.children(of: .task(open.id)) == [.task(openDone.id)])
            (model.settings.showBacklog, model.settings.showDone) = saved
            model.deleteTasks([open.id, later.id, finished.id])
        }
    }
}
