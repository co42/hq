import Foundation
import HQKit

/// A task's web link to an artifact HQ knows becomes the artifact's link to the task: one made before HQ knew it (T-1029).
extension AppModel {
    /// Live tasks at once; archived ones on the note writer when `archived`. `only`: those artifacts, else every known one.
    func adoptArtifactLinks(only: Set<URL>? = nil, archived: Bool) {
        let known = only ?? Set(artifacts.map(\.id))
        guard !known.isEmpty else { return }
        let artifact = { (link: String) in Self.artifactURL(link).flatMap { known.contains($0) ? $0 : nil } }
        var adopted: [URL: [Int]] = [:]
        if tasks.contains(where: { $0.links.contains { artifact($0.absoluteString) != nil } }) {
            undoManager?.disableUndoRegistration()
            editTasks("Link") { tasks in
                for (id, task) in tasks {
                    let moved = task.links.filter { artifact($0.absoluteString) != nil }
                    guard !moved.isEmpty else { continue }
                    tasks[id]?.links.removeAll { moved.contains($0) }
                    for link in moved { adopted[artifact(link.absoluteString)!, default: []].append(id) }
                }
            }
            undoManager?.enableUndoRegistration()
        }
        linkAdopted(adopted)
        guard archived, let vault else { return }
        Task {
            let found = await withCheckedContinuation { done in
                NoteWriter.queue.async { done.resume(returning: vault.adoptArchivedArtifactLinks(known)) }
            }
            linkAdopted(found, archived: true)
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
