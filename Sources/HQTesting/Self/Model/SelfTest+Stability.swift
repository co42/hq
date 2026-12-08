import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// v14's stability fixes: a turn that ends without a Stop (T-371).
extension SelfTest {
    static func stabilityChecks(_ model: AppModel) async {
        await cancelledTurnChecks(model)
        await answeredWaitChecks(model)
        await remindedReviewChecks(model)
        nextReviewChecks(model)
        draftReviewChecks(model)
        await flowChecks()
        windowFrameChecks(model)
        await bringForwardChecks(model)
        await lostClientChecks()
        await hangChecks(model)
        workActivityChecks(model)
        outlineDefectChecks()
        clipboardChecks()
        emptyMeasureChecks()
    }

    /// T-1122: a measure with no step fails its budget, by its check's name, and says so; it never crashes the copy.
    private static func emptyMeasureChecks() {
        let empty = Stall.Result(steps: [])
        check("a measure with no step fails every budget and says so",
              !(empty.median < Stall.budget(100)) && !(empty.worst < Stall.budget(100)) && !(empty.workMedian < Stall.work(220))
                  && !(empty.workWorst < Stall.work(220)) && !(empty.workMean < Stall.work(220)) && empty.description == "no step measured",
              empty.description)
    }

    /// A test run copies and pastes on its own pasteboard: the user's clipboard is never read or overwritten (T-535).
    private static func clipboardChecks() {
        let user = NSPasteboard.general.changeCount // lint: ok the check watches it
        Pasteboard.copy("copied in a test")
        let editor = MarkdownEditor.EditorTextView()
        editor.string = "one two"
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        editor.cut(nil)
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.paste(nil)
        check("a test run's copy, cut and paste use its own pasteboard, never the user's clipboard",
              NSPasteboard.general.changeCount == user && Pasteboard.text == "one" && editor.string == " twoone", // lint: ok the check watches it
              "user's changed \(NSPasteboard.general.changeCount != user), board \(Pasteboard.text ?? "-"), editor \(editor.string)") // lint: ok
    }

    /// T-689: the outline's container rounded to the screen's pixels is no defect; rows cut off or an outline short of it is.
    private static func outlineDefectChecks() {
        let page = NSRect(x: 0, y: 0, width: 885, height: 4327.5) // grid: ok the logged frame
        check("an outline container rounded to half a point under its rows logs no defect (T-689)",
              OutlineContainer.defect(container: page, outline: page, rows: 4328.05) == nil)
        check("rows a point past their container, or an outline short of it, are a defect",
              OutlineContainer.defect(container: page, outline: page, rows: 4329) != nil
              && OutlineContainer.defect(container: page, outline: NSRect(x: 0, y: 0, width: 885, height: 4300), rows: 4327.5) != nil) // grid: ok
    }

    /// T-1033: HQ holds off App Nap while a session works or compacts, and lets go once none does.
    private static func workActivityChecks(_ model: AppModel) {
        let before = model.sessions
        guard before.count >= 2 else { return check("the work activity checks have two sessions", false) }
        func states(_ first: SessionState, _ second: SessionState = .idle) {
            var sessions = before.map { session in var session = session; session.status.state = .idle; return session }
            sessions[0].status.state = first
            sessions[1].status.state = second
            model.sessions = sessions
        }
        states(.idle, .done)
        let idle = model.runtime.workActivity == nil
        states(.working)
        let working = model.runtime.workActivity
        states(.working, .compacting)
        let both = model.runtime.workActivity
        states(.compacting)
        let compacting = model.runtime.workActivity != nil
        states(.waiting(.question), .ended)
        let waiting = model.runtime.workActivity == nil
        model.sessions = before
        check("a working or compacting session holds off App Nap, one activity however many work; idle, done, waiting or ended lets go",
              idle && working != nil && both === working && compacting && waiting,
              "idle \(idle), working \(working != nil), same \(both === working), compacting \(compacting), waiting \(waiting)")
    }

    /// T-683: a main thread held over 2 s leaves a line in hangs.log and a sample of its stack; a banner click logs its steps.
    private static func hangChecks(_ model: AppModel) async {
        // A copy napped behind the user's windows would make every hold here a nap.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated], reason: "the hang checks")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        // The watch's own clock, shorter: the same path in a fifth of the time (T-1037).
        let (limit, sampleSeconds) = (HangWatch.limit, HangWatch.sampleSeconds)
        (HangWatch.limit, HangWatch.sampleSeconds) = (0.5, 1)
        defer { (HangWatch.limit, HangWatch.sampleSeconds) = (limit, sampleSeconds) }
        AppLog.expected.append("main thread stalled")
        // Held until the watcher's sample(1) has sampled it and written, however long load delays it (T-969).
        let held = CACurrentMediaTime()
        var seen: HangWatch.Stall?
        while CACurrentMediaTime() - held < 20, seen.map({ $0.sampler?.isRunning == true }) ?? true {
            usleep(100_000)
            seen = seen ?? HangWatch.shared.current
        }
        let heldFor = String(format: "%.1f", CACurrentMediaTime() - held)
        func ended() -> (seconds: Double, sample: URL?, sampler: Process?, napped: Bool)? {
            HangWatch.stalls.last { seen?.sampler != nil && $0.sampler === seen?.sampler }
        }
        for _ in 0..<300 where seen?.sampler != nil && ended() == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let stall = ended()
        let stack = stall?.sample.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" // io: ok the self-test
        check("a main thread held past the hang limit leaves a line in hangs.log and a sample of its stack (T-683)",
              (stall?.seconds ?? 0) >= HangWatch.limit && stack.contains("usleep"),
              "held \(heldFor) s, stalled \(String(describing: stall?.seconds)) s, \(stall?.sample?.path ?? "no sample")")
        // T-995: the watch waking late, as a napped app's coalesced timer does, while the main thread answers at once.
        let stalls = HangWatch.stalls.count
        HangWatch.shared.oversleep(1)
        try? await Task.sleep(for: .seconds(1.5))
        check("the watch waking past the hang limit, the main thread idle, is no stall (T-995)", HangWatch.stalls.count == stalls,
              HangWatch.stalls.dropFirst(stalls).map { String(format: "%.1f s", $0.seconds) }.joined(separator: ", "))
        // A main thread macOS throttled, as App Nap does off screen, is a nap: no sample, and its line says so.
        AppLog.expected.append("main thread napped")
        setpriority(PRIO_DARWIN_THREAD, 0, PRIO_DARWIN_BG)
        let napped = HangWatch.stalls.count
        usleep(1_200_000)
        setpriority(PRIO_DARWIN_THREAD, 0, 0)
        for _ in 0..<30 where HangWatch.stalls.count == napped { try? await Task.sleep(for: .milliseconds(100)) }
        let nap = HangWatch.stalls.dropFirst(napped).first
        check("a main thread held while throttled is a nap, with no sample (T-995)", nap?.napped == true && nap?.sample == nil
              && !AppLog.expected.contains("main thread napped"), nap.map { "napped \($0.napped), \($0.sample?.path ?? "no sample")" } ?? "no line")
        model.closeModal()
        AppLog.expected.append("banner click:")
        model.openFromBanner(clicked: CACurrentMediaTime())
        for _ in 0..<50 where AppLog.expected.contains("banner click:") { try? await Task.sleep(for: .milliseconds(100)) }
        check("a banner click brings HQ forward and logs how long it took (T-683)", !AppLog.expected.contains("banner click:"), String(describing: model.modal))
        model.closeModal()
    }

    /// T-686: a hook gives up after 1 s while the main thread is busy; HQ writing its reply to the closed socket lives on.
    private static func lostClientChecks() async {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0, var address = try? AgentSocket.address(AgentSocket.path) else { return check("the self-test reaches HQ's socket", false) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        let request = Data("{\"command\":\"status\"}\n".utf8)
        let sent = request.withUnsafeBytes { Darwin.write(client, $0.baseAddress!, $0.count) }
        // Gone before the reply: the main thread, this one, answers only once it yields.
        close(client)
        try? await Task.sleep(for: .milliseconds(500))
        // Lives on: a second command, sent off the main thread, gets its answer.
        let path = AgentSocket.path
        let answered = await Task.detached { () -> Bool in
            let second = socket(AF_UNIX, SOCK_STREAM, 0)
            guard second >= 0, var address = try? AgentSocket.address(path) else { return false }
            defer { close(second) }
            let reached = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(second, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            guard reached == 0 else { return false }
            var timeout = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(second, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            _ = request.withUnsafeBytes { Darwin.write(second, $0.baseAddress!, $0.count) }
            var reply = [UInt8](repeating: 0, count: 64)
            return read(second, &reply, reply.count) > 0
        }.value
        check("HQ lives on after replying to an hq command that left before its answer (T-686)", connected == 0 && sent == request.count && answered,
              "connect \(connected), sent \(sent), the next command answered \(answered)")
    }

    /// T-380: Open HQ and every menu bar item that shows the window bring it from another Space. Spaces can't be driven
    /// here: what's checked is the call, and that the window belongs to one Space, which a real activation switches to.
    private static func bringForwardChecks(_ model: AppModel) async {
        guard let window = model.window else { return check("the self-test has a window to bring forward", false) }
        let calls = AppModel.forwardCalls.count
        model.bringForward()
        check("Open HQ activates HQ and orders its window front (a copy that stays behind only shows it, behind)",
              AppModel.forwardCalls.count == calls + 1 && AppModel.forwardCalls.last == (model.world.staysBehind ? "stays behind" : "activate ignoring other apps")
              && window.isVisible, "\(AppModel.forwardCalls.suffix(1))")
        if model.world.staysBehind {
            // Front to back, once the window server has it, the first window at a normal app's level on screen: never this copy's.
            try? await Task.sleep(for: .milliseconds(300))
            let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let front = onScreen.first { ($0[kCGWindowLayer as String] as? Int) == 0 }
            check("a copy that stays behind keeps its window behind the user's apps after Open HQ, and isn't active",
                  !NSApp.isActive && (front?[kCGWindowOwnerPID as String] as? Int32) != getpid(),
                  "front: \(front?[kCGWindowOwnerName as String] as? String ?? "none"), active \(NSApp.isActive)")
        }
        check("HQ's window lives on one Space, so activating HQ goes to it (T-380)",
              window.collectionBehavior.isDisjoint(with: [.canJoinAllSpaces, .moveToActiveSpace, .stationary]), "\(window.collectionBehavior.rawValue)")
        check("HQ's alerts are set as its windows: they never hold Quit back", HQWindow.holds(Question(title: "Delete?", detail: "", line: "delete").alert.window))
    }

    /// T-373: the window reopens where it was for this screen setup; a frame off every screen leaves today's placement.
    private static func windowFrameChecks(_ model: AppModel) {
        guard let window = model.window, let screen = (Store.testScreen ?? NSScreen.main)?.visibleFrame else {
            return check("the self-test has a window to place", false)
        }
        let defaults = Prefs.defaults, key = WindowFrame.currentKey
        defer {
            defaults.removeObject(forKey: key)
            Store.moveToTestScreen(window)
        }
        window.setFrame(window.frame.offsetBy(dx: -1, dy: 0), display: false)
        check("a test run keeps its own placement: it saves no frame", defaults.string(forKey: key) == nil)
        let frame = NSRect(x: screen.minX + 40, y: screen.minY + 40, width: max(Metric.windowMin.width, min(900, screen.width - 80)),
                           height: max(Metric.windowMin.height, min(700, screen.height - 80))).integral
        defaults.set(NSStringFromRect(frame), forKey: key)
        let restored = WindowFrame.restore(window, from: defaults)
        check("a saved frame for this screen setup is restored (T-373)", restored && window.frame == frame, "\(window.frame) for \(frame)")
        let before = window.frame
        let away = frame.offsetBy(dx: (NSScreen.screens.map(\.frame.maxX).max() ?? 0) + 4000, dy: 0)
        defaults.set(NSStringFromRect(away), forKey: key)
        check("a saved frame off every screen falls back to today's placement", !WindowFrame.restore(window, from: defaults) && window.frame == before)
        check("each screen setup keeps its own frame", WindowFrame.key(screens: [NSRect(x: 0, y: 0, width: 1512, height: 982)]) // grid: ok a laptop screen's size
              != WindowFrame.key(screens: [NSRect(x: 0, y: 0, width: 1512, height: 982), NSRect(x: 1512, y: 0, width: 2560, height: 1440)])) // grid: ok screen sizes
    }

    /// T-392, T-1119, 2026-12-08 (Co): a PR with a reminder still to come is in Snoozed, its pill saying until when, out of
    /// what waits; due or done, it goes back to its group; Bring Back deletes the reminder. The user's own PRs alike.
    private static func remindedReviewChecks(_ model: AppModel) async {
        let filter = model.settings.prFilter
        model.settings.prFilter = .all
        defer { model.settings.prFilter = filter }
        guard let review = model.waitingReviews.first(where: { model.snoozes[$0.url] == nil }) else {
            return check("the seed has a review that waits, with no reminder on it", false)
        }
        let other = model.reviewRequests.first { $0.url != review.url }
        let otherGroup = other.map(model.prGroup)
        let row = model.remind("Review this after lunch", at: model.now.addingTimeInterval(3600),
                               links: [ModalRoute.github(review.url).selectionKey])
        defer { model.notices.removeAll { $0.id == row.id } }
        let listed = { (filter: PRFilter) in AppModel.prListed(model.prInbox(searched: false), under: filter).first { $0.item.url == review.url }?.group }
        check("a review with a reminder still to come is in Snoozed, listed under All only, out of what waits",
              model.prGroup(review) == .snoozed && listed(.all) == .snoozed && listed(.active) == nil
                && !model.waitsForReview(review) && !model.waitingReviews.contains { $0.url == review.url }
                && other.map(model.prGroup) == otherGroup,
              "group \(model.prGroup(review)), all \(String(describing: listed(.all))), active \(String(describing: listed(.active)))")
        check("its pill says until when, its tooltip its review; its menu offers Bring Back, not Dismiss",
              model.reviewText(review).hasPrefix("Until ") && model.reviewHelp(review).hasSuffix("Waiting for you")
                && model.reminder(for: .github(review.url))?.id == row.id && !model.canDismiss(review) && model.canBringBack(review),
              "\(model.reviewText(review)) / \(model.reviewHelp(review))")
        if let index = model.notices.firstIndex(where: { $0.id == row.id }) { model.notices[index].dueAt = model.now.addingTimeInterval(-1) }
        model.fireDue()
        check("it goes back to Review, orange, once the reminder is due", model.prGroup(review) == .review && model.waitsForReview(review),
              "\(model.prGroup(review))")
        let done = model.remind("Look again", at: model.now.addingTimeInterval(3600), links: [ModalRoute.github(review.url).selectionKey])
        defer { model.notices.removeAll { $0.id == done.id } }
        model.setDone(done.id, true)
        check("a reminder marked done before its time doesn't hide the review", model.prGroup(review) == .review)
        let snooze = model.remind("Later", at: model.now.addingTimeInterval(3600), links: [ModalRoute.github(review.url).selectionKey])
        await undoStep(model)
        model.bringBackReview(review.url)
        check("Bring Back on a snoozed review deletes its reminder: back in Review", model.prGroup(review) == .review
              && !model.notices.contains { $0.id == snooze.id })
        model.undoManager?.undo()
        check("and Undo snoozes it again", model.notices.contains { $0.id == snooze.id } && model.prGroup(review) == .snoozed)
        model.notices.removeAll { $0.id == snooze.id }
        // Snooze ▸ (2026-12-08, Co): one reminder, no sheet; again, it moves; on a dismissed PR, the dismissal goes; one Undo each.
        let key = ModalRoute.github(review.url).selectionKey
        let snoozesOf = { model.snoozeReminders(of: review.url) }
        let count = model.notices.count
        await undoStep(model)
        model.snooze(pullRequest: review.url, .tomorrow)
        check("Snooze ▸ Tomorrow makes one reminder linked to it, its title the words, due tomorrow 9:00, no sheet",
              model.notices.count == count + 1 && snoozesOf().count == 1 && snoozesOf().first?.text == review.title
                && snoozesOf().first?.dueAt == ReminderTime.date(.tomorrow, now: model.now) && model.modal == nil && model.prGroup(review) == .snoozed,
              "\(snoozesOf().map { "\($0.text) \(String(describing: $0.dueAt))" })")
        await undoStep(model)
        model.snooze(pullRequest: review.url, .nextWeek)
        check("snoozed again, its reminder moves: still one", snoozesOf().count == 1
              && snoozesOf().first?.dueAt == ReminderTime.date(.nextWeek, now: model.now), "\(snoozesOf().count)")
        model.undoManager?.undo()
        check("Undo puts the reminder back at its first time", snoozesOf().count == 1
              && snoozesOf().first?.dueAt == ReminderTime.date(.tomorrow, now: model.now))
        model.undoManager?.undo()
        check("Undo again takes the snooze away", snoozesOf().isEmpty && model.prGroup(review) == .review)
        await undoStep(model)
        model.dismissReview(review.url)
        await undoStep(model)
        model.snooze(pullRequest: review.url, .hour)
        check("Snooze on a dismissed PR clears the dismissal: Snoozed, back when it's due", model.prGroup(review) == .snoozed
              && !model.standing(review).dismissed, "\(model.prGroup(review))")
        check("a snooze isn't among the reminders to come (2026-12-08, Co)", !model.upcomingReminders.contains { $0.links.contains(key) },
              model.remindersSummary)
        // Only a PR's reminder snoozes: an issue's, or one about a PR HQ doesn't have, stays a reminder to come.
        let saved = model.github
        let issueURL = "https://github.com/acme/registry/issues/9001", unknownURL = "https://github.com/acme/registry/pull/9002"
        if var github = saved, let issue = GitHubItem.unfetched(issueURL) { github.items.append(issue); model.github = github }
        let later = model.remindersSummary
        let aboutIssue = model.remind("Answer the issue", at: model.now.addingTimeInterval(7200), links: [ModalRoute.github(issueURL).selectionKey])
        let aboutUnknown = model.remind("Look at that PR", at: model.now.addingTimeInterval(7200), links: [ModalRoute.github(unknownURL).selectionKey])
        check("an issue's reminder, or one about a PR HQ doesn't have, stays among the reminders to come and in their count",
              model.upcomingReminders.contains { $0.id == aboutIssue.id } && model.upcomingReminders.contains { $0.id == aboutUnknown.id }
                && model.snoozes[issueURL] == nil && model.remindersSummary != later,
              "\(model.upcomingReminders.map(\.text)), \(later) then \(model.remindersSummary)")
        model.notices.removeAll { $0.id == aboutIssue.id || $0.id == aboutUnknown.id }
        model.github = saved
        model.bringBackReview(review.url)
        check("Bring Back ends it", model.prGroup(review) == .review && snoozesOf().isEmpty)
        guard let own = model.allOwnPullRequests.first(where: { model.standing($0).away == nil && $0.state == .open }) else {
            return check("the seed has an open PR of the user's, not dismissed", false)
        }
        let group = model.prGroup(own)
        let mine = model.remind("Rebase it", at: model.now.addingTimeInterval(3600), links: [ModalRoute.github(own.url).selectionKey])
        defer { model.notices.removeAll { $0.id == mine.id } }
        check("one of the user's PRs with a reminder to come is in Snoozed too, with Bring Back",
              model.prGroup(own) == .snoozed && model.canBringBack(own) && !model.ownPullRequests(under: .active).contains { $0.url == own.url },
              "\(model.prGroup(own))")
        model.notices.removeAll { $0.id == mine.id }
        check("and back in its group once the reminder goes", model.prGroup(own) == group, "\(model.prGroup(own)) \(group)")
    }

    /// T-456: Next Review marks the PR reviewed and shows the next one waiting in its place, Back kept; the last one has none.
    private static func nextReviewChecks(_ model: AppModel) {
        let seen = model.seen, saved = model.github
        defer { model.seen = seen; model.github = saved; model.closeModal() }
        // Two more like the seed's waiting review, asked a minute and two before it.
        guard var snapshot = saved, let first = model.waitingReviews.first else { return check("the seed has a review that waits", false) }
        for step in 1...2 {
            var copy = first
            copy.number = 9100 + step
            copy.url = first.url.replacingOccurrences(of: "/\(first.number)", with: "/\(copy.number)")
            copy.reviewRequestedAt = first.reviewRequestedAt.map { $0.addingTimeInterval(-60 * Double(step)) }
            snapshot.items.append(copy)
        }
        model.github = snapshot
        let filter = model.settings.prFilter
        defer { model.settings.prFilter = filter }
        model.settings.prFilter = .active
        let waiting = model.reviewRequests.filter(model.waitsForReview)
        guard waiting.count >= 3 else { return check("three reviews that wait", false, "\(waiting.count)") }
        model.open(.archive)
        model.open(.github(waiting[0].url), push: true)
        check("Next Review goes to the next PR of the Review group", model.nextReview(after: waiting[0].url)?.url == waiting[1].url)
        model.goToNextReview(from: waiting[0].url)
        check("it shows the next in its place, the one it leaves still waiting, Back still to where it came from",
              model.githubItem(waiting[0].url).map(model.waitsForReview) == true && model.modal == .github(waiting[1].url)
              && model.modalStack == [.archive], "\(String(describing: model.modal)) \(model.modalStack)")
        check("from the last one it goes around to the first the list shows",
              model.nextReview(after: waiting[waiting.count - 1].url)?.url == waiting.first?.url)
        // Only what waits is next (T-868): a PR the user already reviewed is passed over.
        var reviewedOne = snapshot
        if let index = reviewedOne.items.firstIndex(where: { $0.url == waiting[0].url }) { reviewedOne.items[index].myReviewAt = .now }
        model.github = reviewedOne
        check("a PR already reviewed is never next", model.nextReview(after: waiting[waiting.count - 1].url)?.url == waiting[1].url,
              "\(String(describing: model.nextReview(after: waiting[waiting.count - 1].url)?.number))")
        var reviewedAll = reviewedOne
        for item in waiting.dropFirst(2) {
            if let index = reviewedAll.items.firstIndex(where: { $0.url == item.url }) { reviewedAll.items[index].myReviewAt = .now }
        }
        model.github = reviewedAll
        check("with no other in the list, there is none: Open on GitHub instead", model.nextReview(after: waiting[1].url) == nil,
              "\(model.reviewRequests.map(\.number))")
    }

    /// T-457: a draft that asks for the user's review leaves Reviews and Needs You until Show Drafts.
    private static func draftReviewChecks(_ model: AppModel) {
        let saved = model.github
        defer { model.github = saved; model.settings.reviewDrafts = false }
        guard var snapshot = saved, let index = snapshot.items.firstIndex(where: { item in model.waitingReviews.contains { $0.url == item.url } }) else {
            return check("the seed has a review that waits", false)
        }
        let url = snapshot.items[index].url
        snapshot.items[index].state = .draft
        model.github = snapshot
        func shown() -> (reviews: Bool, needsYou: Bool) {
            (model.allReviewRequests.contains { $0.url == url }, model.waitingReviews.contains { $0.url == url })
        }
        check("a draft that asks for your review leaves Reviews and Needs You by default (T-457)", shown() == (false, false), "\(shown())")
        model.settings.reviewDrafts = true
        check("Show Drafts brings it back to both", shown() == (true, true), "\(shown())")
    }

    /// T-451: wrapping chips keep the lines they were measured with, however SwiftUI rounds their bounds: what follows
    /// never sits over the last line. Widths with fractions, the widest line just fitting, at every width around it.
    private static func flowChecks() async {
        final class Probe { var chips: CGFloat = 0; var below: CGFloat = 0 }
        var overlaps: [String] = []
        for width in stride(from: CGFloat(207), through: 210, by: 0.25) {
            let probe = Probe()
            let root = VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 8) {
                    ForEach([100.3, 100.2, 50.15], id: \.self) { chip in
                        Color.clear.frame(width: chip, height: 12)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("flow")).maxY } action: { probe.chips = max(probe.chips, $0) }
                    }
                }
                Color.clear.frame(height: 1)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("flow")).minY } action: { probe.below = $0 }
            }
            .frame(width: width, alignment: .leading)
            .coordinateSpace(.named("flow"))
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(x: 0, y: 0, width: width, height: 100)
            let window = TestWindow(host.frame.size, style: .borderless)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
            if probe.chips > probe.below + 0.01 { overlaps.append("\(width): chips to \(probe.chips), next at \(probe.below)") }
        }
        check("wrapping chips never run under what follows them (T-451)", overlaps.isEmpty, overlaps.prefix(3).joined(separator: "; "))
    }

    /// A hook event with the session's pid, as `hq hook` sends it.
    private static func turnEvent(_ name: String, _ id: String, pid: Int32, _ extra: String = "") {
        _ = agent("hook", ["event": "{\"hook_event_name\":\"\(name)\",\"session_id\":\"\(id)\",\"cwd\":\"\(NSTemporaryDirectory())\"\(extra)}",
                           "pid": "\(pid)"])
    }

    /// Claude Code's record of `pid`, as it writes it in `~/.claude/sessions`.
    private static func claudeRecord(_ pid: Int32, session: String, status: String, at time: Date) {
        let millis = Int(time.timeIntervalSince1970 * 1000)
        try? FileManager.default.createDirectory(at: TurnWatch.directory, withIntermediateDirectories: true)
        try? #"{"pid":\#(pid),"sessionId":"\#(session)","status":"\#(status)","statusUpdatedAt":\#(millis),"updatedAt":\#(millis)}"#
            .write(to: TurnWatch.directory.appending(path: "\(pid).json"), atomically: true, encoding: .utf8)
    }

    /// T-691: an answer in the terminal sends no hook; Claude's own record stops saying "waiting". Approved: Working at once.
    /// Refused, the turn ends: idle. TurnEndTests holds every row.
    private static func answeredWaitChecks(_ model: AppModel) async {
        let id = "57ab0000-0000-4000-8000-0000000000c2", pid: Int32 = 999_972
        let source = DispatchSource.makeProcessSource(identifier: getpid(), eventMask: .exit, queue: .main)
        source.resume()
        model.runtime.exitWatchers[pid] = source
        defer {
            model.sessions.removeAll { $0.id == id }
            source.cancel()
            model.runtime.exitWatchers[pid] = nil
            try? FileManager.default.removeItem(at: TurnWatch.directory.appending(path: "\(pid).json"))
        }
        func state() -> SessionState? { model.session(id)?.status.state }
        turnEvent("SessionStart", id, pid: pid, #","source":"startup""#)
        turnEvent("UserPromptSubmit", id, pid: pid, #","prompt":"deploy""#)
        let cases: [(name: String, event: String, extra: String, wait: WaitReason, claude: String, after: SessionState)] = [
            ("an approved permission", "PermissionRequest", #","tool_name":"Bash","tool_input":{"command":"cargo run"}"#, .permission, "busy", .working),
            ("a refused permission", "PermissionRequest", #","tool_name":"Bash","tool_input":{"command":"rm -rf target"}"#, .permission, "idle", .idle),
        ]
        for test in cases {
            if state() != .working { turnEvent("UserPromptSubmit", id, pid: pid, #","prompt":"go on""#) }
            turnEvent(test.event, id, pid: pid, test.extra)
            let asked = model.session(id)?.status.since ?? .now
            check("\(test.name): waits on the user first, and the watch runs", state() == .waiting(test.wait) && TurnWatch.running, String(describing: state()))
            let answered = TurnWatch.answered
            claudeRecord(pid, session: id, status: test.claude, at: asked.addingTimeInterval(1))
            await TurnWatch.check(model)
            check("\(test.name): Claude \(test.claude) after the wait ends it, no hook needed", state() == test.after && TurnWatch.answered == answered + 1,
                  String(describing: state()))
        }
    }

    /// T-371: a prompt cancelled before any answer leaves no Stop and nothing in the transcript; Claude's own record says idle.
    private static func cancelledTurnChecks(_ model: AppModel) async {
        let id = "57ab0000-0000-4000-8000-0000000000c1", pid: Int32 = 999_971
        let source = DispatchSource.makeProcessSource(identifier: getpid(), eventMask: .exit, queue: .main)
        source.resume()
        model.runtime.exitWatchers[pid] = source
        defer {
            model.sessions.removeAll { $0.id == id }
            source.cancel()
            model.runtime.exitWatchers[pid] = nil
            try? FileManager.default.removeItem(at: TurnWatch.directory.appending(path: "\(pid).json"))
        }
        turnEvent("SessionStart", id, pid: pid, #","source":"startup""#)
        turnEvent("UserPromptSubmit", id, pid: pid, #","prompt":"test""#)
        check("a prompt makes the session work and starts the turn watch", model.session(id)?.status.state == .working && TurnWatch.running,
              "\(String(describing: model.session(id)?.status.state)), watch \(TurnWatch.running)")
        let sent = model.session(id)?.status.since ?? .now
        claudeRecord(pid, session: id, status: "busy", at: sent)
        await TurnWatch.check(model, now: sent.addingTimeInterval(10))
        check("a Claude that says busy keeps Working", model.session(id)?.status.state == .working)
        // The real timer, not a call: Claude idle for a while with no Stop ends Working on its own. Its clock shorter (T-1037).
        let (interval, grace) = (TurnWatch.interval, TurnWatch.grace)
        (TurnWatch.interval, TurnWatch.grace) = (0.25, 0.5)
        TurnWatch.stop()
        defer { (TurnWatch.interval, TurnWatch.grace) = (interval, grace); TurnWatch.stop(); TurnWatch.update(model) }
        turnEvent("UserPromptSubmit", id, pid: pid, #","prompt":"once more""#)
        let last = model.session(id)?.status.since ?? .now
        let ended = TurnWatch.ended
        claudeRecord(pid, session: id, status: "idle", at: last.addingTimeInterval(0.2))
        await expect("the turn watch ends a cancelled prompt's Working on its own",
                     model.session(id)?.status.state == .idle && TurnWatch.ended == ended + 1,
                     String(describing: model.session(id)?.status.state), within: 8)
        check("and the watch stops when no session works", !TurnWatch.running,
              "still running for \(model.sessions.filter { $0.isRunning && $0.pid != nil && $0.status.state == .working }.map(\.name))")
    }
}
