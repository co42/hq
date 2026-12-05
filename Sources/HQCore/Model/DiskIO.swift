import AppKit

/// A file's text as last read in the background, and the version it was read for.
nonisolated struct DiskText: Equatable, Sendable {
    var text: String
    var version: Date
}

/// The one serial queue every note write runs on: in order, off the main thread.
nonisolated enum NoteWriter {
    static let queue = DispatchQueue(label: "hq.note-writer", qos: .userInitiated)

    static func run(_ write: @escaping @Sendable () throws -> Void, then done: @escaping @Sendable (String?) -> Void) {
        queue.async {
            var failure: String?
            do { try write() } catch { failure = "\(error)" }
            done(failure)
        }
    }
}

/// Notes and plans are read and written off the main thread (T-486): a view shows LoadingLine until its text is in.
extension AppModel {
    /// Reads `path` in the background, unless its text for `version` is in or a write to it is queued (the text in is newer).
    func readDiskText(_ path: String, version: Date, read: @escaping @Sendable (String) -> String) async {
        if let have = diskTexts[path], have.version >= version || vaultSync.pendingWrites[path] != nil { return }
        let text = await Task.detached(priority: .userInitiated) { read(path) }.value
        guard vaultSync.pendingWrites[path] == nil, (diskTexts[path]?.version ?? .distantPast) <= version else { return }
        diskTexts[path] = DiskText(text: text, version: version)
    }

    /// A note's write on the background writer. Until it lands, a vault scan keeps HQ's copy of the note.
    func writeNote(_ path: String?, _ write: @escaping @Sendable () throws -> Void) {
        let sync = vaultSync
        if let path { sync.queued(path) }
        NoteWriter.run(write) { failure in
            Task { @MainActor in Self.noteWritten(path, in: sync, failure: failure) }
        }
    }

    /// One job on the background writer for several notes (a story moving to or from the Archive): until it lands, a
    /// vault scan keeps HQ's copy of each.
    func writeNotes(_ paths: [String], _ write: @escaping @Sendable () throws -> Void) {
        let sync = vaultSync
        for path in paths { sync.queued(path) }
        NoteWriter.run(write) { failure in
            Task { @MainActor in
                for (index, path) in paths.enumerated() { Self.noteWritten(path, in: sync, failure: index == 0 ? failure : nil) }
            }
        }
    }

    /// In the vault it was queued for: one opened since keeps none of it.
    private static func noteWritten(_ path: String?, in sync: VaultSync, failure: String?) {
        if let path { sync.written(path) }
        if let failure {
            NSSound.beep()
            AppLog.write("couldn't write a note: \(failure)", to: "vault.log")
        }
    }

    /// Waits for the queued note writes: before quitting, and in a check that reads a note back.
    func flushNoteWrites() {
        NoteWriter.queue.sync {} // io: ok waits for the writes before quitting or a check reads a note
    }
}
