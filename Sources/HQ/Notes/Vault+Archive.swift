import CoreServices
import Foundation
import HQKit

nonisolated extension Vault {
    /// Moves a story's notes to the Archive's folder, its top note first given `archived:` with the time; their index
    /// entries, each with its note's date once moved. Off the main thread, on the note writer.
    func archive(story: TaskItem, under: [TaskItem], at date: Date) throws -> [ArchiveIndex.Entry] {
        try FileManager.default.createDirectory(at: archiveDirectory, withIntermediateDirectories: true)
        var entries: [ArchiveIndex.Entry] = []
        for task in [story] + under {
            let from = liveURL(task.id), to = archivedURL(task.id)
            guard FileManager.default.fileExists(atPath: from.path) else { continue }
            if task.id == story.id {
                var note = try Self.existing(from.path)
                note.set("archived", NoteDate.minute(date))
                try write(note, to: from)
            }
            if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
            try FileManager.default.moveItem(at: from, to: to)
            entries.append(ArchiveIndex.Entry(id: task.id, root: story.id, parent: task.id == story.id ? nil : task.parent, title: task.title,
                                              status: task.status, project: task.project, tags: task.tags, done: task.done,
                                              archived: date, modified: Self.modified(to)))
        }
        return entries
    }

    /// Archived notes, read where they are (iCloud asked for them all first), each with the path it takes back.
    func readArchived(_ ids: [Int]) -> [TaskItem] {
        let urls = ids.map(archivedURL)
        for url in urls where Self.isEvicted(url) { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        return urls.compactMap { url in
            guard var item = Self.task(at: url, modified: Self.modified(url)) else { return nil }
            item.path = liveURL(item.id).path
            return item
        }
    }

    /// A project renamed, merged or deleted (T-863): archived notes change their `project` key where they are, nothing else.
    func setArchivedProject(_ ids: [Int], to project: String?) throws {
        for id in ids {
            let url = archivedURL(id)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            var note = try Self.existing(url.path)
            optional(&note, "project", project)
            try write(note, to: url)
        }
    }

    /// Archived notes' links to these artifacts, share key aside, leave their `links:`: which task had which (T-1029).
    func adoptArchivedArtifactLinks(_ artifacts: Set<URL>) -> [URL: [Int]] {
        var adopted: [URL: [Int]] = [:]
        for url in Self.notes(in: archiveDirectory, recursive: false) {
            guard let id = Self.taskNumber(url), !Self.isEvicted(url),
                  let text = try? String(contentsOf: url, encoding: .utf8), text.contains("claude.ai/") else { continue }
            var note = FrontMatter(text)
            let links = note.list("links")
            let moved = links.compactMap { link in AppModel.artifactURL(link).flatMap { artifacts.contains($0) ? (link, $0) : nil } }
            guard !moved.isEmpty else { continue }
            note.set("links", list: links.filter { link in !moved.contains { $0.0 == link } })
            guard (try? write(note, to: url)) != nil else { continue }
            for (_, artifact) in moved { adopted[artifact, default: []].append(id) }
        }
        return adopted
    }

    /// Moves an archived note back to the list's folder; the story's top note drops its `archived:` key.
    func unarchive(_ id: Int, top: Bool) throws {
        let from = archivedURL(id), to = liveURL(id)
        guard FileManager.default.fileExists(atPath: from.path) else { return }
        if top {
            var note = try Self.existing(from.path)
            note.set("archived", nil)
            try write(note, to: from)
        }
        try FileManager.default.moveItem(at: from, to: to)
    }

    /// The Archive's notes as index entries, read from the notes: those `known` already, at the same date, aren't read
    /// again; a note iCloud evicted keeps its known entry. For a missing index, or one a note changed under.
    func archiveEntries(known: [ArchiveIndex.Entry]) -> [ArchiveIndex.Entry] {
        let byID = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var read: [ArchiveIndex.Entry] = []
        var archivedAt: [Int: Date] = [:]
        for url in Self.notes(in: archiveDirectory, recursive: false) {
            guard let id = Self.taskNumber(url) else { continue }
            let modified = Self.modified(url)
            if let entry = byID[id], abs(entry.modified.timeIntervalSince(modified)) < 1 {
                read.append(entry)
                continue
            }
            guard !Self.isEvicted(url), let text = Self.read(url), let item = Self.task(text, at: url, modified: modified) else {
                if let entry = byID[id] { read.append(entry) } else { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
                continue
            }
            if let date = FrontMatter(text).string("archived").flatMap(NoteDate.parse) { archivedAt[id] = date }
            read.append(ArchiveIndex.Entry(id: id, root: id, parent: item.parent, title: item.title, status: item.status, project: item.project,
                                           tags: item.tags, done: item.done, archived: archivedAt[id] ?? modified, modified: modified))
        }
        var entries = ArchiveIndex.rebuilt(read)
        // A task under a story takes the story's archived date.
        let stories = Dictionary(entries.filter { $0.id == $0.root }.map { ($0.id, archivedAt[$0.id] ?? $0.archived) }, uniquingKeysWith: { a, _ in a })
        for index in entries.indices where entries[index].id != entries[index].root {
            if let date = stories[entries[index].root] { entries[index].archived = date }
        }
        return entries
    }

    func write(_ note: FrontMatter, to url: URL) throws {
        let text = note.text
        if (try? String(contentsOf: url, encoding: .utf8)) == text { return }
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
