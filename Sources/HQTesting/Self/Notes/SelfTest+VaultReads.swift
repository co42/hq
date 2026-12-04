import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Vault reads

    /// Task notes read from disk: the old story status, a note read empty, a vault that isn't there.
    static func vaultReadChecks(_ model: AppModel) {
        let legacy = FileManager.default.temporaryDirectory.appending(path: "T-9001.md")
        try? "---\ntitle: Old idea\nstatus: story\n---\n".write(to: legacy, atomically: true, encoding: .utf8)
        let read = Vault.task(at: legacy, modified: .now)
        check("a note still on the story status reads as todo", read?.status == .todo, "\(String(describing: read))")
        try? FileManager.default.removeItem(at: legacy)
        // A subtask's note read empty (downloading, mid-write) keeps its last read and its parent, then reads again.
        let notes = FileManager.default.temporaryDirectory.appending(path: "HQ-selftest-vault-\(UUID().uuidString)")
        let taskNotes = notes.appending(path: "hq/tasks")
        try? FileManager.default.createDirectory(at: taskNotes, withIntermediateDirectories: true)
        let child = taskNotes.appending(path: "T-2.md")
        try? "---\ntitle: Parent\nlist: overview\n---\n".write(to: taskNotes.appending(path: "T-1.md"), atomically: true, encoding: .utf8)
        try? "---\ntitle: Child\nparent: T-1\n---\n".write(to: child, atomically: true, encoding: .utf8)
        let vault = Vault(vault: notes)
        let first = try? vault.scan(Vault.Cache())
        try? "".write(to: child, atomically: false, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(5)], ofItemAtPath: child.path)
        let early = try? vault.scan(first?.cache ?? Vault.Cache())
        check("a subtask's note read empty keeps its parent and says so", early?.tasks.first { $0.id == 2 }?.parent == 1
              && early?.unreadable == ["T-2.md"], "\(early?.unreadable ?? []) \(String(describing: early?.tasks.first { $0.id == 2 }))")
        // HQ never writes over a note it couldn't read: it would take it for an empty one.
        if let read = early?.tasks.first(where: { $0.id == 2 }) {
            var renamed = read
            renamed.title = "Saved over"
            check("a save over a task note read empty writes nothing", (try? vault.save(renamed)) == nil
                  && (try? String(contentsOf: child, encoding: .utf8)) == "")
        } else {
            check("the subtask's last read", false)
        }
        try? "---\ntitle: Child, renamed\nparent: T-1\n---\n".write(to: child, atomically: true, encoding: .utf8)
        let again = try? vault.scan(early?.cache ?? Vault.Cache())
        check("and is read again once it's whole", again?.tasks.first { $0.id == 2 }?.title == "Child, renamed" && again?.unreadable.isEmpty == true)
        check("a vault that isn't there can't be scanned: it isn't an empty one", (try? Vault(vault: notes.appending(path: "gone")).scan(Vault.Cache())) == nil)
        try? FileManager.default.removeItem(at: notes)
    }
}
