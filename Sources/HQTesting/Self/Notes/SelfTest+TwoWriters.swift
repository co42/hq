import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Two writers

    /// The user's editors and Undo beside sessions writing the same notes: nothing either wrote is lost unseen.
    static func editorChecks(_ model: AppModel) async {
        let body = "Goal.\n\n## Done when\n- [ ] one\n- [ ] two\n\n## Status\nStarted."
        guard let task = model.addTask(status: .todo, title: "Written by two", body: body),
              let other = model.addTask(status: .todo, title: "Opened next", body: "Mine alone.") else { return check("two tasks to edit", false) }
        func session(_ text: String) { agent("task edit", ["task": task.key, "body": text]) }
        await undoStep(model)

        // The outline's editor.
        model.editingDescription = task.id
        session("Goal.\n\n## Status\nRewritten by a session.")
        model.editingDescription = nil
        check("an untouched editor, closed after a session wrote, writes nothing", model.task(task.id)?.body == "Goal.\n\n## Status\nRewritten by a session.",
              model.task(task.id)?.body ?? "-")
        model.setDescription(task.id, body)
        model.editingDescription = task.id
        model.outlineDraft?.text = body.replacingOccurrences(of: "- [ ] one", with: "- [x] one")
        session(body.replacingOccurrences(of: "Started.", with: "Merged in #418."))
        model.editingDescription = nil
        check("the user's tick and the session's Status, on other lines, both stay",
              model.task(task.id)?.body == body.replacingOccurrences(of: "- [ ] one", with: "- [x] one").replacingOccurrences(of: "Started.", with: "Merged in #418."),
              model.task(task.id)?.body ?? "-")
        let banners = model.ghosttyLog.count
        await undoStep(model)
        model.editingDescription = task.id
        model.outlineDraft?.text = "Mine."
        session("Theirs.")
        model.editingDescription = nil
        check("the same lines changed by both: the user's text, and a banner says so (T-893)", model.task(task.id)?.body == "Mine."
              && model.ghosttyLog.count == banners + 1 && model.ghosttyLog.last?.contains("changed while you edited it") == true && model.ghosttyLog.last?.hasSuffix("→ task:\(task.id)") == true,
              model.task(task.id)?.body ?? "-")
        model.undoManager?.undo()
        await expect("and Undo brings back the other", model.task(task.id)?.body == "Theirs.", model.task(task.id)?.body ?? "-")

        // The task window's editor, left by ⌘J (the Reminders popover closes it): the draft stays with its task.
        model.open(.task(task.id))
        model.beginModalDescription(task.id)
        model.descriptionDraft = "Typed in the window."
        model.showReminders()
        model.remindersShown = false
        model.open(.task(other.id))
        model.closeModal()
        check("a description left by ⌘J is saved in its task, never in the next one opened",
              model.task(task.id)?.body == "Typed in the window." && model.task(other.id)?.body == "Mine alone." && !model.modalEditingDescription,
              "\(model.task(task.id)?.body ?? "-") / \(model.task(other.id)?.body ?? "-")")

        // Undo puts back what the user's edit changed, not what a session changed since.
        await undoStep(model)
        model.setStatus(other.id, .doing)
        await undoStep(model)
        agent("task edit", ["task": other.key, "body": "A session's update."])
        model.undoManager?.undo()
        await expect("⌘Z after a session's change keeps that change", model.task(other.id)?.status == .todo && model.task(other.id)?.body == "A session's update.",
                     "\(String(describing: model.task(other.id)?.status)) \(model.task(other.id)?.body ?? "-")")
        // Quit and Restart HQ with editors open.
        model.editingDescription = other.id
        model.outlineDraft?.text = "Typed just before Quit."
        let noticesFile = Store.directory.appending(path: AppModel.noticesFile)
        try? FileManager.default.removeItem(at: noticesFile)
        _ = model.remind("The second before Quit", at: .now.addingTimeInterval(3600))
        model.saveForQuit()
        PromptWaits.shared.resume()
        check("Quit saves an open editor and the reminders of the last second", model.task(other.id)?.body == "Typed just before Quit."
              && model.editingDescription == nil && FileManager.default.fileExists(atPath: noticesFile.path), model.task(other.id)?.body ?? "-")
        let fields = Set(Mirror(reflecting: other).children.compactMap(\.label))
        let notWritten: Set<String> = ["id", "created", "modified", "path"]
        check("Undo knows every field of a task note", fields.subtracting(notWritten) == Set(TaskItem.editFields.map(\.name)),
              "\(fields.symmetricDifference(TaskItem.editFields.map(\.name)).subtracting(notWritten))")
        model.deleteTasks([task.id, other.id])

        // reminders.json: a row a newer build wrote costs that row only; a field added later never empties the file.
        let rows = #"{"notices":[{"kind":"reminder","level":"important","text":"Kept","at":"2026-11-10T09:00:00Z"},{"kind":"someday","level":"update","text":"New kind","at":"2026-11-10T09:00:00Z"}],"bellSeenAt":"2026-11-10T09:00:00Z"}"#
        let store = try? AppModel.noticeDecoder.decode(NoticeStore.self, from: Data(rows.utf8))
        check("reminders.json: a row HQ can't read costs that row, a missing field takes its default",
              store?.notices.map(\.text) == ["Kept"] && store?.dropped == 1 && store?.notices.first?.count == 1)
        var kept = NoticeStore()
        kept.notices = [Notice(kind: .reminder, text: "Pay rent", at: .now, project: "home")]
        let reread = (try? AppModel.noticeEncoder.encode(kept)).flatMap { try? AppModel.noticeDecoder.decode(NoticeStore.self, from: $0) }
        check("reminders.json keeps a reminder's project through a save and a read (T-1071)", reread?.notices.first?.project == "home",
              String(describing: reread?.notices.first?.project))
    }
}
