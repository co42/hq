import CoreServices
import Foundation
import HQKit

/// HQ's folder in the Obsidian vault (PLAN.md §5): `hq/tasks/T-<n>.md`, any note under
/// `hq/files/` and the roles, `hq/roles/<Name>.md`. The notes are the truth; hq writes only the front matter keys it owns.
nonisolated struct Vault: Sendable {
    /// `<vault>/hq`.
    let root: URL
    var tasksDirectory: URL { root.appending(path: "tasks", directoryHint: .isDirectory) }
    var filesDirectory: URL { root.appending(path: "files", directoryHint: .isDirectory) }
    var rolesDirectory: URL { root.appending(path: "roles", directoryHint: .isDirectory) }
    /// Archived stories' notes (T-471): the scan reads `tasks/` alone, never this folder.
    var archiveDirectory: URL { tasksDirectory.appending(path: "archive", directoryHint: .isDirectory) }
    func liveURL(_ id: Int) -> URL { tasksDirectory.appending(path: "T-\(id).md") }
    func archivedURL(_ id: Int) -> URL { archiveDirectory.appending(path: "T-\(id).md") }

    init(vault: URL) {
        root = vault.resolvingSymlinksInPath().appending(path: "hq", directoryHint: .isDirectory)
    }

    /// Parsed notes by path, kept between scans so only changed files are read again.
    struct Cache: Sendable {
        var tasks: [String: (Date, TaskItem)] = [:]
        var files: [String: (Date, FileItem)] = [:]
        var roles: [String: (Date, RoleItem)] = [:]
        /// Evicted notes already asked of iCloud.
        var asked: Set<String> = []
    }

    /// What a scan read. `unreadable`: notes caught empty or mid-write; `evicted`: notes still in iCloud, downloading.
    /// Both keep their last read.
    struct Scan: Sendable {
        var tasks: [TaskItem] = []
        var files: [FileItem] = []
        var roles: [RoleItem] = []
        var cache = Cache()
        var unreadable: [String] = []
        var evicted: [String] = []
        /// What a migration did, for vault.log.
        var log: [String] = []
    }

    // MARK: Reading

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

    /// A scan that first moves the two lists' notes to one list (v16, T-471; PLAN.md §5), after a backup.
    func scanMigrating(_ cache: Cache, backups: URL, journal: URL) throws -> Scan {
        let current = try scan(cache)
        guard let moved = try moveToOneList(current, backups: backups, journal: journal) else { return current }
        var after = try scan(current.cache)
        after.log.append(moved)
        return after
    }

    /// The one-list move (v16, T-471): `list` goes from every note, the Backlog's todo top-level tasks become backlog, and
    /// the top-level tasks take one order, Tasks' first. Planned only once every task note was read (none in iCloud or
    /// mid-write), backed up, then the plan is written to `journal` before any note: a quit mid-run finishes the same plan
    /// at the next scan, and a note it can't write yet stays in it. What it did when it wrote notes, for vault.log.
    func moveToOneList(_ scan: Scan, backups: URL, journal: URL) throws -> String? {
        var plan: [Int: TaskMigration.OneList]
        if let data = try? Data(contentsOf: journal), let pending = try? JSONDecoder().decode([Int: TaskMigration.OneList].self, from: data) {
            plan = pending
        } else {
            guard scan.evicted.isEmpty, scan.unreadable.isEmpty else { return nil }
            plan = TaskMigration.oneList(scan.tasks.map {
                TaskMigration.ListedNote(id: $0.id, topLevel: $0.parent == nil, list: $0.listKey, status: $0.status.rawValue, order: $0.order)
            })
            guard !plan.isEmpty else { return nil }
            try backup(to: backups)
            try FileManager.default.createDirectory(at: journal.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(plan).write(to: journal, options: .atomic)
        }
        let total = plan.count
        for (id, change) in plan.sorted(by: { $0.key < $1.key }) {
            let url = tasksDirectory.appending(path: "T-\(id).md")
            guard FileManager.default.fileExists(atPath: url.path) else {
                plan[id] = nil
                continue
            }
            guard !Self.isEvicted(url), let text = Self.read(url), !text.isEmpty else { continue }
            var note = FrontMatter(text)
            if let status = change.status { note.set("status", status.rawValue) }
            if let order = change.order { note.set("order", Self.number(order)) }
            if note.has("list") { note.set("list", nil) }
            try write(note, to: url)
            plan[id] = nil
        }
        if plan.isEmpty {
            try? FileManager.default.removeItem(at: journal)
        } else {
            try JSONEncoder().encode(plan).write(to: journal, options: .atomic)
        }
        let line = "one list: moved \(total - plan.count) of \(total) task notes" + (plan.isEmpty ? "" : ", \(plan.count) wait for iCloud")
        FileHandle.standardError.write(Data("HQ: \(line)\n".utf8))
        return total > plan.count ? line : nil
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
        // Story was a status: such a note reads as a todo story.
        let story = note.string("status")?.trimmingCharacters(in: .whitespaces).lowercased() == "story"
        return TaskItem(id: number, title: note.string("title") ?? heading(note.body) ?? name,
                        status: note.string("status").flatMap(TaskStatus.init(parsing:)) ?? .todo,
                        type: note.string("type").flatMap(TaskType.init(parsing:)) ?? (story ? .story : nil),
                        project: note.string("project").flatMap { $0.isEmpty ? nil : $0 },
                        tags: tags(note), parent: parent == number ? nil : parent,
                        order: note.string("order").flatMap(Double.init) ?? Double(number),
                        // Review was a status: such a note reads as doing, its reason kept until the center has it.
                        review: note.string("status")?.trimmingCharacters(in: .whitespaces).lowercased() == "review" ? note.string("review") ?? "" : nil,
                        reviewBy: note.string("review_by"), reviewAt: note.string("review_at").flatMap(NoteDate.parse),
                        done: note.string("done").flatMap(NoteDate.parse),
                        doing: note.string("doing").flatMap(NoteDate.parse),
                        links: note.list("links").compactMap(URL.init(string:)),
                        related: note.list("related").compactMap(TaskItem.key).filter { $0 != number },
                        blocked: note.string("blocked") == "true", blockedReason: note.string("blocked_reason").flatMap { $0.isEmpty ? nil : $0 },
                        blockedBy: note.list("blocked_by").compactMap(TaskItem.key).filter { $0 != number },
                        after: note.list("after").compactMap(TaskItem.key).filter { $0 != number }, sessions: note.list("sessions"),
                        created: note.string("created").flatMap(NoteDate.parse) ?? modified, modified: modified,
                        body: note.body.trimmingCharacters(in: .newlines), path: url.path,
                        listKey: note.string("list").flatMap { $0.isEmpty ? nil : $0 })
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

    // MARK: Writing

    /// A note HQ can't read is never written over: it would take it for an empty one.
    enum Unreadable: LocalizedError {
        case note(String), folder(String)

        var errorDescription: String? {
            switch self {
            case .note(let path): "couldn't read \((path as NSString).lastPathComponent), so it wasn't written over"
            case .folder(let path): "couldn't list \(path)"
            }
        }
    }

    /// What's on disk of a note HQ is about to write: nothing for a new one. One that exists but can't be read throws, and
    /// so does an empty task note (still downloading, caught mid-write): a task note is never empty.
    static func existing(_ path: String, emptyIsFine: Bool = false) throws -> FrontMatter {
        guard FileManager.default.fileExists(atPath: path) else { return FrontMatter("") }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8), !text.isEmpty || emptyIsFine else { throw Unreadable.note(path) }
        return FrontMatter(text)
    }

    /// Writes hq's keys of a task, and its description. Other keys keep their text.
    func save(_ task: TaskItem) throws {
        guard let path = task.path else { return }
        var note = try Self.existing(path)
        note.set("title", task.title)
        note.set("status", task.status.rawValue)
        optional(&note, "type", task.type?.rawValue)
        optional(&note, "project", task.project)
        if !task.tags.isEmpty || note.has("tags") { note.set("tags", list: task.tags) }
        optional(&note, "parent", task.parent.map { "T-\($0)" })
        // One list since v16: the old `list` key goes once the task is written again; a live task has no `archived`.
        optional(&note, "list", nil)
        optional(&note, "archived", nil)
        note.set("order", Self.number(task.order))
        // Review was a status: its keys go once the task is written again.
        optional(&note, "review", nil)
        optional(&note, "review_by", nil)
        optional(&note, "review_at", nil)
        optional(&note, "done", task.status == .done ? task.done.map(NoteDate.minute) : nil)
        optional(&note, "doing", task.status == .doing ? task.doing.map(NoteDate.minute) : nil)
        if !task.links.isEmpty || note.has("links") { note.set("links", list: task.links.map(\.absoluteString)) }
        if !task.related.isEmpty || note.has("related") { note.set("related", list: task.related.map { "T-\($0)" }) }
        note.set("blocked", flag: task.blocked)
        optional(&note, "blocked_reason", task.blocked ? task.blockedReason : nil)
        keys(&note, "blocked_by", task.blockedBy)
        keys(&note, "after", task.after)
        if !task.sessions.isEmpty || note.has("sessions") { note.set("sessions", list: task.sessions) }
        if !note.has("created") { note.set("created", Self.dayString(task.created)) }
        note.body = task.body.isEmpty ? "" : task.body + "\n"
        try write(note, to: URL(fileURLWithPath: path))
    }

    /// A list of task keys, set while it has one, removed when it's empty.
    private func keys(_ note: inout FrontMatter, _ key: String, _ ids: [Int]) {
        if !ids.isEmpty { note.set(key, list: ids.map { "T-\($0)" }) } else if note.has(key) { note.set(key, nil) }
    }

    /// A key set while it has a value, removed when it has none.
    private func optional(_ note: inout FrontMatter, _ key: String, _ value: String?) {
        if let value, !value.isEmpty { note.set(key, value) } else if note.has(key) { note.set(key, nil) }
    }

    /// A new task note, `T-<highest + 1>.md`, or the task's own id when higher: one a deleted task's links still name isn't
    /// given again (2026-11-10).
    func create(_ task: TaskItem) throws -> TaskItem {
        try FileManager.default.createDirectory(at: tasksDirectory, withIntermediateDirectories: true)
        let numbers = Self.notes(in: tasksDirectory, recursive: false).compactMap { Int($0.deletingPathExtension().lastPathComponent.dropFirst(2)) }
        var item = task
        item.id = max((numbers.max() ?? 0) + 1, task.id)
        item.path = tasksDirectory.appending(path: "T-\(item.id).md").path
        try save(item)
        return item
    }

    /// Writes hq's keys of a file note: its title, status, sessions, tasks, project, tags and pin.
    func save(_ file: FileItem) throws {
        guard let path = file.path else { return }
        var note = try Self.existing(path, emptyIsFine: true)
        note.set("title", file.title)
        if !note.has("date") { note.set("date", Self.dayString(file.date)) }
        if let status = file.status { note.set("status", status) }
        if !file.sessions.isEmpty || note.has("sessions") { note.set("sessions", list: file.sessions) }
        if !file.tasks.isEmpty || note.has("tasks") { note.set("tasks", list: file.tasks.map { "T-\($0)" }) }
        optional(&note, "project", file.project)
        if !file.tags.isEmpty || note.has("tags") { note.set("tags", list: file.tags) }
        if file.pinned || note.has("pinned") { note.set("pinned", flag: file.pinned) }
        try write(note, to: URL(fileURLWithPath: path))
    }

    /// A new note, named as the user names them: "2026-11-03 - Title.md".
    func create(_ file: FileItem, body: String) throws -> FileItem {
        try FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        let safe = file.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
        var name = "\(Self.dayString(file.date)) - \(safe).md"
        var n = 2
        while FileManager.default.fileExists(atPath: filesDirectory.appending(path: name).path) {
            name = "\(Self.dayString(file.date)) - \(safe) \(n).md"
            n += 1
        }
        var item = file
        item.id = name
        item.path = filesDirectory.appending(path: name).path
        try write(FrontMatter(lines: [], body: body.isEmpty ? "# \(file.title)\n" : body), to: URL(fileURLWithPath: item.path!))
        try save(item)
        return item
    }

    /// The body of a note, keeping its front matter.
    func saveBody(_ body: String, at path: String) throws {
        var note = try Self.existing(path, emptyIsFine: true)
        note.body = body
        try write(note, to: URL(fileURLWithPath: path))
    }

    /// Writes hq's keys of a role, `color`, `line`, `model` and `effort`, and its text. Other keys keep their text.
    func save(_ role: RoleItem) throws {
        guard let path = role.path else { return }
        var note = try Self.existing(path, emptyIsFine: true)
        note.set("color", role.color.rawValue)
        optional(&note, "line", role.line)
        optional(&note, "model", role.model ?? "")
        optional(&note, "effort", role.effort ?? "")
        note.body = role.text.isEmpty ? "" : role.text + "\n"
        try write(note, to: URL(fileURLWithPath: path))
    }

    /// A new role note, `<Name>.md`, never over one that has the name.
    func create(_ role: RoleItem) throws -> RoleItem {
        try FileManager.default.createDirectory(at: rolesDirectory, withIntermediateDirectories: true)
        var item = role
        let path = rolesDirectory.appending(path: "\(role.name).md").path
        guard !FileManager.default.fileExists(atPath: path) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: "a role note \(role.name).md is there already"])
        }
        item.path = path
        try save(item)
        return item
    }

    /// A renamed role: its note moves to `<new name>.md`, then takes the role's keys.
    func rename(_ role: RoleItem, from path: String) throws -> RoleItem {
        let target = rolesDirectory.appending(path: "\(role.name).md").path
        if target != path {
            if target.lowercased() == path.lowercased() {
                // A change of case alone: through a name of its own, as the disk ignores case.
                let step = path + ".renaming"
                try FileManager.default.moveItem(atPath: path, toPath: step)
                try FileManager.default.moveItem(atPath: step, toPath: target)
            } else {
                try FileManager.default.moveItem(atPath: path, toPath: target)
            }
        }
        var item = role
        item.path = target
        try save(item)
        return item
    }

    /// Whether the roles folder has a note by this name, or iCloud is still bringing one (`.<Name>.md.icloud`).
    func hasRoleNote(_ name: String) -> Bool {
        let names = Set(((try? FileManager.default.contentsOfDirectory(atPath: rolesDirectory.path)) ?? []).map { $0.lowercased() })
        return names.contains("\(name).md".lowercased()) || names.contains(".\(name).md.icloud".lowercased())
    }

    // MARK: The Archive (T-471)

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

    // MARK: Migration

    /// Zips `hq/tasks` into `backups`, as `tasks-<date>.zip`; throws unless the zip is there.
    func backup(to backups: URL) throws {
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        var zip = backups.appending(path: "tasks-\(NoteDate.minute(.now).replacingOccurrences(of: ":", with: "")).zip")
        var n = 2
        while FileManager.default.fileExists(atPath: zip.path) {
            zip = backups.appending(path: "tasks-\(NoteDate.minute(.now).replacingOccurrences(of: ":", with: ""))-\(n).zip")
            n += 1
        }
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", tasksDirectory.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0, FileManager.default.fileExists(atPath: zip.path) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "the tasks backup failed; nothing was migrated"])
        }
    }

    private func write(_ note: FrontMatter, to url: URL) throws {
        let text = note.text
        if (try? String(contentsOf: url, encoding: .utf8)) == text { return }
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    // MARK: Helpers

    static func notes(in directory: URL, recursive: Bool) -> [URL] {
        let files = FileManager.default
        guard recursive else {
            return ((try? files.contentsOfDirectory(atPath: directory.path)) ?? [])
                .map { directory.appending(path: $0) }
                .filter { $0.pathExtension == "md" && !isConflictCopy($0) }
        }
        // Relative paths, joined to `directory`: the enumerator's URLs can spell it another way (/private/tmp).
        let walker = files.enumerator(atPath: directory.path)
        return (walker?.allObjects as? [String] ?? [])
            .filter { !$0.split(separator: "/").contains { $0.hasPrefix(".") } }
            .map { directory.appending(path: $0) }
            .filter { $0.pathExtension == "md" && !isConflictCopy($0) }
    }

    /// iCloud's conflict copies ("T-12 2.md") are never indexed twice.
    private static func isConflictCopy(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent
        return name.range(of: #"^T-\d+ \d+$"#, options: .regularExpression) != nil
    }

    static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private static func tags(_ note: FrontMatter) -> [String] {
        var seen = Set<String>()
        return note.list("tags").map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func heading(_ body: String) -> String? {
        body.components(separatedBy: "\n").first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) }
    }

    static func day(_ text: String) -> Date? { NoteDate.parse(String(text.prefix(10))) }

    static func dayString(_ date: Date) -> String { NoteDate.day(date) }

    private static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}

/// Calls back on the main queue when anything under a directory changes (FSEvents).
final class VaultWatcher {
    private var stream: FSEventStreamRef?
    private let changed: () -> Void

    init?(_ directory: URL, changed: @escaping () -> Void) {
        self.changed = changed
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<VaultWatcher>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.changed() }
        }
        guard let stream = FSEventStreamCreate(nil, callback, &context, [directory.path] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3,
                                               FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer)) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    isolated deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
