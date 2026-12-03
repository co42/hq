import AppKit
import HQKit

/// Tasks and files: notes in the vault. Every change to `tasks` or `files` writes hq's keys of
/// the notes that changed (AppModel's didSet); a rescan after FSEvents brings in other edits.
extension AppModel {
    // MARK: Vault

    /// The vault: HQ_VAULT, else Obsidian's iCloud vault. A test run uses only HQ_VAULT.
    static func resolveVault() -> Vault? {
        if let path = ProcessInfo.processInfo.environment["HQ_VAULT"], !path.isEmpty {
            return Vault(vault: URL(fileURLWithPath: path))
        }
        guard !Store.isOverridden else { return nil }
        let chosen = Prefs.defaults.string(forKey: "vault.path")
        let notes = URL(fileURLWithPath: ((chosen ?? SetupStatus.defaultVault) as NSString).expandingTildeInPath)
        return FileManager.default.fileExists(atPath: notes.path) ? Vault(vault: notes) : nil
    }

    /// Reads nothing on the main thread: the window comes up at once, Tasks and Files loading until the first scan is in.
    func startVault() {
        guard let vault else { return }
        setup.vaultPath = vault.root.deletingLastPathComponent().path
        vaultRead = false
        vaultDownloading = 0
        ArchiveStore.shared.use(file: Store.directory.appending(path: "archive.json"), vault: vault)
        vaultWatcher = VaultWatcher(vault.root) { [weak self] in self?.rescanVault() }
        rescanVault()
    }

    /// What Tasks and Files say while the vault loads: what they wait for.
    func loadingTitle(_ kind: String) -> String {
        switch vaultDownloading {
        case 0: "Loading \(kind)…"
        case 1: "Downloading 1 note from iCloud…"
        default: "Downloading \(vaultDownloading) notes from iCloud…"
        }
    }

    /// Each scan first moves the two lists' notes to one list, once, after a backup (PLAN.md §5).
    func rescanVault() {
        guard let vault else { return }
        guard !vaultScanning else {
            vaultRescanAgain = true
            return
        }
        vaultScanning = true
        let cache = vaultCache
        let backups = Store.backups, journal = Store.oneListJournal
        let started = Date.now
        Task {
            let scanned = await Task.detached { Result { try vault.scanMigrating(cache, backups: backups, journal: journal) } }.value
            guard case .success(let result) = scanned else {
                // Nothing changes: the tasks and files stay as last read, and nothing is written over.
                if problem != .vaultUnreadable {
                    if case .failure(let error) = scanned { AppLog.write("vault: \(error.localizedDescription); kept what HQ had", to: "vault.log") }
                    problem = .vaultUnreadable
                }
                vaultScanning = false
                try? await Task.sleep(for: .seconds(5))
                rescanVault()
                return
            }
            if problem == .vaultUnreadable { problem = nil }
            for line in result.log { AppLog.write("vault: \(line)", to: "vault.log") }
            vaultCache = result.cache
            // A note HQ wrote after the scan began: the scan read it too early, HQ's copy is newer.
            let recent = Set(vaultWrites.filter { $0.value >= started }.keys).union(pendingWrites.keys)
            let tasks = Dictionary(
                (result.tasks.filter { !recent.contains($0.path ?? "") } + self.tasks.filter { recent.contains($0.path ?? "") }).map { ($0.id, $0) },
                uniquingKeysWith: { _, mine in mine }).values.sorted { $0.id < $1.id }
            let files = Dictionary(
                (result.files.filter { !recent.contains($0.path ?? "") } + self.files.filter { recent.contains($0.path ?? "") }).map { ($0.id, $0) },
                uniquingKeysWith: { _, mine in mine }).values.sorted { $0.id < $1.id }
            let roles = Dictionary(
                (result.roles.filter { !recent.contains($0.path ?? "") } + self.roles.filter { recent.contains($0.path ?? "") }).map { ($0.name.lowercased(), $0) },
                uniquingKeysWith: { _, mine in mine }).values.map { $0 }
            LaunchLog.mark("vault")
            readingVault = true
            if self.tasks != tasks { self.tasks = tasks }
            givenHighestKey = tasks.map(\.id).max() ?? 0
            if self.files != files { self.files = files }
            if Set(self.roles) != Set(roles) {
                self.roles = roles
                sortRoles()
            }
            readingVault = false
            if vaultDownloading == 0, !result.evicted.isEmpty {
                AppLog.write("vault: \(result.evicted.count) notes were in iCloud only; asked for them", to: "vault.log")
            }
            if vaultDownloading != result.evicted.count { vaultDownloading = result.evicted.count }
            if !vaultRead { vaultRead = true }
            if !vaultLoading { LaunchLog.mark("loaded") }
            writeShippedRoles()
            vaultWrites = vaultWrites.filter { $0.value >= started }
            vaultScanning = false
            migrateReviews()
            migrateLabelColors()
            adoptArtifactLinks()
            adoptArchivedArtifactLinks()
            fillDoingFromLog()
            repairContinuedSessions()
            // A session whose tasks are still in iCloud isn't empty.
            if !vaultLoading { forgetEmptySessions() }
            // A note read too early (mid-write) keeps its last read: read it again soon. So does one still coming from iCloud.
            let unreadable = Set(result.unreadable)
            if unreadable != vaultUnreadable {
                if !unreadable.isEmpty { AppLog.write("vault: couldn't read \(unreadable.sorted().joined(separator: ", ")); kept their last read, trying again", to: "vault.log") }
                vaultUnreadable = unreadable
            }
            if vaultRescanAgain {
                vaultRescanAgain = false
                rescanVault()
            } else if !unreadable.isEmpty || !result.evicted.isEmpty {
                try? await Task.sleep(for: .seconds(3))
                rescanVault()
            }
        }
    }

    /// Writes the notes whose hq keys changed. New and removed notes go through their own calls.
    func persistTasks(from old: [TaskItem]) {
        guard let vault, !readingVault else { return }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for task in tasks {
            guard let previous = before[task.id], !task.sameNote(as: previous) else { continue }
            writeNote(task.path) { try vault.save(task) }
        }
    }

    func persistFiles(from old: [FileItem]) {
        guard let vault, !readingVault else { return }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for file in files {
            guard let previous = before[file.id], !file.sameNote(as: previous) else { continue }
            writeNote(file.path) { try vault.save(file) }
        }
    }

    /// Remembers when HQ wrote a note, so a scan that read it earlier doesn't undo the write.
    func wrote(_ path: String?) {
        if let path { vaultWrites[path] = .now }
    }

    /// A write that failed: a beep, and the error in vault.log.
    func report(_ write: () throws -> Void) {
        do {
            try write()
        } catch {
            NSSound.beep()
            AppLog.write("couldn't write a note: \(error)", to: "vault.log")
        }
    }

    // MARK: Reading tasks

    var taskTree: TaskTree {
        // Reading the tasks makes SwiftUI views that use the tree follow them.
        _ = tasks.count
        if let cached = treeCache, cached.version == tasksVersion { return cached.tree }
        let tree = TaskTree(tasks.map(\.node))
        treeCache = (tasksVersion, tree)
        return tree
    }

    func task(_ id: Int?) -> TaskItem? {
        guard let id else { return nil }
        if let index = taskIndex[id], tasks.indices.contains(index), tasks[index].id == id { return tasks[index] }
        return tasks.first { $0.id == id }
    }

    /// Projects in use, for the Project pop-up and the Backlog filter.
    var projects: [String] {
        var names: [String] = tasks.compactMap(\.project)
        names += files.compactMap(\.project)
        names += artifacts.compactMap(\.project)
        names += sessions.compactMap(\.project)
        return Array(Set(names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var allTags: [String] {
        var names: [String] = tasks.flatMap(\.tags)
        names += files.flatMap(\.tags)
        names += artifacts.flatMap(\.tags)
        return Array(Set(names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: Label colors

    enum LabelKind: String { case tag, project }

    func labelColor(_ kind: LabelKind, _ name: String) -> LabelColor {
        labelColors["\(kind.rawValue):\(name.lowercased())"].flatMap(LabelColor.init(stored:)) ?? .automatic(name)
    }

    /// The user's pick; nil goes back to the color the name gives.
    func setLabelColor(_ color: LabelColor?, _ kind: LabelKind, _ name: String) {
        labelColors["\(kind.rawValue):\(name.lowercased())"] = color?.rawValue
    }

    /// Colors picked before labels gave up their status hues (T-1005), stored again as the nearest hue left.
    func migrateLabelColors() {
        let migrated = labelColors.mapValues { LabelColor(stored: $0)?.rawValue ?? $0 }
        guard migrated != labelColors else { return }
        AppLog.write("label colors: \(migrated.filter { labelColors[$0.key] != $0.value }.count) moved to the nearest label hue", to: "store.log")
        labelColors = migrated
    }

    /// What `#word` in a title means: a status, an existing project, else a tag (T-220: `#bug` is a tag).
    enum TitleWord: Equatable { case status(TaskStatus), project(String), tag(String) }

    func titleWord(_ word: String) -> TitleWord {
        if let status = TaskStatus(rawValue: word.lowercased()) { return .status(status) }
        let key = Self.projectKey(word)
        if let project = projects.first(where: { Self.projectKey($0) == key }) { return .project(project) }
        return .tag(word)
    }

    /// Projects match `#word` without case, spaces or dashes: `#machineidentities`, `#machine-identities`.
    nonisolated static func projectKey(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The words to complete after `#` in a title: statuses, projects, tags.
    func titleCompletions(_ partial: String) -> [String] {
        let words = TaskStatus.allCases.map(\.rawValue) + projects.map { $0.replacingOccurrences(of: " ", with: "-") } + allTags
        var seen = Set<String>()
        return words.filter { word in
            (partial.isEmpty || word.lowercased().hasPrefix(partial.lowercased())) && word.lowercased() != partial.lowercased()
                && seen.insert(word.lowercased()).inserted
        }
    }

    // MARK: Editing tasks

    /// Applies an edit to any number of tasks as one Undo step named after it. The notes that
    /// changed are written; Claude's edits (through the socket) mark the tasks new.
    func editTasks(_ action: String, _ edit: (inout [Int: TaskItem]) -> Void) {
        var byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let before = byID
        edit(&byID)
        // Per task, the fields this edit changed and their old values: Undo puts back those only, never what a session
        // or Obsidian changed since.
        var changes: [(old: TaskItem, fields: [TaskItem.Field])] = []
        var next = tasks
        for index in next.indices {
            guard var edited = byID[next[index].id], let old = before[next[index].id] else { continue }
            Self.stampDoing(&edited, was: old)
            var fields = TaskItem.noteFields.filter { $0.differs(old, edited) }
            guard !fields.isEmpty else { continue }
            // Parent and order are one place: Undo puts both.
            let place: Set = ["parent", "order"]
            if fields.contains(where: { place.contains($0.name) }) {
                fields = TaskItem.noteFields.filter { place.contains($0.name) || fields.map(\.name).contains($0.name) }
            }
            changes.append((old, fields))
            var changed = edited
            changed.modified = .now
            next[index] = changed
        }
        guard !changes.isEmpty else { return }
        tasks = next
        registerUndo(action) { model in
            model.editTasks(action) { tasks in
                for change in changes {
                    guard var task = tasks[change.old.id] else { continue }
                    for field in change.fields { field.copy(&task, change.old) }
                    tasks[change.old.id] = task
                }
            }
        }
    }

    /// A task moving to doing takes the time, unless the edit sets it (Undo); one leaving doing drops it (T-934).
    nonisolated static func stampDoing(_ task: inout TaskItem, was old: TaskItem?) {
        if task.status != .doing {
            task.doing = nil
        } else if old?.status != .doing, task.doing == old?.doing {
            task.doing = .now
        }
    }

    func changeTask(_ id: Int, _ action: String, _ change: (inout TaskItem) -> Void) {
        editTasks(action) { tasks in
            guard var task = tasks[id] else { return }
            change(&task)
            tasks[id] = task
        }
    }

    /// Writes the placements a tree operation returned.
    func place(_ changes: [Int: TaskTree.Placement]?, _ action: String) {
        guard let changes, !changes.isEmpty else { return }
        editTasks(action) { tasks in
            for (id, placement) in changes {
                tasks[id]?.parent = placement.parent
                tasks[id]?.order = placement.order
            }
        }
    }

    /// A new task's id: above every id a task, file or artifact still names (a link, Blocked By, After), so a deleted
    /// task's links never pass to a new one.
    var nextTaskID: Int {
        let named = tasks.flatMap { [$0.id] + $0.related + $0.blockedBy + $0.after } + files.flatMap(\.tasks) + artifacts.flatMap(\.tasks)
        // An archived key is never given again (T-471).
        // Nor a deleted one, even when nothing names it any more (T-516).
        return max(named.max() ?? 0, archivedHighestKey, givenHighestKey) + 1
    }

    /// The highest key HQ has seen on a task: a new task's key is above it, so a deleted one's never comes back (T-516).
    var givenHighestKey: Int {
        get { Prefs.defaults.integer(forKey: "tasks.highestKey") }
        set { if newValue > givenHighestKey { Prefs.defaults.set(newValue, forKey: "tasks.highestKey") } }
    }

    /// A new task note, placed by the tree. Undo moves the note to the Trash.
    @discardableResult
    func addTask(title: String, placement: TaskTree.Placement, status: TaskStatus = .todo,
                 project: String? = nil, tags: [String] = [], body: String = "", session: String? = nil, links: [URL] = [],
                 renumber: [Int: TaskTree.Placement] = [:]) -> TaskItem? {
        let split = TitleTags.split(title)
        var item = TaskItem(id: nextTaskID, title: split.title, status: status,
                            project: project, tags: tags,
                            parent: placement.parent, order: placement.order,
                            done: status == .done ? .now : nil,
                            sessions: session.map { [$0] } ?? [], created: .now, modified: .now, body: body)
        item.links = links
        apply(split.tags, to: &item)
        Self.stampDoing(&item, was: nil)
        if let vault {
            do {
                item = try vault.create(item)
            } catch {
                report { throw error }
                return nil
            }
        }
        wrote(item.path)
        place(renumber, "New Task")
        tasks.append(item)
        registerUndo("New Task") { $0.deleteTasks([item.id], action: "New Task") }
        return item
    }

    /// Return on a row: a new task below it, or its first child when it's open with children; it takes the project in
    /// effect there, written on it so it shows.
    @discardableResult
    func addTask(after id: Int, title: String = "") -> TaskItem? {
        let tree = taskTree
        let open = !tree.children(of: id).isEmpty && fold[id] != .hidden
        guard let (placement, renumber) = tree.placeNew(after: id, asFirstChild: open) else { return nil }
        if open { showSubtasks(id) } else if let parent = tree.parent(of: id) { showSubtasks(parent) }
        return addTask(title: title, placement: placement, project: project(ofTask: id), renumber: renumber)
    }

    /// New Task…: a top-level task first in the list, todo or in the backlog.
    @discardableResult
    func addTask(status: TaskStatus, title: String, body: String = "", session: String? = nil, project: String? = nil,
                 links: [URL] = []) -> TaskItem? {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty,
              let (placement, renumber) = taskTree.placeNew(in: .top, at: 0) else { return nil }
        return addTask(title: title, placement: placement, status: status, project: project, body: body, session: session, links: links,
                       renumber: renumber)
    }

    /// Add Subtask: the last child, the parent opened, in the parent's project.
    @discardableResult
    func addSubtask(to id: Int, title: String = "") -> TaskItem? {
        guard let (placement, renumber) = taskTree.placeNew(in: .task(id)) else { return nil }
        showSubtasks(id)
        return addTask(title: title, placement: placement, project: project(ofTask: id), renumber: renumber)
    }

    /// The title as typed: `#word` sets the status or the project it names, else becomes a tag.
    func setTitle(_ id: Int, _ text: String) {
        let split = TitleTags.split(text)
        changeTask(id, "Rename Task") { task in
            task.title = split.title
            apply(split.tags, to: &task)
        }
    }

    /// `#words` typed in a title, applied to the task.
    private func apply(_ words: [String], to task: inout TaskItem) {
        for word in words {
            switch titleWord(word) {
            case .status(let status):
                guard task.status != status else { continue }
                task.status = status
                task.done = status == .done ? .now : nil
            case .project(let project): task.project = project
            case .tag(let tag): if !task.tags.contains(tag) { task.tags.append(tag) }
            }
        }
    }

    /// One Undo step with what it takes along: a task turning doing takes its backlog parents to todo (T-471).
    func setStatus(_ id: Int, _ status: TaskStatus) {
        let action = status == .done ? "Mark Done" : "Move to \(status.title)"
        guard task(id)?.status != status else { return }
        changeTask(id, action) { task in
            guard task.status != status else { return }
            task.status = status
            task.done = status == .done ? (task.done ?? .now) : nil
            if status == .done {
                task.blocked = false
                task.blockedReason = nil
            }
        }
        reselectOnUndo([id], action)
        guard status == .doing else { return }
        for parent in TaskStatus.backlogAncestors(of: id, parent: { self.task($0)?.parent }, status: { self.task($0)?.status }) {
            changeTask(parent, action) { $0.status = .todo }
        }
    }

    /// A selected task a change of status hides (the Backlog or Done toggle off) leaves at once; Undo brings it back
    /// selected (2026-11-16, T-471). Registered after the change, so it runs once the change is undone.
    private func reselectOnUndo(_ ids: [Int], _ action: String) {
        guard ids.contains(where: selectedTasks.contains) else { return }
        let selected = selectedTasks
        registerUndo(action) { model in model.outlineFocus = selected.count > 1 ? .rows(selected) : .row(selected[0]) }
    }

    /// Tasks still in Review from before v9: their review fields go.
    func migrateReviews() {
        let pending = tasks.filter { $0.review != nil }
        guard !pending.isEmpty else { return }
        undoManager?.disableUndoRegistration()
        defer { undoManager?.enableUndoRegistration() }
        for task in pending {
            changeTask(task.id, "Review") { $0.review = nil; $0.reviewBy = nil; $0.reviewAt = nil }
        }
    }

    /// ⌘Return and ⌘-click on the glyph: the next status, from Done back to Todo; a backlog task's goes to Todo.
    func nextStatus(_ ids: [Int]) {
        for id in ids {
            guard let status = task(id)?.status else { continue }
            setStatus(id, status.next)
        }
    }

    /// Mark Done: done, or back to what it was (todo when unknown).
    func toggleDone(_ id: Int) {
        guard let task = task(id) else { return }
        setStatus(id, task.status == .done ? (doneBefore[id] ?? .todo) : .done)
        if task.status != .done { doneBefore[id] = task.status }
    }

    func indent(_ id: Int) {
        keyMoves += 1
        let tree = taskTree
        let shown = shownBeside(id)
        if let previous = tree.neighbor(of: id, by: -1, shown: shown) { showSubtasks(previous) }
        place(tree.indent(id, shown: shown), "Indent")
    }

    func outdent(_ id: Int) {
        guard !keptInWindow(id) else { return }
        keyMoves += 1
        place(taskTree.outdent(id), "Outdent")
        keepShown(id)
    }

    func shift(_ id: Int, by offset: Int) {
        keyMoves += 1
        place(taskTree.shift(id, by: offset, shown: shownBeside(id)), offset < 0 ? "Move Up" : "Move Down")
        keepShown(id)
    }

    /// The siblings the outline showing a task shows: moves and indents step over the ones the Backlog and Done toggles or a
    /// search hide.
    func shownBeside(_ id: Int) -> (Int) -> Bool {
        guard let outline = OutlineCoordinator.owner(of: id), outline.shows(id) else { return { _ in true } }
        return { outline.shows($0) }
    }

    /// A subtask of the task whose window is open: moves keep it in that window (2026-11-10).
    func keptInWindow(_ id: Int) -> Bool {
        if case .task(let root) = modal, taskTree.parent(of: id) == root { return true }
        return false
    }

    /// A task just moved or added stays on screen: its parent shows all its subtasks when a mode would hide it.
    func keepShown(_ id: Int) {
        if let parent = taskTree.parent(of: id) { showSubtasks(parent) }
    }

    /// ⇧⌘B: every task to the backlog, or, when all are there, out of it to todo; at any level, nothing moves (T-471).
    func toggleBacklog(_ ids: [Int]) {
        let tasks = ids.compactMap { task($0) }
        guard !tasks.isEmpty else { return }
        if tasks.contains(where: { $0.status != .backlog }) {
            for task in tasks where task.status != .backlog { changeTask(task.id, "Move to Backlog") { $0.status = .backlog; $0.done = nil } }
            reselectOnUndo(ids, "Move to Backlog")
        } else {
            for task in tasks { changeTask(task.id, "Move Out of the Backlog") { $0.status = .todo } }
        }
    }

    /// A drop in the outline. False when refused.
    @discardableResult
    func drop(_ ids: [Int], into container: TaskTree.Container, at index: Int) -> Bool {
        guard let changes = taskTree.move(ids, to: container, at: index) else { return false }
        place(changes, ids.count == 1 ? "Move Task" : "Move Tasks")
        if case .task(let parent) = container { showSubtasks(parent) }
        return true
    }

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

    /// The description, whole.
    func setDescription(_ id: Int, _ text: String) {
        changeTask(id, "Edit Description") { $0.body = text.trimmingCharacters(in: .newlines) }
    }

    /// An editor's description, as it ends: nothing when untouched, else written over the note as it is now, joined
    /// with what a session wrote meanwhile when they touched other lines (TextMerge).
    func commitDescription(_ draft: TextDraft) {
        guard let current = task(draft.id)?.body else { return }
        switch TextMerge.commit(base: draft.base, mine: draft.text, theirs: current) {
        case .unchanged: break
        case .write(let text): setDescription(draft.id, text)
        case .conflict(let mine):
            setDescription(draft.id, mine)
            changedUnder("T-\(draft.id)'s description", link: "task:\(draft.id)")
        }
    }

    /// A file's text, as its editor ends: the same rule.
    func commitFile(_ id: FileItem.ID, base: String, text: String) {
        Task {
            await loadFileBody(id, fresh: true)
            switch TextMerge.commit(base: base, mine: text, theirs: fileBody(id) ?? base) {
            case .unchanged: break
            case .write(let merged): editFileBody(id, merged + "\n")
            case .conflict(let mine):
                editFileBody(id, mine + "\n")
                changedUnder("“\(file(id)?.title ?? id)”", link: "file:\(id)")
            }
        }
    }

    /// Both the user and someone else changed the same lines: the user's text was kept; Undo brings back the other.
    private func changedUnder(_ what: String, link: String) {
        postBanner(Banner(id: UUID().uuidString, title: "\(what) changed while you edited it", body: "Yours is kept, and ⌘Z brings back the other.", opens: link))
    }

    /// A checkbox ticked in a rendered description.
    func toggleCheckbox(_ id: Int, at index: Int) {
        guard let body = task(id)?.body, let toggled = Markdown.toggleTask(body, at: index) else { return }
        changeTask(id, "Tick Checkbox") { $0.body = toggled }
    }


    func setProject(_ id: Int, _ project: String?) {
        changeTask(id, "Set Project") { $0.project = project.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
    }

    func setTags(_ id: Int, _ tags: [String]) {
        var seen = Set<String>()
        let clean = tags.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        changeTask(id, "Change Tags") { $0.tags = clean }
    }

    /// A session works on the task: both modals and the faces show it.
    func link(task id: Int, session: String) {
        changeTask(id, "Link Session") { task in
            if !task.sessions.contains(session) { task.sessions.append(session) }
        }
    }

    func unlink(task id: Int, session: String) {
        changeTask(id, "Unlink Session") { $0.sessions.removeAll { $0 == session } }
    }

    func link(task id: Int, url: URL) {
        changeTask(id, "Link") { task in
            if !task.links.contains(url) { task.links.append(url) }
        }
    }

    /// A task linked to another: it shows under that one's row only.
    func relate(_ id: Int, to other: Int) {
        guard id != other, task(other) != nil else { return }
        changeTask(id, "Link Task") { task in
            if !task.related.contains(other) { task.related.append(other) }
        }
    }

    func unrelate(_ id: Int, from other: Int) {
        changeTask(id, "Unlink Task") { $0.related.removeAll { $0 == other } }
    }

    // MARK: Blocked, blocked by, after

    /// Each task's place in its story, worked out once per change to the tasks.
    var taskFlow: TaskFlow {
        _ = tasks.count
        if let cached = flowCache, cached.version == tasksVersion { return cached.flow }
        let flow = TaskFlow(tasks.map {
            TaskFlow.Node(id: $0.id, parent: $0.parent, done: $0.status == .done, doing: $0.status == .doing,
                          later: $0.status == .backlog, blocked: $0.blocked, blockedBy: $0.blockedBy, after: $0.after)
        })
        flowCache = (tasksVersion, flow)
        return flow
    }

    /// Blocked: it can't be done now. The reason is optional.
    func block(_ id: Int, reason: String? = nil) {
        let reason = reason?.foldingBreaks.trimmingCharacters(in: .whitespaces)
        changeTask(id, "Block") { task in
            task.blocked = true
            task.blockedReason = reason?.isEmpty == false ? reason : nil
        }
    }

    /// A Blocked task's reason, edited: empty, it stays blocked with none.
    func setBlockedReason(_ id: Int, _ reason: String) {
        let reason = reason.foldingBreaks.trimmingCharacters(in: .whitespaces)
        guard let task = task(id), task.blocked, (task.blockedReason ?? "") != reason else { return }
        changeTask(id, "Edit Reason") { $0.blockedReason = reason.isEmpty ? nil : reason }
    }

    func unblock(_ id: Int) {
        changeTask(id, "Unblock") { task in
            task.blocked = false
            task.blockedReason = nil
        }
    }

    /// `id` is blocked by `other`, or comes after it. Nil once it's linked, else why it can't be.
    @discardableResult
    func addLink(_ id: Int, _ link: TaskFlow.Link, _ other: Int) -> TaskFlow.Refusal? {
        if let refusal = taskFlow.refusal(id, link, other) { return refusal }
        changeTask(id, link == .blockedBy ? "Blocked By" : "After") { task in
            if link == .blockedBy { task.blockedBy.append(other) } else { task.after.append(other) }
        }
        return nil
    }

    func removeLink(_ id: Int, _ link: TaskFlow.Link, _ other: Int) {
        changeTask(id, link == .blockedBy ? "Not Blocked By" : "Not After") { task in
            if link == .blockedBy { task.blockedBy.removeAll { $0 == other } } else { task.after.removeAll { $0 == other } }
        }
    }

    func unlink(task id: Int, url: URL) {
        changeTask(id, "Unlink") { $0.links.removeAll { $0 == url } }
    }

    /// A file, an artifact, a PR or issue, or a task linked to a task: it shows under the task's row. One Undo.
    func link(_ route: ModalRoute, to id: Int) {
        switch route {
        case .file(let name): changeFile(name, "Link to Task") { if !$0.tasks.contains(id) { $0.tasks.append(id) } }
        case .artifact(let url): changeArtifact(url, "Link to Task") { if !$0.tasks.contains(id) { $0.tasks.append(id) } }
        case .github(let url):
            if let address = URL(string: url) { link(task: id, url: address) }
            if GitHubLinks.isItem(url) && githubItem(url) == nil { pollGitHubSoon() }
        case .web(let url):
            // A claude.ai artifact is linked as one, recorded when HQ doesn't know it (T-1029).
            if let artifact = Self.artifactURL(url) {
                if artifacts.contains(where: { $0.id == artifact }) { link(.artifact(artifact), to: id) } else { importArtifact(artifact, title: "", task: id) }
            } else if let address = URL(string: url) {
                link(task: id, url: address)
            }
        case .slack(let url):
            if let address = URL(string: url) { link(task: id, url: address) }
            resolveSlack(url)
        case .task(let other): relate(id, to: other)
        case .session(let session): link(task: id, session: session)
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: break
        }
    }

    /// Several items dropped on a task at once: one Undo, the event's.
    func link(_ routes: [ModalRoute], to id: Int) {
        for route in routes { link(route, to: id) }
    }

    func unlink(_ route: ModalRoute, from id: Int) {
        switch route {
        case .file(let name): changeFile(name, "Unlink") { $0.tasks.removeAll { $0 == id } }
        case .artifact(let url):
            changeArtifact(url, "Unlink") { $0.tasks.removeAll { $0 == id } }
            // A web link to the same page, from before HQ knew it, goes too.
            if task(id)?.links.contains(where: { Self.artifactURL($0.absoluteString) == url }) == true {
                changeTask(id, "Unlink") { $0.links.removeAll { Self.artifactURL($0.absoluteString) == url } }
            }
        case .github(let url), .web(let url), .slack(let url): if let address = URL(string: url) { unlink(task: id, url: address) }
        case .task(let other): unrelate(id, from: other)
        case .session(let session): unlink(task: id, session: session)
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: break
        }
    }

    /// Linked by hand, so it can be unlinked: not a PR a session on the task opened.
    func isLinked(_ route: ModalRoute, to id: Int) -> Bool {
        switch route {
        case .file(let name): file(name)?.tasks.contains(id) ?? false
        case .artifact(let url): artifacts.first { $0.id == url }?.tasks.contains(id) ?? false
            || task(id)?.links.contains { Self.artifactURL($0.absoluteString) == url } ?? false
        case .github(let url), .web(let url), .slack(let url): task(id)?.links.contains { $0.absoluteString == url } ?? false
        case .task(let other): task(id)?.related.contains(other) == true
        case .session(let session): task(id)?.sessions.contains(session) ?? false
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: false
        }
    }

    func changeArtifact(_ url: URL, _ action: String, _ change: (inout ArtifactItem) -> Void) {
        guard let index = artifacts.firstIndex(where: { $0.id == url }) else { return }
        let old = artifacts[index]
        var new = old
        change(&new)
        let fields = ArtifactItem.fields.filter { $0.differs(old, new) }
        guard !fields.isEmpty else { return }
        artifacts[index] = new
        registerUndo(action) { model in model.changeArtifact(url, action) { ItemField.undo(fields, from: old, into: &$0) } }
    }

    // MARK: Outline state

    func setFold(_ id: Int, _ mode: FoldMode?) {
        if fold[id] != mode { fold[id] = mode }
    }

    /// All of a task's subtasks show: one was just added, indented or dropped under it; its story's filter goes off.
    func showSubtasks(_ id: Int) {
        if fold[id] == .hidden { setFold(id, nil) }
        if let story = ([id] + taskTree.ancestors(of: id)).last, storyFilter.contains(story) { setStoryFilter(story, false) }
    }

    /// A story's filter: on, its tree shows only its Blocked and doing tasks, each one's way opened.
    func setStoryFilter(_ id: Int, _ on: Bool) {
        guard storyFilter.contains(id) != on else { return }
        if on {
            let kept = taskFlow.blockedOrDoing(under: id, in: taskTree)
            for task in [id] + kept.flatMap({ taskTree.ancestors(of: $0) }) where fold[task] == .hidden { setFold(task, nil) }
            storyFilter.insert(id)
        } else {
            storyFilter.remove(id)
        }
    }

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

    /// One Undo step, named after the action.
    func registerUndo(_ name: String, _ action: @escaping (AppModel) -> Void) {
        guard let undo = undoManager else { return }
        undo.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { action(model) } }
        if !undo.isUndoing && !undo.isRedoing { undo.setActionName(name) }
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
