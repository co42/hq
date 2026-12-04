import HQKit
import SwiftUI

extension AppModel {
    /// Move Under ▸: the open sessions on the page it can sit under, in the page's order; not itself, one of its own, or its
    /// parent.
    func moveUnderChoices(for id: SessionItem.ID) -> [SessionItem.ID] {
        let tree = sessionTree
        return sessionRows.map(\.session).filter { $0.isRunning && $0.id != id && tree.parent(of: id) != $0.id && tree.canMove(id, under: $0.id) }
            .map(\.id)
    }

    /// What the menu bar acts on: the open modal's item, else a PR, file or artifact selected on the page.
    var menuRoute: ModalRoute? {
        if let modal { return modal }
        guard let key = selectedItem, !key.hasPrefix(ModalRoute.chipPrefix), let route = ModalRoute(key: key) else { return nil }
        switch route {
        case .github, .file, .artifact: return route
        default: return nil
        }
    }

    /// Where an item opens outside HQ: Ghostty, Obsidian, the browser or GitHub.
    func outsideTitle(_ route: ModalRoute?) -> String? {
        switch route {
        case .session(let id): session(id).flatMap { $0.isRunning ? ($0.tty == nil ? nil : "Focus") : "Resume" }
        case .task(let id): task(id)?.path == nil ? nil : "Open in Obsidian"
        case .file(let id): file(id)?.path == nil ? nil : "Open in Obsidian"
        case .artifact: "Open in Browser"
        case .github: "Open on GitHub"
        case .archivedTask: vault == nil ? nil : "Open in Obsidian"
        default: nil
        }
    }

    func openOutside(_ route: ModalRoute?) {
        switch route {
        case .session(let id): open(id)
        case .task(let id): openInObsidian(task(id)?.path)
        case .file(let id): openInObsidian(file(id)?.path)
        case .artifact(let url): world.open(url)
        case .github(let url): if let link = URL(string: url) { world.open(link) }
        case .archivedTask(let id): openInObsidian(vault?.archivedURL(id).path)
        default: break
        }
    }

    /// The open item's web address, for Copy Link.
    func link(of route: ModalRoute?) -> String? {
        switch route {
        case .artifact(let url): url.absoluteString
        case .github(let url): url
        default: nil
        }
    }
}
