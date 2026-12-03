import Foundation
import HQKit

extension SelfTest {
    /// A web link to a claude.ai artifact, made before HQ knew it, becomes the artifact's link once HQ knows it, archived
    /// tasks too; unlinking the artifact takes such a link too (T-1029).
    static func artifactLinkChecks(_ model: AppModel) async {
        guard let vault = model.vault else { return check("a vault for artifact links", false) }
        func settle() async {
            model.flushNoteWrites()
            try? await Task.sleep(for: .milliseconds(300))
            model.flushNoteWrites()
        }
        func links(_ url: URL) -> [String] { FrontMatter((try? String(contentsOf: url, encoding: .utf8)) ?? "").list("links") }
        let page = URL(string: "https://claude.ai/artifact/selftest-early")!
        let shared = URL(string: page.absoluteString + "?sk=share")!
        guard let live = model.addTask(status: .todo, title: "Links a page early"),
              let story = model.addTask(status: .done, title: "Linked a page early, archived") else { return check("tasks that link a page", false) }
        model.link(task: live.id, url: shared)
        model.link(task: story.id, url: page)
        model.archive([story.id])
        await settle()
        check("an archived note keeps its web link to an artifact HQ doesn't know", links(vault.archivedURL(story.id)) == [page.absoluteString],
              "\(links(vault.archivedURL(story.id)))")

        // HQ learns of it: the web links, live and archived, become the artifact's.
        model.importArtifact(page, title: "Early page")
        check("a live task's web link to an artifact HQ now knows becomes its artifact link",
              model.task(live.id)?.links.isEmpty == true && model.outputs(ofTask: live.id) == [.artifact(page)],
              "\(model.task(live.id)?.links ?? []) \(model.outputs(ofTask: live.id))")
        await expect("an archived task's web link becomes its artifact link, its note without it",
                      model.artifacts.first { $0.id == page }?.tasks.contains(story.id) == true && links(vault.archivedURL(story.id)).isEmpty,
                      "\(model.artifacts.first { $0.id == page }?.tasks ?? []) \(links(vault.archivedURL(story.id)))")

        // A web link that comes back (Obsidian, a task from before) becomes the artifact's at the next vault read.
        model.changeTask(live.id, "Link") { $0.links = [shared] }
        await settle()
        model.rescanVault()
        for _ in 0..<100 where model.vaultScanning { try? await Task.sleep(for: .milliseconds(20)) }
        check("a vault read turns a web link to a known artifact into its artifact link", model.task(live.id)?.links.isEmpty == true
              && model.outputs(ofTask: live.id) == [.artifact(page)], "\(model.task(live.id)?.links ?? [])")

        // Unlinking the artifact takes a web link to the same page too, whichever is left.
        model.changeTask(live.id, "Link") { $0.links = [shared] }
        agent("task unlink", ["task": live.key, "item": page.absoluteString, "not-mine": "true"])
        check("task unlink of an artifact takes a web link to it too", model.task(live.id)?.links.isEmpty == true
              && model.outputs(ofTask: live.id).isEmpty, "\(model.task(live.id)?.links ?? []) \(model.outputs(ofTask: live.id))")
        model.changeTask(live.id, "Link") { $0.links = [shared] }
        if let index = model.artifacts.firstIndex(where: { $0.id == page }) { model.artifacts[index].tasks.removeAll { $0 == live.id } }
        agent("task unlink", ["task": live.key, "item": page.absoluteString, "not-mine": "true"])
        check("task unlink of an artifact takes a web link to it when that's all the task has", model.task(live.id)?.links.isEmpty == true,
              "\(model.task(live.id)?.links ?? [])")
        model.artifacts.removeAll { $0.id == page }
        await settle()
    }
}
