import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Vault

    /// The scratch vault beside the store, with four old task notes and the seed's files: the model reads it from now on, its first
    /// scan started.
    @discardableResult
    static func scratchVault(_ model: AppModel) -> URL {
        let root = URL(fileURLWithPath: Store.url.path + "-vault")
        let tasks = root.appending(path: "hq/tasks")
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.createDirectory(at: tasks, withIntermediateDirectories: true)
        let old: [(Int, String)] = [
            (1, "---\ntitle: Backlog idea\nstatus: backlog\naliases: [idea]\norder: 2\n---\nKeep this **body**.\n"),
            (2, "---\ntitle: Next up\nstatus: backlog\ntype: bug\ntags: [registry]\norder: 3\n---\n"),
            (3, "---\ntitle: In progress\nstatus: doing\nsessions: [abc]\norder: 1\n---\nBody.\n\n**2026-11-03 16:12 · Claude**: a note.\n"),
            // Done today: a done story stays in the list until archived by hand.
            (4, "---\ntitle: Finished\nstatus: done\norder: 4\ndone: \(NoteDate.minute(.now))\n---\n"),
        ]
        for (id, text) in old { try? text.write(to: tasks.appending(path: "T-\(id).md"), atomically: true, encoding: .utf8) }
        // The seed's files stay for the sections after: a scan keeps only what the vault holds.
        if (try? SeedData.write(seedFiles, to: Vault(vault: root))) == nil { check("the seed's files are written to the scratch vault", false) }
        model.tasks = []
        model.files = []
        model.vault = Vault(vault: root)
        model.startVault()
        return root
    }

    /// Another vault opened (4e): what HQ knew of the last one (a write queued for it, a note it couldn't read, notes still
    /// in iCloud) goes with it, and the write lands in that vault's record alone.
    static func vaultSwitchChecks(_ model: AppModel) async {
        if model.vault == nil { scratchVault(model) }
        guard let folder = model.vault?.root.deletingLastPathComponent() else { return check("a vault to open again", false) }
        await vaultRead(model)
        let old = model.vaultSync
        old.unreadable = ["T-9.md"]
        old.downloading = 2
        let path = "hq/tasks/T-1.md"
        model.writeNote(path) { Thread.sleep(forTimeInterval: 0.2) }
        // The same folder, opened again as Setup opens a vault: its notes stay for the sections after.
        model.vault = Vault(vault: folder)
        model.startVault()
        check("a vault opened starts with nothing of the last one: no write queued, no note unread or downloading",
              model.vaultSync !== old && model.vaultSync.pendingWrites.isEmpty && model.vaultSync.unreadable.isEmpty
              && model.vaultSync.downloading == 0 && model.vaultSync.writes.isEmpty,
              "pending \(model.vaultSync.pendingWrites), unreadable \(model.vaultSync.unreadable), downloading \(model.vaultSync.downloading)")
        model.flushNoteWrites()
        for _ in 0..<100 where !old.pendingWrites.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        check("a write queued before lands in the last one's record, not the new one's",
              old.pendingWrites.isEmpty && old.writes[path] != nil && model.vaultSync.writes[path] == nil && model.vaultSync.pendingWrites.isEmpty,
              "old \(old.writes.keys.sorted()), new \(model.vaultSync.writes.keys.sorted())")
        await vaultRead(model)
    }

    /// Task notes on a scratch vault: the first scan, then edits through the tree.
    static func vaultChecks(_ model: AppModel) async {
        let root = scratchVault(model)
        let tasks = root.appending(path: "hq/tasks")
        check("Tasks load until the first scan is in: none read on the main thread", model.vaultLoading && model.tasks.isEmpty, "\(model.tasks.count) tasks")
        await expect("the first scan reads the notes in order", !model.vaultLoading && model.taskTree.top() == [3, 1, 2, 4],
                     "\(model.taskTree.top())")
        func note(_ id: Int) -> FrontMatter { FrontMatter((try? String(contentsOf: tasks.appending(path: "T-\(id).md"), encoding: .utf8)) ?? "") }
        check("a note without a type keeps none", [1, 3, 4].allSatisfy { note($0).string("type") == nil })
        check("other keys and bodies stay byte for byte",
              note(1).list("aliases") == ["idea"] && note(1).body == "Keep this **body**.\n" && note(3).body.contains("**2026-11-03 16:12 · Claude**: a note."))
        let snapshot = (1...4).map { (try? String(contentsOf: tasks.appending(path: "T-\($0).md"), encoding: .utf8)) ?? "" }
        await vaultRead(model)
        check("a second scan writes nothing", (1...4).map { (try? String(contentsOf: tasks.appending(path: "T-\($0).md"), encoding: .utf8)) ?? "" } == snapshot)
        check("the outline reads one list", model.taskTree.top() == [3, 1, 2, 4], "\(model.taskTree.top())")
        // Edits write only what changed, one Undo each.
        await undoStep(model)
        model.indent(4)
        await expect("Tab nests a task: parent written", note(4).string("parent") != nil, note(4).text)
        model.undoManager?.undo()
        await expect("Undo Indent puts it back at the top", note(4).string("parent") == nil && model.taskTree.top() == [3, 1, 2, 4], note(4).text)
        model.toggleBacklog([1])
        await expect("Move Out of the Backlog writes todo and moves nothing", note(1).string("status") == "todo" && model.taskTree.top() == [3, 1, 2, 4])
        model.setDescription(2, "- [ ] one\n- [ ] two")
        model.toggleCheckbox(2, at: 1)
        await expect("a checkbox ticks in the note", note(2).body == "- [ ] one\n- [x] two\n", note(2).body)
        check("a note's type key stays through HQ's writes", note(2).string("type") == "bug", note(2).text)
        // Nothing moves on its own (T-345): a task done days ago stays in its place through a vault read.
        model.setStatus(1, .done)
        model.changeTask(1, "Seed") { $0.done = Date.now.addingTimeInterval(-72 * 3600) }
        await notesWritten(model)
        await vaultRead(model)
        check("a task done days ago stays in its place", model.taskTree.top() == [3, 1, 2, 4], "\(model.taskTree.top())")

        await undoStep(model)
        model.deleteTasks([3])
        await expect("Delete moves the note to the Trash", !FileManager.default.fileExists(atPath: tasks.appending(path: "T-3.md").path))
        model.undoManager?.undo()
        await expect("Undo brings it back", FileManager.default.fileExists(atPath: tasks.appending(path: "T-3.md").path) && model.task(3) != nil)
    }
}
