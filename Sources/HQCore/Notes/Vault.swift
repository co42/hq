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

    static func tags(_ note: FrontMatter) -> [String] {
        var seen = Set<String>()
        return note.list("tags").map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func heading(_ body: String) -> String? {
        body.components(separatedBy: "\n").first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) }
    }

    static func day(_ text: String) -> Date? { NoteDate.parse(String(text.prefix(10))) }

    static func dayString(_ date: Date) -> String { NoteDate.day(date) }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
