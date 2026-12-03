import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// The menu bar as a Mac user expects it: HQ once in Window, no toolbar items, Help, ⌘W closing the modal first,
    /// the Task menu's move acting on what's selected.
    static func menuBar(_ model: AppModel, _ ui: Driver) async {
        let menus = NSApp.mainMenu?.items.compactMap(\.submenu) ?? []
        func menu(_ title: String) -> NSMenu? { menus.first { $0.title == title } }
        func titles(_ title: String) -> [String] { menu(title)?.items.map(\.title) ?? [] }
        let window = titles("Window")
        await check("Window lists HQ once", window.filter { $0 == "HQ" }.count == 1, window.joined(separator: ", "))
        await check("View has no toolbar items: the toolbar holds the title and the search", !titles("View").contains { $0.contains("Toolbar") },
              titles("View").joined(separator: ", "))
        await check("Help has Keyboard Shortcuts", titles("Help").contains("Keyboard Shortcuts"), titles("Help").joined(separator: ", "))
        // ⌘W closes the modal, not the window.
        if let close = menu("File")?.items.first(where: { $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == .command }),
           let file = close.menu, let task = model.addTask(status: .todo, title: "Close me") {
            model.open(.task(task.id))
            await ui.settle(0.6)
            ui.window.makeKey()
            file.performActionForItem(at: file.index(of: close))
            await ui.settle(0.6)
            await check("⌘W closes the modal and leaves the window", model.modal == nil && ui.window.isVisible, String(describing: model.modal))
            model.closeModal()
            await ui.settle(0.4)
        } else {
            await check("File has Close ⌘W", false, titles("File").joined(separator: ", "))
        }
        // Several backlog rows: Move Out of the Backlog, and it takes them out.
        if let a = require("a new backlog task", model.addTask(status: .backlog, title: "Back one")), let b = require("a second backlog task", model.addTask(status: .backlog, title: "Back two")) {
            await endUndoGroup(model)
            model.selectedTasks = [a.id, b.id]
            model.syncMenu()
            await check("with several backlog rows selected the Task menu takes them out of the backlog", !MenuState.shared.tasksToBacklog)
            model.toggleBacklog([a.id, b.id])
            await check("and they go to todo", model.task(a.id)?.status == .todo && model.task(b.id)?.status == .todo)
            model.selectedTasks = []
            model.deleteTasks([a.id, b.id])
            await endUndoGroup(model)
        }
        // A review dismissed from its menu comes back from the same menu, with one Undo (T-710).
        if let review = require("a review waiting in the seed", model.waitingReviews.first) {
            let back = { model.waitingReviews.contains { $0.url == review.url } && model.waitsForReview(review) }
            let dismissed = UITest.perform(UITest.menu(PullRequestMenu(item: review), model), "Dismiss")
            await endUndoGroup(model)
            await check("Dismiss from a review's menu takes it out of Needs You", dismissed && !back())
            let brought = UITest.perform(UITest.menu(PullRequestMenu(item: review), model), "Bring Back")
            await endUndoGroup(model)
            await check("a dismissed review's menu has Bring Back where Dismiss was: orange, in Needs You again", brought && back()
                        && UITest.menu(PullRequestMenu(item: review), model).items.contains { $0.title == "Dismiss" })
            model.undoManager?.undo()
            await check("one Undo dismisses it again", !back())
            model.bringBackReview(review.url)
            await endUndoGroup(model)
        } else {
            await check("the seed has a review that waits", false)
        }
        // A PR selected on the page: the menu bar's Open on GitHub and Copy Link act on it.
        if let pr = require("a pull request in the seed", model.reviewRequests.first ?? model.ownPullRequests.first) {
            model.selectedItem = ModalRoute.github(pr.url).selectionKey
            await check("a PR selected on the page gives the menu bar Open on GitHub", MenuState.shared.outside == "Open on GitHub" && MenuState.shared.link == pr.url,
                  MenuState.shared.outside ?? "none")
            model.selectedItem = nil
            // Its modal's Copy Link copies its address.
            model.open(.github(pr.url))
            await ui.settle(0.8)
            await check("its Reload stops turning once the page has loaded", model.loadingPage == nil, model.loadingPage ?? "")
            Pasteboard.copied = nil
            UITest.perform(UITest.menu(PullRequestMenu(item: pr), model), "Copy", "Copy Link")
            await check("a PR's ⋯ copies its link (Copy ▸ Copy Link)", Pasteboard.copied == pr.url, Pasteboard.copied ?? "nothing copied")
            func copySize() -> CGSize? { UITest.anchors["copy-item", default: []].compactMap(\.view).last?.frame.size }
            let before = copySize()
            Pasteboard.copied = nil
            await ui.click(await ui.steadyAnchor("copy-item"), inSheet: true)
            await check("Copy keeps its size while it says Copied", before != nil && copySize() == before,
                  "\(String(describing: before)) → \(String(describing: copySize()))")
            await check("a PR's header Copy copies its link, as Copy Link does (T-619)", Pasteboard.copied == pr.url, Pasteboard.copied ?? "nothing copied")
            await headerHeights(ui, "a PR's", ["modal-close", "reload", "item-remind-me", "copy-item", "github-more"])
            model.closeModal()
            await ui.settle(0.5)
            // Every header's controls one height, ⋯ included (T-569).
            if let task = require("a task to open", model.tasks.first) {
                model.open(.task(task.id))
                await headerHeights(ui, "a task's", ["modal-close", "item-remind-me", "copy-item", "task-main-action", "task-more"])
                await headerCopies(ui, "a task's", model.line(of: .task(task.id)))
            }
            if let session = require("a session card in the seed", model.gridRoots.first) {
                model.open(.session(session.id))
                await headerHeights(ui, "a session's", ["modal-close", "randomize-face", "copy-item", "session-main-action", "session-more"])
            }
            // The scenario leaves no file note: one to open.
            if let file = require("a file note to open", model.files.first ?? model.addFile(title: "Header heights", body: "# Header heights\n")) {
                model.open(.file(file.id))
                await headerHeights(ui, "a file's", ["modal-close", "item-remind-me", "copy-item", "file-edit", "file-more"])
                await headerCopies(ui, "a file's", model.line(of: .file(file.id)))
            }
            if let artifact = require("an artifact in the seed", model.artifacts.first) {
                model.open(.artifact(artifact.id))
                await headerHeights(ui, "an artifact's", ["modal-close", "reload", "item-remind-me", "copy-item", "artifact-main-action", "artifact-more"])
                await headerCopies(ui, "an artifact's", artifact.id.absoluteString)
            }
            model.closeModal()
            await ui.settle(0.5)
        }
    }

    /// The open modal's header Copy: an item with a link copies it, the others their line (T-619).
    static func headerCopies(_ ui: Driver, _ kind: String, _ expected: String) async {
        Pasteboard.copied = nil
        await ui.click(await ui.steadyAnchor("copy-item"), inSheet: true)
        await check("\(kind) header Copy copies \(expected.hasPrefix("http") ? "its link" : "its line")", Pasteboard.copied == expected, Pasteboard.copied ?? "nothing copied")
    }

    /// The open modal's header controls share one height, the ⋯ included (T-569).
    static func headerHeights(_ ui: Driver, _ kind: String, _ anchors: [String]) async {
        _ = await ui.steadyAnchor(anchors[anchors.count - 1])
        func heights() -> [String] { anchors.map { name in ui.anchorFrame(name).map { "\(name) \(Int($0.height.rounded()))" } ?? "\(name) missing" } }
        await check("\(kind) header: every control one height", Set(anchors.compactMap { ui.anchorFrame($0)?.height.rounded() }).count == 1
                    && anchors.allSatisfy { ui.anchorFrame($0) != nil }, heights().joined(separator: ", "))
    }
}
