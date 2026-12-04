import Foundation
import HQFiles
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

extension AppModel {
    /// A page the session published: linked to the session, and to its task when it works on exactly one; published again, dated again.
    func capture(_ published: PublishedArtifact, from session: SessionItem, at date: Date) {
        guard let url = URL(string: published.url) else { return }
        let file = published.file.map { $0.hasPrefix("/") || $0.hasPrefix("~") ? $0 : (session.cwd as NSString).appendingPathComponent($0) }
        // The page's own title, read off the main thread, wins over the one Claude gave.
        if let file {
            Task {
                guard let title = await Task.detached(priority: .userInitiated, operation: { PublishedArtifact.title(ofPage: file) }).value,
                      let index = artifacts.firstIndex(where: { $0.id == url }), artifacts[index].title != title else { return }
                artifacts[index].title = title
            }
        }
        let title = published.title
        if let index = artifacts.firstIndex(where: { $0.id == url }) {
            var known = artifacts[index]
            if file == nil, let title { known.title = title }
            known.published = max(known.published, date)
            if known != artifacts[index] { artifacts[index] = known }
            return
        }
        let name = title ?? file.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? url.lastPathComponent
        let worksOn = tasks(of: session.id)
        var artifact = ArtifactItem(id: url, title: name, session: session.id, published: date, tasks: worksOn.count == 1 ? [worksOn[0].id] : [])
        // A page for a task is in the task's project.
        artifact.project = project(ofTask: artifact.tasks.first)
        artifacts.append(artifact)
        adoptArtifactLinks(only: [url])
    }

    /// The artifact's own title, read from its page: what HQ lists it by.
    func setArtifactTitle(_ url: URL, _ title: String) {
        guard let index = artifacts.firstIndex(where: { $0.id == url }), artifacts[index].title != title else { return }
        artifacts[index].title = title
    }

    /// Remove from HQ on an artifact: its entry goes, the page stays on claude.ai; Undo brings it back.
    func removeArtifact(_ url: URL) {
        guard let index = artifacts.firstIndex(where: { $0.id == url }) else { return }
        let artifact = artifacts.remove(at: index)
        leaveModal { $0 == .artifact(url) }
        registerUndo("Remove from HQ") { model in
            if !model.artifacts.contains(where: { $0.id == url }) { model.artifacts.insert(artifact, at: min(index, model.artifacts.count)) }
            model.registerUndo("Remove from HQ") { $0.removeArtifact(url) }
        }
    }
}
