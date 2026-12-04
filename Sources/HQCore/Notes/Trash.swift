import AppKit
import HQKit

extension AppModel {
    /// Delete, ⌘⌫, Backspace on an empty title: the task and its subtasks go to the Trash; Undo brings them back.
    /// A note that stays keeps them all, and an alert says so (`tell`); the error comes back either way.
    @discardableResult
    func deleteTasks(_ ids: [Int], action: String = "Delete Task", tell: Bool = true) -> NoteStayed? {
        let tree = taskTree
        // Each once: a task and its own subtask both asked for are one subtree.
        var seen = Set<Int>()
        let all = ids.flatMap { tree.subtree(of: $0) }.filter { seen.insert($0).inserted }
        let items = all.compactMap { task($0) }
        guard !items.isEmpty else { return nil }
        let trashed: [Int: URL]
        do {
            trashed = try trashAll(items.map { ($0.id, $0.path) })
        } catch {
            let named = items.count == 1 ? items[0].key : "\(items[0].key) and \(items.count - 1) more"
            if tell { tellNoteStayed(named, error, stays: "Tasks", several: items.count > 1) }
            return error
        }
        givenHighestKey = items.map(\.id).max() ?? 0
        let gone = Set(all)
        tasks.removeAll { gone.contains($0.id) }
        leaveModal { if case .task(let id) = $0 { gone.contains(id) } else { false } }
        registerUndo(action) { model in model.restoreTasks(items, from: trashed, action: action) }
        return nil
    }

    private func restoreTasks(_ items: [TaskItem], from trashed: [Int: URL], action: String) {
        for item in items { untrash(trashed[item.id], to: item.path) }
        tasks.append(contentsOf: items.filter { item in !tasks.contains { $0.id == item.id } })
        registerUndo(action) { $0.deleteTasks(items.map(\.id), action: action) }
    }

    // MARK: Obsidian and the Trash

    /// Opens a note in Obsidian (`obsidian://open?path=`).
    func openInObsidian(_ path: String?) {
        guard let path, var url = URLComponents(string: "obsidian://open") else { return }
        url.queryItems = [URLQueryItem(name: "path", value: path)]
        if let link = url.url { NSWorkspace.shared.open(link) }
    }

    /// A `[[link]]` in a note: Obsidian finds the note by its name.
    func openNoteInObsidian(named name: String) {
        if let link = obsidianLink(named: name) { NSWorkspace.shared.open(link) }
    }

    /// Obsidian's link to a note by its name alone: it finds the note in any folder, an archived task's too.
    func obsidianLink(named name: String) -> URL? {
        let vaultName = vault?.root.deletingLastPathComponent().lastPathComponent
            ?? setup.vaultPath.map { ($0 as NSString).lastPathComponent } ?? "Notes"
        guard var url = URLComponents(string: "obsidian://open") else { return nil }
        url.queryItems = [URLQueryItem(name: "vault", value: vaultName), URLQueryItem(name: "file", value: name)]
        return url.url
    }

    /// Moves a note to the Trash; one already gone is fine. Throws, the reason in vault.log, when it's still there.
    func trash(_ path: String?) throws(NoteStayed) -> URL? {
        guard let path else { return nil }
        // A queued save would write the note back after it went.
        if pendingWrites[path] != nil { flushNoteWrites() }
        wrote(path)
        let url = URL(fileURLWithPath: path)
        var result: NSURL?
        var failure: Error?
        do {
            try Self.trashItem(url, &result)
        } catch CocoaError.fileWriteNoPermission {
            // A note HQ didn't write (iCloud downloaded it, another app made it) has no grant from macOS for HQ to move
            // it out of Obsidian's container: written again as HQ's own file, it gets one.
            do {
                try Data(contentsOf: url).write(to: url, options: .atomic) // io: ok one note, only after a refused Delete
                try Self.trashItem(url, &result)
                AppLog.write("trash: \(path) refused, written again and trashed", to: "vault.log")
            } catch {
                failure = error
            }
        } catch {
            failure = error
        }
        guard FileManager.default.fileExists(atPath: path) else { return result as URL? }
        AppLog.write("trash: \(path) stayed: \(failure.map { "\($0)" } ?? "the Trash took it, yet it's still there")", to: "vault.log")
        throw NoteStayed(path: path, reason: failure?.localizedDescription ?? "it's still in its folder")
    }

    /// Paths whose next move to the Trash is refused for permission, as macOS does for a note HQ didn't write (self-test).
    static var refuseTrashOnce: Set<String> = []

    private static func trashItem(_ url: URL, _ result: inout NSURL?) throws {
        if refuseTrashOnce.remove(url.path) != nil { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
    }

    /// Each note to the Trash, or none: the first that stays brings back those that went.
    func trashAll(_ notes: [(id: Int, path: String?)]) throws(NoteStayed) -> [Int: URL] {
        var trashed: [Int: URL] = [:]
        do {
            for note in notes { trashed[note.id] = try trash(note.path) }
        } catch {
            for note in notes { untrash(trashed[note.id], to: note.path) }
            throw error
        }
        return trashed
    }

    func untrash(_ trashed: URL?, to path: String?) {
        guard let trashed, let path else { return }
        wrote(path)
        report { try FileManager.default.moveItem(at: trashed, to: URL(fileURLWithPath: path)) }
    }

    /// Delete that left its note: the item stays, and an alert says why. `place` is where it stays: "Tasks".
    func tellNoteStayed(_ name: String, _ stayed: NoteStayed, stays place: String, several: Bool = false) {
        NSSound.beep()
        if Store.isOverridden { return ghosttyLog.append("note stayed \(name): \(stayed.reason)") }
        let alert = NSAlert()
        alert.messageText = "\(name) \(several ? "weren't" : "wasn't") deleted"
        alert.informativeText = several
            ? "A note couldn't go to the Trash: \(stayed.reason) They all stay in \(place)."
            : "Its note couldn't go to the Trash: \(stayed.reason) It stays in \(place)."
        if let window = window.map({ $0.attachedSheet ?? $0 }) { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}

/// A note Delete couldn't move to the Trash: its item stays. `reason` is one sentence.
struct NoteStayed: LocalizedError {
    let path: String
    let reason: String

    init(path: String, reason: String) {
        self.path = path
        self.reason = reason.hasSuffix(".") ? reason : reason + "."
    }

    var errorDescription: String? { reason }
}
