import AppKit
import HQKit

extension UITest {
    /// The toolbar's who waits (T-655): the faces of what waits on the user, newest first, three then "+n", reviews out;
    /// a click focuses the session's terminal and reads its pings; due reminders stay on the Reminders button (T-919); nothing
    /// when nothing waits.
    static func waitingFaces(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        await ui.settle(0.5)
        let items = model.waitingItems
        await check("who waits holds every waiting session and unread ping, newest first, and no review",
                    items.count > Metric.waitingShown && !model.waitingReviews.isEmpty
                        && model.blockedSessions.allSatisfy { session in items.contains { $0.session?.id == session.id } }
                        && items.map(\.at) == items.map(\.at).sorted(by: >)
                        && model.notices.filter { $0.kind == .session && $0.level == .important && $0.readAt == nil }
                            .allSatisfy { notice in items.contains { $0.pings.contains { $0.id == notice.id } } },
                    "\(items.count) items, \(model.waitingReviews.count) reviews")
        await check("the toolbar shows the first three, left to right, then +n",
                    items.prefix(Metric.waitingShown).compactMap { ui.anchor("waiting:\($0.id)")?.x } == items.prefix(Metric.waitingShown).compactMap { ui.anchor("waiting:\($0.id)")?.x }.sorted()
                        && items.prefix(Metric.waitingShown).allSatisfy { ui.anchor("waiting:\($0.id)") != nil }
                        && items.dropFirst(Metric.waitingShown).allSatisfy { ui.anchor("waiting:\($0.id)") == nil }
                        && ui.anchor("waiting-more") != nil)
        await check("it sits after New", (ui.anchor("waiting")?.x ?? 0) > (ui.anchor("new")?.x ?? .infinity))
        // T-963: the section bar counts who waits on Sessions, the inbox's Review, Fix and Merge on Pull Requests, nothing elsewhere.
        let barWidth: CGFloat = 1200 // grid: ok a window the section bar fits in
        let counted = await ui.atLeast(width: barWidth) {
            let inbox = model.prInbox
            let prs = Set([PRGroupKind.review, .fix, .merge].flatMap { (inbox[$0] ?? []).joined().map(\.url) }).count
            await check("the section bar counts who waits on Sessions and what to review, fix or merge on Pull Requests (T-963)",
                        model.counts.waits(in: .sessions) == model.waitingItems.count && prs > 0 && model.counts.waits(in: .pullRequests) == prs
                            && ui.anchor("bar-count:sessions") != nil && ui.anchor("bar-count:pullRequests") != nil,
                        "sessions \(model.counts.waits(in: .sessions)) of \(model.waitingItems.count), PRs \(model.counts.waits(in: .pullRequests)) of \(prs)")
            await check("its counts sit after their names, and Tasks and Files have none",
                        (ui.anchor("bar-count:sessions")?.x ?? 0) > (ui.anchor("bar:sessions")?.x ?? .infinity)
                            && ui.anchor("bar-count:tasks") == nil && ui.anchor("bar-count:files") == nil)
        }
        if !counted { skip("the section bar's counts (T-963)", because: "the screen is narrower than the section bar needs") }

        // A ping from a running session that doesn't wait: its face first, a bell badge; a click focuses it and reads it.
        guard let quiet = model.gridSessions.first(where: { $0.isRunning && !$0.status.needsYou && $0.tty != nil }) else {
            return await check("a running session that doesn't wait", false)
        }
        let ping = model.ping("Canary green, merge #418?", source: quiet.id)
        await ui.until(2) { ui.anchor("waiting:session:\(quiet.id)") != nil }
        await check("a ping shows its session's face first, with a bell", model.waitingItems.first?.session?.id == quiet.id
                    && model.waitingItems.first?.glyph == .ping && ui.anchor("waiting:session:\(quiet.id)") != nil)
        let logged = model.ghosttyLog.count
        await ui.click(ui.anchor("waiting:session:\(quiet.id)"))
        await ui.until(2) { model.ghosttyLog.count > logged }
        await check("a click on it focuses its terminal and reads the ping",
                    model.ghosttyLog.dropFirst(logged).contains { $0.contains("focus") } && model.notices.first { $0.id == ping.id }?.readAt != nil
                        && model.modal == nil, model.ghosttyLog.dropFirst(logged).joined(separator: ", "))

        // A ping from a session that waits: one face, its wait's badge.
        if let waiting = model.blockedSessions.first {
            let before = model.waitingItems.count
            let merged = model.ping("Still need your answer", source: waiting.id)
            await check("a waiting session's ping adds no face: its wait shows", model.waitingItems.count == before
                        && model.waitingItems.first { $0.session?.id == waiting.id }?.glyph == SessionGlyphKind(waiting.status))
            model.markRead(merged.id, by: "the UI test")
        }

        // A due reminder: on the Reminders button, never a face (T-919).
        let due = model.counts.due
        let reminder = model.remind("Call the bank", at: .now.addingTimeInterval(-1))
        model.fireDue()
        await ui.until(2) { model.counts.due > due }
        await ui.settle(0.3)
        await check("a due reminder counts on Reminders and shows no face in who waits (T-919)", model.counts.due == due + 1
                    && ui.anchor("waiting:notice:\(reminder.id.uuidString)") == nil && !model.waitingItems.contains { $0.pings.contains { $0.id == reminder.id } })
        model.notices.removeAll { $0.id == reminder.id }

        // Nothing waits: no group.
        let sessions = model.sessions
        let notices = model.notices
        for session in model.blockedSessions {
            var item = session
            item.status = SessionStatus(state: .idle, since: .now)
            model.put(item)
        }
        for index in model.notices.indices where model.notices[index].level == .important { model.notices[index].readAt = .now }
        await ui.until(2) { ui.anchor("waiting") == nil }
        await check("nothing waits: who waits is gone, Reminders stays", ui.anchor("waiting") == nil && ui.anchor("reminders") != nil && !model.waitingReviews.isEmpty)
        _ = await ui.atLeast(width: barWidth) {
            await check("and Sessions' count on the section bar with it (T-963)", ui.anchor("bar:sessions") != nil && ui.anchor("bar-count:sessions") == nil)
        }
        model.sessions = sessions
        model.notices = notices
        await ui.settle(0.3)
    }
}
