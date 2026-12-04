import CoreServices
import Foundation
import HQKit

nonisolated extension Vault {
    /// HQ_SLOW_NOTES=<seconds>, in test copies only: each note read waits that long, as an evicted note's download.
    private static let slowReads: Double? = ProcessInfo.processInfo.environment["APP_STORE"].flatMap { $0.isEmpty ? nil : ProcessInfo.processInfo.environment["HQ_SLOW_NOTES"] }.flatMap(Double.init)

    /// A note's text, nil when it can't be read.
    static func read(_ url: URL) -> String? {
        if let slowReads { Thread.sleep(forTimeInterval: slowReads) }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Whether iCloud evicted the note: reading it would wait for its download.
    static func isEvicted(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// Every task and file. Off the main thread. An evicted note isn't read: iCloud is asked for all of them at once, and
    /// a later scan reads each as it arrives. A note that can't be read (evicted, or caught empty mid-write) keeps its
    /// last read, uncached. A vault that can't be listed (iCloud signed out, access revoked) throws: it isn't an empty one.
    func scan(_ cache: Cache) throws -> Scan {
        let vault = root.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: vault.path) else { throw Unreadable.folder(vault.path) }
        for folder in [tasksDirectory, filesDirectory] where FileManager.default.fileExists(atPath: folder.path) {
            do { _ = try FileManager.default.contentsOfDirectory(atPath: folder.path) } catch { throw Unreadable.folder(folder.path) }
        }
        var scan = Scan()
        scan.cache.asked = cache.asked
        var evicted: Set<String> = []
        /// The note's text. Nil while iCloud has it (asked for once) or it can't be read, named in `evicted` or `unreadable`.
        func text(_ url: URL) -> String? {
            if Self.isEvicted(url) {
                evicted.insert(url.path)
                scan.evicted.append(url.lastPathComponent)
                if scan.cache.asked.insert(url.path).inserted { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
                return nil
            }
            guard let text = Self.read(url) else {
                scan.unreadable.append(url.lastPathComponent)
                return nil
            }
            return text
        }
        // A note that can't be read now keeps its last read.
        for url in Self.notes(in: tasksDirectory, recursive: false) where Self.taskNumber(url) != nil {
            let modified = Self.modified(url)
            var entry = cache.tasks[url.path].flatMap { $0.0 == modified ? $0 : nil }
            if entry == nil, let text = text(url) {
                if let item = Self.task(text, at: url, modified: modified) {
                    entry = (modified, item)
                } else {
                    scan.unreadable.append(url.lastPathComponent)
                }
            }
            if let entry = entry ?? cache.tasks[url.path] {
                scan.tasks.append(entry.1)
                scan.cache.tasks[url.path] = entry
            }
        }
        for url in Self.notes(in: filesDirectory, recursive: true) {
            let modified = Self.modified(url)
            let entry = cache.files[url.path].flatMap { $0.0 == modified ? $0 : nil }
                ?? text(url).map { (modified, Self.file($0, at: url, in: filesDirectory, modified: modified)) } ?? cache.files[url.path]
            if let entry {
                scan.files.append(entry.1)
                scan.cache.files[url.path] = entry
            }
        }
        for url in Self.notes(in: rolesDirectory, recursive: false) {
            let modified = Self.modified(url)
            let entry = cache.roles[url.path].flatMap { $0.0 == modified ? $0 : nil }
                ?? text(url).map { (modified, Self.role($0, at: url, modified: modified)) } ?? cache.roles[url.path]
            if let entry {
                scan.roles.append(entry.1)
                scan.cache.roles[url.path] = entry
            }
        }
        // Asked again once it's back, should iCloud evict it again.
        scan.cache.asked.formIntersection(evicted)
        return scan
    }

    /// A role note: its name is the note's, `color` and `line` in the front matter, the text in the body. Nil while it
    /// can't be read: the scan keeps its last read.
    static func role(at url: URL, modified: Date) -> RoleItem? {
        read(url).map { role($0, at: url, modified: modified) }
    }

    static func role(_ text: String, at url: URL, modified: Date) -> RoleItem {
        let note = FrontMatter(text)
        let name = url.deletingPathExtension().lastPathComponent
        return RoleItem(name: name, color: note.string("color").flatMap(LabelColor.init(stored:)) ?? LabelColor.automatic(name),
                        line: note.string("line") ?? "", text: note.body.trimmingCharacters(in: .whitespacesAndNewlines),
                        model: note.string("model").flatMap { $0.isEmpty ? nil : $0 }, effort: note.string("effort").flatMap { $0.isEmpty ? nil : $0 },
                        builtin: RoleItem.defaults.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame },
                        modified: modified, path: url.path)
    }

    /// 12 for `T-12.md`.
    static func taskNumber(_ url: URL) -> Int? {
        let name = url.deletingPathExtension().lastPathComponent
        return name.hasPrefix("T-") ? Int(name.dropFirst(2)) : nil
    }

    /// Nil for a note that isn't a task, or that can't be read now: HQ never writes an empty task note.
    static func task(at url: URL, modified: Date) -> TaskItem? {
        read(url).flatMap { task($0, at: url, modified: modified) }
    }

    static func task(_ text: String, at url: URL, modified: Date) -> TaskItem? {
        let name = url.deletingPathExtension().lastPathComponent
        guard let number = taskNumber(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let note = FrontMatter(text)
        let parent = note.string("parent").flatMap(TaskItem.key)
        return TaskItem(id: number, title: note.string("title") ?? heading(note.body) ?? name,
                        status: note.string("status").flatMap(TaskStatus.init(parsing:)) ?? .todo,
                        project: note.string("project").flatMap { $0.isEmpty ? nil : $0 },
                        tags: tags(note), parent: parent == number ? nil : parent,
                        order: note.string("order").flatMap(Double.init) ?? Double(number),
                        done: note.string("done").flatMap(NoteDate.parse),
                        doing: note.string("doing").flatMap(NoteDate.parse),
                        links: note.list("links").compactMap(URL.init(string:)),
                        related: note.list("related").compactMap(TaskItem.key).filter { $0 != number },
                        blocked: note.string("blocked") == "true", blockedReason: note.string("blocked_reason").flatMap { $0.isEmpty ? nil : $0 },
                        blockedBy: note.list("blocked_by").compactMap(TaskItem.key).filter { $0 != number },
                        after: note.list("after").compactMap(TaskItem.key).filter { $0 != number }, sessions: note.list("sessions"),
                        created: note.string("created").flatMap(NoteDate.parse) ?? modified, modified: modified,
                        body: note.body.trimmingCharacters(in: .newlines), path: url.path)
    }

    static func file(_ text: String, at url: URL, in directory: URL, modified: Date) -> FileItem {
        let relative = String(url.path.dropFirst(directory.path.count + 1))
        let note = FrontMatter(text)
        let name = url.deletingPathExtension().lastPathComponent
        // The user's convention: "2026-11-03 - Title.md".
        let dated = name.count > 13 && day(String(name.prefix(10))) != nil && name.dropFirst(10).hasPrefix(" - ")
        return FileItem(id: relative, title: note.string("title") ?? (dated ? String(name.dropFirst(13)) : name),
                        date: note.string("date").flatMap(day) ?? (dated ? day(String(name.prefix(10))) : nil) ?? modified,
                        modified: modified, status: note.string("status"), sessions: note.list("sessions"),
                        tasks: note.list("tasks").compactMap(TaskItem.key),
                        project: note.string("project").flatMap { $0.isEmpty ? nil : $0 }, tags: tags(note),
                        pinned: note.string("pinned") == "true", path: url.path)
    }

    /// A note's text, for the editor.
    static func body(at path: String) -> String {
        FrontMatter(read(URL(fileURLWithPath: path)) ?? "").body
    }
}
