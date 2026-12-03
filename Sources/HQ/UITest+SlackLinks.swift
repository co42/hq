import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// Slack links and the new sheets (T-312, T-313, T-331, T-332, T-333): New Task… and New Reminder… come with the
    /// copied Slack link until × drops that copy, named after its message; Link… adds anything, by keyboard too; a click on a chip
    /// under a task.s row opens it; a Slack link pasted in a list's New Task line becomes its link.
    static func slackLinks(_ model: AppModel, _ ui: Driver) async {
        let url = SlackService.fixtureLink
        let route = ModalRoute.slack(url)
        let line = "Can you check the eu-west upload retries before Monday?"
        func copy(_ text: String?) {
            SlackClipboard.testText = text
            SlackClipboard.testChange += 1
        }
        func editor() -> NSTextView? { (ui.window.attachedSheet ?? ui.window).firstResponder as? NSTextView }
        func open(_ sheet: ModalRoute) async {
            model.closeModal()
            await ui.settle(0.3)
            if case .newTask(let list) = sheet { model.beginTask(list) } else { model.beginReminder() }
            await ui.until(2) { model.modal == sheet }
            await ui.settle(0.8)
        }
        model.slackMessages = SlackService.fixtures
        model.closeModal()
        model.folded = []
        await ui.settle(0.4)

        // New Task… with a Slack link copied: its own sheet, the link, the message's words.
        copy("look: \(url)")
        await open(.newTask(.todo))
        await check("New Task… opens its own sheet with the keyboard in the title", model.modal == .newTask(.todo)
              && ui.anchor("new-task-title") != nil && editor() != nil, ui.responder)
        await check("a Slack link copied comes as a link, and names the task", ui.anchor("new-task-link:\(route.selectionKey)") != nil
              && editor()?.string == line, editor()?.string ?? ui.responder)
        let before = Set(model.tasks.map(\.id))
        await ui.click(await ui.steadyAnchor("new-task-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        await ui.settle(0.6)
        func addedTask() -> TaskItem? { model.tasks.first { !before.contains($0.id) } }
        await check("Add Task puts it first in Tasks with the link, and selects its row", addedTask()?.title == line
              && addedTask()?.links == [URL(string: url)!] && model.taskTree.top().first == addedTask()?.id && addedTask()?.status == .todo
              && model.selectedTasks == [addedTask()?.id ?? 0],
              "\(addedTask()?.title ?? "none") \(addedTask()?.links ?? []) selected \(model.selectedTasks)")
        let added = addedTask()

        // A click on a link on its card opens it (2026-11-10).
        model.selectSection(nil)
        await ui.settle(0.5)
        if let added, let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
           let cell = outline.view(atColumn: 1, row: outline.row(forItem: coordinator.node(.task(added.id))), makeIfNecessary: false) as? TaskCell,
           let token = cell.links.windowPoint(of: route) {
            let opened = model.slackLog.count
            await ui.click(token)
            await ui.settle(0.4)
            await tableCheck(ui, "a click on the Slack link opens it in Slack", model.slackLog.count == opened + 1 && model.slackLog.last == url
                       && model.modal == nil, "\(model.slackLog)")
        } else {
            await check("a link on a task's card", false, "no link on the card")
        }

        // A link added from the CLI shows under the task's row at once, every kind (T-352): through the socket, as `hq` does it.
        if let parent = model.addTask(status: .todo, title: "Parent of linked ones"), let other = model.addTask(status: .todo, title: "Related"),
           let target = model.addSubtask(to: parent.id, title: "Linked from the CLI"),
           let shut = model.addSubtask(to: parent.id, title: "Linked while folded") {
            model.setFold(parent.id, .all)
            await endUndoGroup(model)
            await ui.settle(0.4)
            let routes: [(String, ModalRoute)] = [(url, route), ("https://example.com/notes", .web("https://example.com/notes")),
                                                  ("https://github.com/acme/registry/pull/431", .github("https://github.com/acme/registry/pull/431")),
                                                  (other.key, .task(other.id))]
            func link(_ id: Int, _ key: String, _ item: String) -> String {
                String(decoding: AgentRouter.handle(JSON.data(["command": "task link", "args": ["task": key, "item": item, "not-mine": "true"]])), as: UTF8.self)
            }
            /// The link on the task's card, once the card shows it; `expected` false: still not there once the page holds still.
            func onCard(_ id: Int, _ route: ModalRoute, expected: Bool = true) async -> Bool {
                // The card on screen, as the user would look at it.
                func shown() -> Bool {
                    guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else { return false }
                    let row = outline.row(forItem: coordinator.node(.task(id)))
                    guard row >= 0 else { return false }
                    ui.show(row: row, in: outline)
                    guard let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell else { return false }
                    return cell.links.tokens.contains { $0.routes.contains(route) }
                }
                if expected { await ui.until(2) { shown() } } else { await ui.settle(0.3) }
                return shown()
            }
            var missing: [String] = []
            for (item, shown) in routes {
                let reply = link(target.id, target.key, item)
                // A linked task isn't drawn on the card: the task's window lists it (2026-11-10).
                if case .task = shown {
                    if await onCard(target.id, shown, expected: false) || !model.outputs(ofTask: target.id).contains(shown) { missing.append("\(item): drawn, or not linked") }
                } else if await !onCard(target.id, shown) {
                    missing.append("\(item): \(reply.prefix(80))")
                }
            }
            await check("a link added from the CLI shows on a subtask's card at once, every kind but a task", missing.isEmpty, missing.joined(separator: "; "))
            // Linked while its parent is folded: there when the parent opens.
            model.setFold(parent.id, .hidden)
            await ui.settle(0.4)
            _ = link(shut.id, shut.key, url)
            model.setFold(parent.id, .all)
            await ui.settle(0.5)
            let shows = await onCard(shut.id, route)
            await check("a link added while its parent is folded shows once it opens", shows)
            model.deleteTasks([parent.id, target.id, shut.id, other.id])
            await endUndoGroup(model)
            await ui.settle(0.3)
        }

        // The same copy comes to New Reminder… too, until its × drops it.
        await open(.newReminder)
        await check("New Reminder… gets the same copied link, and the message's words", ui.anchor("new-reminder-link:\(route.selectionKey)") != nil
              && editor()?.string == line, editor()?.string ?? ui.responder)
        await ui.click(await ui.steadyAnchor("new-reminder-unlink:\(route.selectionKey)"), inSheet: true)
        await ui.settle(0.4)
        await check("its × drops the link", ui.anchor("new-reminder-link:\(route.selectionKey)") == nil)
        model.dropCopiedLink(url)
        await open(.newReminder)
        await check("a copy dropped with × comes no more", ui.anchor("new-reminder-link:\(route.selectionKey)") == nil)

        // Link… finds anything: typed words, ↓ to the next match, Return links it; the chip shows in the sheet.
        guard let target = model.addTask(status: .todo, title: "Slack link target"), let second = model.addTask(status: .todo, title: "Slack link second") else {
            return await check("tasks to link", false)
        }
        await endUndoGroup(model)
        await ui.settle(0.3)
        if let field = editor() {
            field.insertText("Answer Julien", replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        }
        await ui.click(await ui.steadyAnchor("new-reminder-link-button"), inSheet: true)
        await ui.settle(0.6)
        if let picker = ui.popoverWindow("link-picker"), let search = picker.firstResponder as? NSTextView {
            search.insertText("Slack link", replacementRange: NSRange(location: 0, length: 0))
            await ui.settle(0.4)
            let first = UITest.anchors["link-match:\(ModalRoute.task(second.id).selectionKey)"] != nil
            await ui.key(.down, inPopover: "link-picker")
            await ui.key(.return, inPopover: "link-picker")
            await ui.settle(0.5)
            await check("Link… lists the matches as the user types; ↓ and Return link the next one", first
                  && ui.anchor("new-reminder-link:\(ModalRoute.task(target.id).selectionKey)") != nil,
                  "\(UITest.anchors.keys.filter { $0.hasPrefix("new-reminder-link:") })")
        } else {
            await tableCheck(ui, "Link… lists the matches as the user types; ↓ and Return link the next one", false, "no popover")
        }
        let count = model.notices.count
        await ui.click(await ui.steadyAnchor("new-reminder-add"), inSheet: true)
        await ui.until(2) { model.modal != .newReminder }
        await check("Add Reminder keeps what Link… linked", model.notices.count == count + 1 && model.notices.last?.text == "Answer Julien"
                   && model.notices.last?.links == [ModalRoute.task(target.id).selectionKey], "\(model.notices.last?.text ?? "none") \(model.notices.last?.links ?? [])")
        if let reminder = model.notices.last, model.notices.count == count + 1 { model.removeNotice(reminder.id) }

        // A Slack link pasted in the words of New Task… becomes its link; New Backlog Task… makes a backlog task.
        copy(nil)
        await open(.newTask(.backlog))
        editor()?.insertText("Ping Julien \(url)", replacementRange: NSRange(location: 0, length: 0))
        await ui.settle(0.5)
        await check("a Slack link pasted in the title becomes the link, out of the words", ui.anchor("new-task-link:\(route.selectionKey)") != nil
              && editor()?.string == "Ping Julien", editor()?.string ?? ui.responder)
        let beforeBacklog = Set(model.tasks.map(\.id))
        await ui.click(await ui.steadyAnchor("new-task-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        await ui.settle(0.4)
        func pinged() -> TaskItem? { model.tasks.first { !beforeBacklog.contains($0.id) } }
        await check("New Backlog Task… adds a backlog task, first in the list", pinged()?.title == "Ping Julien" && pinged()?.status == .backlog
              && pinged()?.links == [URL(string: url)!] && model.taskTree.top().first == pinged()?.id, "\(pinged()?.title ?? "none")")
        // T-772: `#` in its title lists what starts so, as a title in the list does; Return takes the first, Return again adds.
        await open(.newTask(.todo))
        let beforeTagged = Set(model.tasks.map(\.id))
        editor()?.insertText("Tagged ", replacementRange: NSRange(location: 0, length: editor()?.string.utf16.count ?? 0))
        await ui.type("#do")
        func listing() -> Bool { NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Completion") } }
        await ui.until(2) { listing() }
        await check("# in New Task…'s title lists the statuses, projects and tags that start so", listing(),
                    NSApp.windows.filter(\.isVisible).map { String(describing: type(of: $0)) }.joined(separator: ", "))
        await ui.key(.return)
        await ui.until(2) { editor()?.string == "Tagged #doing" }
        await ui.key(.return)
        await ui.until(2) { model.modal == nil }
        func tagged() -> TaskItem? { model.tasks.first { !beforeTagged.contains($0.id) } }
        await check("Return takes the first, Return again adds the task with it", tagged()?.title == "Tagged" && tagged()?.status == .doing,
                    "\(tagged()?.title ?? "none") \(String(describing: tagged()?.status))")
        model.closeModal()
        model.deleteTasks([added?.id, pinged()?.id, tagged()?.id, target.id, second.id].compactMap(\.self))
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
