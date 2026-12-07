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
        let chosen = Prefs.vaultPath.value
        let notes = URL(fileURLWithPath: ((chosen ?? SetupStatus.defaultVault) as NSString).expandingTildeInPath)
        return FileManager.default.fileExists(atPath: notes.path) ? Vault(vault: notes) : nil
    }

    /// Reads nothing on the main thread: the window comes up at once, Tasks and Files loading until the first scan is in.
    func startVault() {
        guard let vault else { return }
        setup.vaultPath = vault.root.deletingLastPathComponent().path
        vaultSync = VaultSync()
        ArchiveStore.shared.use(file: Store.directory.appending(path: "archive.json"), vault: vault)
        vaultSync.watcher = VaultWatcher(vault.root) { [weak self] in self?.rescanVault() }
        rescanVault()
    }

    /// What Tasks and Files say while the vault loads: what they wait for.
    func loadingTitle(_ kind: String) -> String {
        switch vaultSync.downloading {
        case 0: "Loading \(kind)…"
        case 1: "Downloading 1 note from iCloud…"
        default: "Downloading \(vaultSync.downloading) notes from iCloud…"
        }
    }

    /// A scan's notes, with HQ's own copy of each note in `recent`, the paths it wrote since the scan began.
    private static func merged<Note, Key: Hashable>(_ scanned: [Note], _ mine: [Note], recent: Set<String>, path: (Note) -> String?,
                                                    key: (Note) -> Key) -> [Note] {
        let notes = scanned.filter { !recent.contains(path($0) ?? "") } + mine.filter { recent.contains(path($0) ?? "") }
        return Array(Dictionary(notes.map { (key($0), $0) }, uniquingKeysWith: { _, mine in mine }).values)
    }

    func rescanVault() {
        guard let vault else { return }
        guard !vaultSync.scanning else {
            vaultSync.rescanAgain = true
            return
        }
        vaultSync.scanning = true
        let sync = vaultSync, cache = vaultSync.cache
        let started = Date.now
        Task {
            let scanned = await Task.detached { Result { try vault.scan(cache) } }.value
            // Another vault opened meanwhile: this one's notes are not its.
            guard sync === vaultSync else { return }
            guard case .success(let result) = scanned else {
                // Nothing changes: the tasks and files stay as last read, and nothing is written over.
                if problem != .vaultUnreadable {
                    if case .failure(let error) = scanned { AppLog.write("vault: \(error.localizedDescription); kept what HQ had", to: "vault.log") }
                    problem = .vaultUnreadable
                }
                vaultSync.scanning = false
                try? await Task.sleep(for: .seconds(5))
                rescanVault()
                return
            }
            if problem == .vaultUnreadable { problem = nil }
            for line in result.log { AppLog.write("vault: \(line)", to: "vault.log") }
            vaultSync.cache = result.cache
            // A note HQ wrote after the scan began: the scan read it too early, HQ's copy is newer.
            let recent = Set(vaultSync.writes.filter { $0.value >= started }.keys).union(vaultSync.pendingWrites.keys)
            let merged = Self.merged(result.tasks, self.tasks, recent: recent, path: \.path, key: \.id).sorted { $0.id < $1.id }
            let dating = datingStatuses(merged, complete: result.evicted.isEmpty && result.unreadable.isEmpty)
            let tasks = dating?.tasks ?? merged
            let files = Self.merged(result.files, self.files, recent: recent, path: \.path, key: \.id).sorted { $0.id < $1.id }
            let roles = Self.merged(result.roles, self.roles, recent: recent, path: \.path) { $0.name.lowercased() }
            LaunchLog.mark("vault")
            vaultSync.applyingScan = true
            if self.tasks != tasks { self.tasks = tasks }
            givenHighestKey = tasks.map(\.id).max() ?? 0
            if self.files != files { self.files = files }
            if Set(self.roles) != Set(roles) {
                self.roles = roles
                sortRoles()
            }
            vaultSync.applyingScan = false
            for task in dating?.dated ?? [] { writeNote(task.path) { try vault.save(task) } }
            if vaultSync.downloading == 0, !result.evicted.isEmpty {
                AppLog.write("vault: \(result.evicted.count) notes were in iCloud only; asked for them", to: "vault.log")
            }
            if vaultSync.downloading != result.evicted.count { vaultSync.downloading = result.evicted.count }
            if !vaultSync.read { vaultSync.read = true }
            if !vaultLoading { LaunchLog.mark("loaded") }
            writeShippedRoles()
            vaultSync.writes = vaultSync.writes.filter { $0.value >= started }
            vaultSync.scanning = false
            migrateLabelColors()
            adoptArtifactLinks()
            adoptArchivedArtifactLinks()
            repairContinuedSessions()
            // A session whose tasks are still in iCloud isn't empty.
            if !vaultLoading { forgetEmptySessions() }
            // A note read too early (mid-write) keeps its last read: read it again soon. So does one still coming from iCloud.
            let unreadable = Set(result.unreadable)
            if unreadable != vaultSync.unreadable {
                if !unreadable.isEmpty { AppLog.write("vault: couldn't read \(unreadable.sorted().joined(separator: ", ")); kept their last read, trying again", to: "vault.log") }
                vaultSync.unreadable = unreadable
            }
            if vaultSync.rescanAgain {
                vaultSync.rescanAgain = false
                rescanVault()
            } else if !unreadable.isEmpty || !result.evicted.isEmpty {
                try? await Task.sleep(for: .seconds(3))
                rescanVault()
            }
        }
    }

    /// Writes the notes whose hq keys changed. New and removed notes go through their own calls.
    func persistTasks(from old: [TaskItem]) {
        guard let vault, !vaultSync.applyingScan else { return }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for task in tasks {
            guard let previous = before[task.id], !task.sameFields(as: previous) else { continue }
            writeNote(task.path) { try vault.save(task) }
        }
    }

    func persistFiles(from old: [FileItem]) {
        guard let vault, !vaultSync.applyingScan else { return }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for file in files {
            guard let previous = before[file.id], !file.sameFields(as: previous) else { continue }
            writeNote(file.path) { try vault.save(file) }
        }
    }

    /// Remembers when HQ wrote a note, so a scan that read it earlier doesn't undo the write.
    func wrote(_ path: String?) {
        if let path { vaultSync.writes[path] = .now }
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
}
