import AppKit
import HQKit
@testable import HQCore

extension UITest {
    /// The toolbar's who waits (T-655): the faces of what waits on the user, newest first, three then "+n", reviews out;
    /// a click focuses a running session's terminal and reads its pings, opens a closed one's window, reads a ping from a
    /// session HQ doesn't know; due reminders stay out; nothing when nothing waits.
    static func waitingFaces(_ model: AppModel, _ ui: Driver) async {
        await ui.closeModal()
        let items = model.waitingItems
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
            return fail("a running session that doesn't wait")
        }
        let ping = model.ping("Canary green, merge #418?", source: quiet.id)
        await check("a ping shows its session's face first, with a bell", model.waitingItems.first?.session?.id == quiet.id
                    && model.waitingItems.first?.glyph == .ping && ui.anchor("waiting:session:\(quiet.id)") != nil)
        let logged = model.ghosttyLog.count
        await ui.click(ui.anchor("waiting:session:\(quiet.id)"))
        await check("a click on it focuses its terminal and reads the ping",
                    model.ghosttyLog.dropFirst(logged).contains { $0.contains("focus") } && model.notices.first { $0.id == ping.id }?.readAt != nil
                        && model.modal == nil, model.ghosttyLog.dropFirst(logged).joined(separator: ", "))

        // A closed session's ping: a click opens its window.
        if let closed = require("a closed session in the seed", model.sessions.first { !$0.isRunning && model.shows($0) }) {
            let closedPing = model.ping("Left a note before closing", source: closed.id)
            await ui.click(ui.anchor("waiting:session:\(closed.id)"))
            await check("a click on a closed session's ping opens its window",
                        model.modal == .session(closed.id) && model.waitingItems.first?.help.hasSuffix("Click to see its window") == true,
                        "\(String(describing: model.modal))")
            await ui.closeModal()
            model.markRead(closedPing.id, by: "the UI check")
        }

        // A ping from a session HQ doesn't know: its tooltip says a click reads it, and it does.
        let stray = model.ping("Deploy done", source: "no-such-session")
        await check("an unknown session's ping says a click marks it read",
                    model.waitingItems.first { $0.id == "notice:\(stray.id.uuidString)" }?.help.hasSuffix("Click to mark it read") == true)
        await ui.click(ui.anchor("waiting:notice:\(stray.id.uuidString)"))
        await check("a click on it reads it and its face goes",
                    model.notices.first { $0.id == stray.id }?.readAt != nil && ui.anchor("waiting:notice:\(stray.id.uuidString)") == nil && model.modal == nil)

        // A due reminder is no face: it stays on Reminders (T-919).
        let due = model.remind("Call the vet", at: .now.addingTimeInterval(-60))
        await ui.settle()
        await check("a due reminder has no face in who waits",
                    !model.waitingItems.contains { $0.pings.contains { $0.id == due.id } } && ui.anchor("waiting:notice:\(due.id.uuidString)") == nil)
        model.notices.removeAll { $0.id == due.id }

        // Nothing waits: no group.
        let sessions = model.sessions
        let notices = model.notices
        for session in model.blockedSessions {
            var item = session
            item.status = SessionStatus(state: .idle, since: .now)
            model.put(item)
        }
        for index in model.notices.indices where model.notices[index].kind == .session { model.notices[index].readAt = .now }
        await check("nothing waits: who waits is gone, Reminders stays", ui.anchor("waiting") == nil && ui.anchor("reminders") != nil && !model.waitingReviews.isEmpty)
        _ = await ui.atLeast(width: barWidth) {
            await check("and Sessions' count on the section bar with it (T-963)", ui.anchor("bar:sessions") != nil && ui.anchor("bar-count:sessions") == nil)
        }
        model.sessions = sessions
        model.notices = notices
        await ui.settle(0.3)
    }
}
