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

extension AppModel {
    func setFileLabels(_ id: FileItem.ID, project: String?? = nil, tags: [String]? = nil, pinned: Bool? = nil) {
        changeFile(id, pinned != nil ? (pinned! ? "Pin" : "Unpin") : tags != nil ? "Change Tags" : "Set Project") { file in
            if let project { file.project = project.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
            if let tags { file.tags = Self.cleanTags(tags) }
            if let pinned { file.pinned = pinned }
        }
    }

    func setArtifactLabels(_ id: URL, project: String?? = nil, tags: [String]? = nil, pinned: Bool? = nil) {
        guard let index = artifacts.firstIndex(where: { $0.id == id }) else { return }
        let old = artifacts[index]
        var new = old
        if let project { new.project = project.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        if let tags { new.tags = Self.cleanTags(tags) }
        if let pinned { new.pinned = pinned }
        guard new != old else { return }
        artifacts[index] = new
        registerUndo(pinned != nil ? (pinned! ? "Pin" : "Unpin") : tags != nil ? "Change Tags" : "Set Project") { model in
            if let index = model.artifacts.firstIndex(where: { $0.id == id }) { model.artifacts[index] = old }
        }
    }

    /// Tags without `#`, blanks or repeats.
    static func cleanTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

extension AppModel {
    /// The page's search, the section's or Pinned Only narrows Files and Artifacts.
    var filesFiltered: Bool { !search.isEmpty || !filesSearch.isEmpty || pinnedOnly }

    /// New File… (⌃⌘N): its own small sheet, over what's open, as New Task….
    func beginNewFile() {
        guard modal != .newFile else { return }
        showWindow()
        open(.newFile, push: modal != nil)
    }

    /// File › Import Artifact…: its own small sheet, over what's open.
    func beginImport() {
        guard modal != .importArtifact else { return }
        showWindow()
        open(.importArtifact, push: modal != nil)
    }

    /// A new note by its title, opened in its modal to write in: over the item New File… was asked from, else from the page,
    /// its row selected there.
    func newFile(title: String) {
        guard let file = addFile(title: title, project: shownProject) else { return }
        pinnedOnly = false
        filesSearch = ""
        if modal == nil { show(onPage: .file(file.id)) }
        open(.file(file.id), push: modal != nil)
        beginFileEdit(file.id)
    }

    /// An artifact Import Artifact… added: from the page, its row selected and in view.
    func show(imported artifact: ArtifactItem) {
        guard modal == nil else { return }
        pinnedOnly = pinnedOnly && artifact.pinned
        show(onPage: .artifact(artifact.id))
    }

    /// A file's or an artifact's row selected: Files and Artifacts unfolds and the page brings the row into view.
    private func show(onPage route: ModalRoute) {
        folded.remove(.files)
        selectedItem = route.selectionKey
        selectSection(.files)
        scrollTarget = route.selectionKey
    }

    /// A claude.ai artifact's link, without its share key and fragment; nil for anything else.
    nonisolated static func artifactURL(_ raw: String) -> URL? {
        guard var parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), parts.scheme == "https",
              parts.host == "claude.ai", parts.path.contains("/artifact/") else { return nil }
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    /// Adds an artifact HQ didn't capture; the same link again renames it, dates it and links the task.
    @discardableResult
    func importArtifact(_ url: URL, title: String, published: Date? = nil, task: Int? = nil) -> ArtifactItem {
        if let index = artifacts.firstIndex(where: { $0.id == url }) {
            if !title.isEmpty { artifacts[index].title = title }
            if let published { artifacts[index].published = published }
            if let task, !artifacts[index].tasks.contains(task) { artifacts[index].tasks.append(task) }
            return artifacts[index]
        }
        var artifact = ArtifactItem(id: url, title: title.isEmpty ? url.lastPathComponent : title, session: nil,
                                    published: published ?? .now, tasks: task.map { [$0] } ?? [])
        artifact.project = project(ofTask: task)
        artifacts.append(artifact)
        adoptArtifactLinks(only: [url])
        return artifacts.first { $0.id == url } ?? artifact
    }

    /// What a file's or an artifact's row shows.
    struct ListedItem {
        var project: String?
        var tags: [String] = []
        var pinned = false
        var date = Date.distantPast
    }

    func listed(_ route: ModalRoute) -> ListedItem {
        switch route {
        case .file(let id):
            guard let file = file(id) else { return ListedItem() }
            return ListedItem(project: file.project, tags: file.tags, pinned: file.pinned, date: file.modified)
        case .artifact(let url):
            guard let artifact = artifacts.first(where: { $0.id == url }) else { return ListedItem() }
            return ListedItem(project: artifact.project, tags: artifact.tags, pinned: artifact.pinned, date: artifact.published)
        default:
            return ListedItem()
        }
    }

    /// Files for the section: pinned first, then the newest; the searches and Pinned Only apply, and the put away leave.
    var listedFiles: [FileItem] { fileLists.kept }

    var listedArtifacts: [ArtifactItem] { artifactLists.kept }

    /// A card's files, the searches and Pinned Only applied: those it lists, and those put away, which its foot shows (T-1040).
    var fileLists: (kept: [FileItem], away: [FileItem]) {
        let away = putAway
        let items = inShownProjects(files) { $0.file($1) }.filter { (!pinnedOnly || $0.pinned) && (search.isEmpty || $0.searchText.localizedStandardContains(search))
            && (filesSearch.isEmpty || $0.title.localizedStandardContains(filesSearch)) }
            .sorted { ($0.pinned ? 1 : 0, $0.modified) > ($1.pinned ? 1 : 0, $1.modified) }
        return (items.filter { !away($0.tasks, $0.pinned) }, items.filter { away($0.tasks, $0.pinned) })
    }

    var artifactLists: (kept: [ArtifactItem], away: [ArtifactItem]) {
        let away = putAway
        let items = inShownProjects(artifacts) { $0.artifact($1) }.filter { (!pinnedOnly || $0.pinned) && (search.isEmpty || $0.searchText.localizedStandardContains(search))
            && (filesSearch.isEmpty || $0.title.localizedStandardContains(filesSearch)) }
            .sorted { ($0.pinned ? 1 : 0, $0.published) > ($1.pinned ? 1 : 0, $1.published) }
        return (items.filter { !away($0.tasks, $0.pinned) }, items.filter { away($0.tasks, $0.pinned) })
    }

    /// Put away (T-776): a file or an artifact whose tasks have all left the list, archived or deleted, leaves the card's
    /// rows for its foot, "22 archived · Show" (T-1040). Pinned ones and ones with no task stay; a search finds every one;
    /// nothing leaves before the vault's first read.
    var putAway: (_ tasks: [Int], _ pinned: Bool) -> Bool {
        guard search.isEmpty, filesSearch.isEmpty, !vaultLoading else { return { _, _ in false } }
        let listed = Set(tasks.map(\.id))
        return { ids, pinned in !pinned && !ids.isEmpty && !ids.contains(where: listed.contains) }
    }

    func setProject(of route: ModalRoute, _ project: String?) {
        switch route {
        case .file(let id): setFileLabels(id, project: .some(project))
        case .artifact(let url): setArtifactLabels(url, project: .some(project))
        default: break
        }
    }

    func setPinned(_ route: ModalRoute, _ pinned: Bool) {
        switch route {
        case .file(let id): setFileLabels(id, pinned: pinned)
        case .artifact(let url): setArtifactLabels(url, pinned: pinned)
        default: break
        }
    }
}

extension AppModel {
    /// Edit (⌘E) on a file: its markdown in the editor.
    func beginFileEdit(_ id: FileItem.ID) {
        guard let body = fileBody(id) else {
            Task { await loadFileBody(id); if fileBody(id) != nil { beginFileEdit(id) } }
            return
        }
        fileDraftBase = body
        fileDraft = fileDraftBase
        editingFile = id
    }
}
