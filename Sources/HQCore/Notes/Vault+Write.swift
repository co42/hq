import CoreServices
import Foundation
import HQKit

nonisolated extension Vault {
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
        optional(&note, "project", task.project)
        if !task.tags.isEmpty || note.has("tags") { note.set("tags", list: task.tags) }
        optional(&note, "parent", task.parent.map { "T-\($0)" })
        // A live task has no `archived`.
        optional(&note, "archived", nil)
        note.set("order", Self.number(task.order))
        optional(&note, "done", task.status == .done ? task.done.map(NoteDate.minute) : nil)
        optional(&note, "doing", task.status == .doing ? task.doing.map(NoteDate.minute) : nil)
        optional(&note, "todo", task.status == .todo ? task.todo.map(NoteDate.minute) : nil)
        optional(&note, "backlog", task.status == .backlog ? task.backlog.map(NoteDate.minute) : nil)
        if !task.links.isEmpty || note.has("links") { note.set("links", list: task.links.map(\.absoluteString)) }
        if !task.related.isEmpty || note.has("related") { note.set("related", list: task.related.map { "T-\($0)" }) }
        note.set("blocked", flag: task.blocked)
        optional(&note, "blocked_reason", task.blocked ? task.blockedReason : nil)
        keys(&note, "blocked_by", task.blockedBy)
        keys(&note, "after", task.after)
        if !task.sessions.isEmpty || note.has("sessions") { note.set("sessions", list: task.sessions) }
        // Kept as written while it reads as the task's, an older note's day too.
        if note.string("created").flatMap(NoteDate.parse) != task.created { note.set("created", NoteDate.minute(task.created)) }
        note.body = task.body.isEmpty ? "" : task.body + "\n"
        try write(note, to: URL(fileURLWithPath: path))
    }

    /// A list of task keys, set while it has one, removed when it's empty.
    private func keys(_ note: inout FrontMatter, _ key: String, _ ids: [Int]) {
        if !ids.isEmpty { note.set(key, list: ids.map { "T-\($0)" }) } else if note.has(key) { note.set(key, nil) }
    }

    /// A key set while it has a value, removed when it has none.
    func optional(_ note: inout FrontMatter, _ key: String, _ value: String?) {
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
}
