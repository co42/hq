import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// A click on a PR's face, in Reviews and in Yours, shows its session's menu under the face, an ended session's too.
    static func prFaces(_ model: AppModel, _ ui: Driver) async {
        guard let ended = model.sessions.first(where: { !$0.isRunning }) else { return await check("an ended session", false) }
        let show = FaceMenu.show
        defer { FaceMenu.show = show }
        for (group, pr) in [("Reviews", model.reviewRequests.first), ("Yours", model.ownPullRequests.first)] {
            guard let pr else { await check("a PR in \(group)", false); continue }
            let before = model.sessions(onPullRequest: pr, includeEnded: true).map(\.id)
            for id in before where id != ended.id { if var item = model.session(id) { item.links.removeAll { $0 == pr.url }; model.put(item) } }
            model.link(pullRequest: pr.url, session: ended.id)
            await ui.settle(0.4)
            let first = model.byImportance(model.sessions(onPullRequest: pr, includeEnded: true)).first?.id
            var shown: (id: String, menu: NSMenu, view: NSView?)?
            FaceMenu.show = { menu, id, _, view in shown = (id, menu, view) }
            let point = ui.anchor("pr-face:\(pr.number)")
            let hit = point.flatMap { ui.hitView($0) }
            await ui.click(point)
            await ui.settle(0.3)
            shown?.menu.update()
            let titles = shown?.menu.items.first { $0.title == "Start" }?.submenu?.items.map(\.title) ?? []
            await check("a click on a PR's face in \(group) shows its session's menu under the face, not Start Session",
                  shown?.id == first && shown?.view != nil && model.modal == nil,
                  "shown \(shown?.id ?? "-"), first \(first ?? "-"), hit \(hit.map { String(describing: type(of: $0)) } ?? "-"), \(String(describing: model.modal))")
            await check("its menu starts another session on the PR", titles.contains { $0.hasPrefix("Another Session on \(pr.reference)") },
                  titles.joined(separator: ", "))
            if model.modal != nil { model.closeModal(); await ui.settle(0.5) }
            if var item = model.session(ended.id) { item.links.removeAll { $0 == pr.url }; model.put(item) }
        }
    }
}
