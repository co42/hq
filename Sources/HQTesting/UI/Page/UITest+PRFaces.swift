import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A click on a PR's face, in Reviews and in Yours, shows its session's menu under the face, an ended session's too.
    static func prFaces(_ model: AppModel, _ ui: Driver) async {
        guard let ended = model.sessions.first(where: { !$0.isRunning }) else { return fail("an ended session") }
        let show = FaceMenu.show
        defer { FaceMenu.show = show }
        for (group, pr) in [("Reviews", model.reviewRequests.first { model.prGroup($0) != .dismissed }), ("Yours", model.ownPullRequests.first)] {
            guard let pr else { fail("a PR in \(group)"); continue }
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
            shown?.menu.update()
            let titles = shown?.menu.items.first { $0.title == "Start" }?.submenu?.items.map(\.title) ?? []
            await check("a click on a PR's face in \(group) shows its session's menu under the face, not Start Session",
                  shown?.id == first && shown?.view != nil && model.modal == nil,
                  "shown \(shown?.id ?? "-"), first \(first ?? "-"), hit \(hit.map { String(describing: type(of: $0)) } ?? "-"), \(String(describing: model.modal))")
            await check("its menu starts another session on the PR", titles.contains { $0.hasPrefix("Another Session on \(pr.reference)") },
                  titles.joined(separator: ", "))
            if model.modal != nil { await ui.closeModal() }
            if var item = model.session(ended.id) { item.links.removeAll { $0 == pr.url }; model.put(item) }
        }
        // No session on it: the task list's avatar, its click a menu with Start Review Session…, as a task's (T-1148).
        if let bare = (model.reviewRequests + model.ownPullRequests).first(where: { model.prGroup($0) != .dismissed && model.sessions(onPullRequest: $0, includeEnded: true).isEmpty }) {
            var shown: (id: String, menu: NSMenu)?
            FaceMenu.show = { menu, id, _, _ in shown = (id, menu) }
            await ui.click(ui.anchor("pr-face:\(bare.number)"))
            await check("a click on a PR's plain avatar shows Start Review Session…, starting nothing",
                        shown?.id == "no-session" && shown?.menu.items.map(\.title) == ["Start Review Session…"] && model.modal == nil,
                        "shown \(shown?.id ?? "-") \(shown?.menu.items.map(\.title) ?? []), \(String(describing: model.modal))")
            if model.modal != nil { await ui.closeModal() }
        } else {
            fail("a PR with no session")
        }
    }
}
