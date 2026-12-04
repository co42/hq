import AppKit
import HQKit

extension AppModel {
    // MARK: Files

    /// A note named by its date and title, linked to the session that wrote it and to a task.
    @discardableResult
    func addFile(title: String, body: String = "", session: String? = nil, task: Int? = nil, project: String? = nil,
                 date: Date = .now) -> FileItem? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        var item = FileItem(id: "\(Vault.dayString(date)) - \(title).md", title: title, date: date, modified: .now,
                            sessions: session.map { [$0] } ?? [], tasks: task.map { [$0] } ?? [])
        // A note for a task is in the task's project.
        item.project = self.project(ofTask: task) ?? project
        if let vault {
            do {
                item = try vault.create(item, body: body)
            } catch {
                report { throw error }
                return nil
            }
        } else {
            fileDrafts[item.id] = body.isEmpty ? "# \(title)\n" : body
        }
        if let path = item.path { diskTexts[path] = DiskText(text: body.isEmpty ? "# \(title)\n" : body, version: .now) }
        wrote(item.path)
        files.append(item)
        return item
    }

    func changeFile(_ id: FileItem.ID, _ action: String, _ change: (inout FileItem) -> Void) {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return }
        let old = files[index]
        var new = old
        change(&new)
        let fields = FileItem.noteFields.filter { $0.differs(old, new) }
        guard !fields.isEmpty else { return }
        files[index] = new
        registerUndo(action) { model in model.changeFile(id, action) { ItemField.undo(fields, from: old, into: &$0) } }
    }

    /// Delete on a file: its note goes to the Trash; Undo brings it back. A note that stays keeps its row (`tell`: an alert).
    @discardableResult
    func deleteFile(_ id: FileItem.ID, tell: Bool = true) -> NoteStayed? {
        guard let file = file(id) else { return nil }
        let trashed: URL?
        do {
            trashed = try trash(file.path)
        } catch {
            if tell { tellNoteStayed("“\(file.title)”", error, stays: "Files") }
            return error
        }
        files.removeAll { $0.id == id }
        leaveModal { $0 == .file(id) }
        registerUndo("Delete File") { model in
            model.untrash(trashed, to: file.path)
            if !model.files.contains(where: { $0.id == id }) { model.files.append(file) }
            model.registerUndo("Delete File") { $0.deleteFile(id) }
        }
        return nil
    }

    func file(_ id: FileItem.ID?) -> FileItem? {
        id.flatMap { id in files.first { $0.id == id } }
    }

    /// A file by its path under hq/files, its full path, or its name (with or without `.md`).
    func file(ref: String) -> FileItem? {
        var name = ref.hasPrefix("hq/files/") ? String(ref.dropFirst(9)) : ref
        if !name.hasSuffix(".md") && !files.contains(where: { $0.id == name }) { name += ".md" }
        return files.first { $0.id == name || $0.path == ref || ($0.path?.hasSuffix("/" + name) ?? false) }
    }

    /// The note's markdown, without its front matter.
    /// Nil until `loadFileBody` has read it.
    func fileBody(_ id: FileItem.ID) -> String? {
        if let path = files.first(where: { $0.id == id })?.path { return diskTexts[path]?.text }
        return fileDrafts[id] ?? "# \(files.first { $0.id == id }?.title ?? "")\n\nSample text.\n"
    }

    /// The note parsed and measured for the viewer, once per change of its text (T-460). A short note at once; a long one
    /// off the main thread, its last version (or nil) shown meanwhile.
    func fileMarkdown(_ id: FileItem.ID) -> [ViewerBlock]? {
        _ = notesPrepared
        guard let text = fileBody(id) else { return nil }
        let prepared = preparedNotes[id]
        if let prepared, prepared.text == text { return prepared.blocks }
        if text.utf8.count < Self.notePreparedAtOnce {
            let blocks = ViewerBlock.prepare(Markdown.blocks(text), style: .current)
            keepPrepared(id, text, blocks)
            return blocks
        }
        if !preparingNotes.contains(id) {
            preparingNotes.insert(id)
            let style = MarkdownTableLayout.Style.current
            Task {
                let blocks = await Task.detached(priority: .userInitiated) { ViewerBlock.prepare(Markdown.blocks(text), style: style) }.value
                preparingNotes.remove(id)
                keepPrepared(id, text, blocks)
                notesPrepared += 1
            }
        }
        return prepared?.blocks
    }

    /// Notes longer than this, in bytes, are prepared off the main thread (about 10 ms of parsing).
    static let notePreparedAtOnce = 16_000

    /// The last few notes shown stay prepared.
    private func keepPrepared(_ id: FileItem.ID, _ text: String, _ blocks: [ViewerBlock]) {
        if preparedNotes[id] == nil, preparedNotes.count >= 4, let other = preparedNotes.keys.first { preparedNotes[other] = nil }
        preparedNotes[id] = (text, blocks)
    }

    /// The note's text for a CLI call, which waits for its reply on the main thread: what's in, else read now.
    func fileBodyNow(_ id: FileItem.ID) -> String {
        if let text = fileBody(id) { return text }
        guard let path = files.first(where: { $0.id == id })?.path else { return "" }
        return Vault.body(at: path) // io: ok a CLI call waits for its reply on the main thread
    }

    /// Reads the note in the background: again when it changed on disk since, or always (`fresh`) before a merge.
    func loadFileBody(_ id: FileItem.ID, fresh: Bool = false) async {
        guard let file = files.first(where: { $0.id == id }), let path = file.path else { return }
        await readDiskText(path, version: fresh ? .now : file.modified, read: Vault.body(at:))
    }

    /// A saved edit: the note's markdown, with Undo.
    func editFileBody(_ id: FileItem.ID, _ body: String, action: String = "Edit File") {
        guard let old = fileBody(id), body != old, let index = files.firstIndex(where: { $0.id == id }) else { return }
        saveFileBody(id, body)
        files[index].modified = .now
        registerUndo(action) { $0.editFileBody(id, old, action: action) }
    }

    /// A checkbox ticked in a file's rendered view.
    func toggleFileCheckbox(_ id: FileItem.ID, at index: Int) {
        guard let body = fileBody(id), let toggled = Markdown.toggleTask(body, at: index) else { return }
        editFileBody(id, toggled, action: "Tick Checkbox")
    }

    /// The markdown written back, keeping the front matter.
    func saveFileBody(_ id: FileItem.ID, _ body: String) {
        guard let path = files.first(where: { $0.id == id })?.path else {
            fileDrafts[id] = body
            return
        }
        diskTexts[path] = DiskText(text: body, version: .now)
        guard let vault else { return }
        writeNote(path) { try vault.saveBody(body, at: path) }
    }
}
