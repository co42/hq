import Foundation
import HQKit

/// A task's web link to an artifact HQ knows becomes the artifact's link to the task: one made before HQ knew it (T-1029).
extension AppModel {
    /// Whether the Archive's notes were migrated, once (`adoptArchivedArtifactLinks`).
    static let archivedArtifactLinksKey = "artifacts.archivedLinksAdopted"

    /// Live tasks' web links, in memory. `only`: those artifacts, else every known one.
    func adoptArtifactLinks(only: Set<URL>? = nil) {
        let known = only ?? Set(artifacts.map(\.id))
        let artifact = { (link: URL) in Self.artifactURL(link.absoluteString).flatMap { known.contains($0) ? $0 : nil } }
        guard !known.isEmpty, tasks.contains(where: { $0.links.contains { artifact($0) != nil } }) else { return }
        var adopted: [URL: [Int]] = [:]
        undoManager?.disableUndoRegistration()
        editTasks("Link") { tasks in
            for (id, task) in tasks {
                let moved = task.links.filter { artifact($0) != nil }
                guard !moved.isEmpty else { continue }
                tasks[id]?.links.removeAll { moved.contains($0) }
                for link in moved { adopted[artifact(link)!, default: []].append(id) }
            }
        }
        undoManager?.enableUndoRegistration()
        linkAdopted(adopted)
    }

    /// The Archive's notes, once ever, on the note writer: the links HQ made before it recorded artifacts on a link.
    func adoptArchivedArtifactLinks() {
        guard !archivedArtifactLinksAdopted, !Prefs.defaults.bool(forKey: Self.archivedArtifactLinksKey), let vault else { return }
        archivedArtifactLinksAdopted = true
        let known = Set(artifacts.map(\.id))
        Task {
            let found = await withCheckedContinuation { done in
                NoteWriter.queue.async { done.resume(returning: known.isEmpty ? [:] : vault.adoptArchivedArtifactLinks(known)) }
            }
            linkAdopted(found, archived: true)
            Prefs.defaults.set(true, forKey: Self.archivedArtifactLinksKey)
        }
    }

    private func linkAdopted(_ adopted: [URL: [Int]], archived: Bool = false) {
        guard !adopted.isEmpty else { return }
        artifacts = artifacts.map { artifact in
            var artifact = artifact
            for id in adopted[artifact.id] ?? [] where !artifact.tasks.contains(id) { artifact.tasks.append(id) }
            return artifact
        }
        let keys = adopted.values.flatMap { $0 }.sorted().map { "T-\($0)" }.joined(separator: ", ")
        AppLog.write("\(archived ? "archived " : "")web links to known artifacts became artifact links: \(keys)", to: "vault.log")
    }
}
