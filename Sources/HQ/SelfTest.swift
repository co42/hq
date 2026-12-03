import AppKit
import HQKit
import SwiftUI

/// Self-test: runs the app's real functions on sample data and a scratch vault, prints PASS or
/// FAIL per check, and quits with 0 or 1.
///   APP_STORE=/tmp/HQ-self.store HQ --selftest     (tools/selftest.sh)
///   HQ_OLD_STORE=<copy of a store>                  also checks that an older store opens
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            // The window brings the Undo manager.
            for _ in 0..<100 where model.window == nil { try? await Task.sleep(for: .milliseconds(20)) }
            let missing = KitIcon.allCases.filter { $0.nsImage == nil }.map(\.name)
            check("every KitIcon has its Phosphor SVG", missing.isEmpty, missing.joined(separator: ", "))
            menuBarChecks()
            oldStore()
            // A transcript read again a tenth of a second after Claude writes, not a second (T-1037).
            AppModel.transcriptReadGap = 0.1
            SeedData.fill(model, now: .now)
            let barMenu = NSHostingMenu(rootView: MenuBarMenu().environment(model))
            barMenu.update()
            let titles = barMenu.items.filter { !$0.isSeparatorItem }.map(\.title)
            let focus = barMenu.items.first { $0.title == "Focus" }?.submenu
            focus?.update()
            let first = focus?.items.first?.title ?? ""
            check("the menu bar icon's menu: Open HQ first, then Reminders, New Task…, New Reminder…, Focus ▸, Restart HQ, Quit HQ (T-325, T-336)",
                  titles.first == "Open HQ" && titles.contains { $0.hasPrefix("Reminders") } && titles.contains("New Task…")
                  && titles.contains("New Reminder…") && titles.last == "Quit HQ" && titles.dropLast().last == "Restart HQ", "\(titles)")
            let firstTeam = model.menuBarRows.first.map { model.sessionTree.root(of: $0.session.id) }
            check("its Focus lists the teams that wait on the user first, names cut at 30",
                  model.menuBarRows.first.map { first == MenuBarMenu.title($0.session) } ?? false
                  && firstTeam.map { root in model.blockedSessions.contains { model.sessionTree.root(of: $0.id) == root } } ?? false
                  && (focus?.items ?? []).allSatisfy { ($0.title.components(separatedBy: " · ").first ?? "").count <= MenuBarMenu.nameLimit }
                  && (focus?.items.count ?? 0) == model.menuBarRows.count, "\(first), \(focus?.items.count ?? 0) of \(model.menuBarRows.count)")
            let appMenu = (NSApp.mainMenu?.items.first?.submenu?.items ?? []).filter { !$0.isSeparatorItem }.map(\.title)
            let quit = appMenu.firstIndex { $0.hasPrefix("Quit") }
            check("the HQ menu has Restart HQ right above Quit HQ (T-336)", quit.map { $0 > 0 && appMenu[$0 - 1] == "Restart HQ" } ?? false, "\(appMenu)")
            let restarts = model.restarts
            model.restart()
            check("Restart HQ in a test run is only counted", model.restarts == restarts + 1)
            await noticeChecks(model)
            await faceChecks(model)
            projectChecks(model)
            quickOpenChecks(model)
            projectCostChecks(model)
            pagePerfChecks(model)
            resizePerfChecks(model)
            indexPerfChecks(model)
            await projectManageChecks(model)
            await sessionChecks(model)
            await sessionFixChecks(model)
            await vaultChecks(model)
            await archiveChecks(model)
            await artifactLinkChecks(model)
            await projectArchiveChecks(model)
            await cliChecks(model)
            await cliFixChecks(model)
            await doingSinceChecks(model)
            await roleChecks(model)
            await cliTeamChecks(model)
            await cliSessionLifeChecks(model)
            await lateStartChecks(model)
            await githubFixChecks(model)
            await editorChecks(model)
            await slackChecks(model)
            labelChecks(model)
            spoolChecks(model)
            menuChecks(model)
            await sessionMenuBarChecks(model)
            keysChecks()
            await pageFixChecks(model)
            await stabilityChecks(model)
            storageChecks()
            pluginVersionChecks()
            await modelChecks(model)
            await undoStepChecks(model)
            await answerChecks(model)
            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// A store written by an older HQ (folders, archived sessions) opens, with its sessions.
    private static func oldStore() {
        guard let path = ProcessInfo.processInfo.environment["HQ_OLD_STORE"], !path.isEmpty else { return }
        do {
            let storage = try Storage(url: URL(fileURLWithPath: path))
            let sessions = storage.sessions()
            check("an older store opens with its sessions", !sessions.isEmpty, "\(sessions.count) sessions")
            check("its ended sessions are closed", sessions.filter { $0.status.state == .ended }.allSatisfy { $0.closedAt != nil })
        } catch {
            check("an older store opens with its sessions", false, "\(error)")
        }
    }

    // MARK: Notifications

    private static func noticeChecks(_ model: AppModel) async {
        check("who waits counts sessions that wait and pings, never a review nor a reminder (T-893, T-919)",
              !model.waitingReviews.isEmpty && model.waitingCount == model.waitingItems.count
                && !model.waitingItems.contains { $0.pings.contains { $0.kind == .reminder } } && !model.dueReminders.isEmpty
                && !model.waitingItems.contains { item in model.waitingReviews.contains { item.id.contains($0.url) } },
              "\(model.waitingReviews.count) reviews, \(model.waitingCount) waiting")
        // T-319: a review request stays orange in the Review group until reviewed; Dismiss puts it away until it changes.
        if let review = require("a review waiting in the seed", model.waitingReviews.first(where: { !model.inLater.contains($0.url) }) ?? model.waitingReviews.first) {
            model.dismissReview(review.url)
            let listed = { (filter: PRFilter) in AppModel.prListed(model.prInbox, under: filter).contains { $0.item.url == review.url } }
            let inActive = listed(.active)
            let inAll = listed(.all) && model.prInbox[.dismissed]?.joined().contains { $0.url == review.url } == true
            check("Dismiss takes it out of the Review group, no longer orange, \"Dismissed\" (T-693, T-868)",
                  !model.waitingReviews.contains { $0.url == review.url } && !model.waitsForReview(review)
                    && model.prGroup(review) == .dismissed && model.reviewText(review) == "Dismissed", model.reviewText(review))
            check("a dismissed review is in Dismissed, not Waiting on others (T-1039), listed under All, not under Active", !inActive && inAll
                  && model.prInbox[.waiting]?.joined().contains { $0.url == review.url } != true,
                  "active \(inActive), all \(inAll), approved \(review.approved), later \(model.inLater.contains(review.url))")
            model.undoManager?.undo()
            check("and Undo brings it back", model.waitingReviews.contains { $0.url == review.url })
            await undoStep(model)
            model.dismissReview(review.url)
            let saved = model.github
            if var asked = saved, let index = asked.items.firstIndex(where: { $0.url == review.url }) {
                asked.items[index].reviewRequestedAt = .now.addingTimeInterval(60)
                model.github = asked
                check("a new review request brings a dismissed one back", model.waitingReviews.contains { $0.url == review.url })
            }
            if var pushed = saved, let index = pushed.items.firstIndex(where: { $0.url == review.url }) {
                pushed.items[index].lastCommitAt = .now.addingTimeInterval(60)
                model.github = pushed
                check("a new commit brings a dismissed one back, orange", model.waitingReviews.contains { $0.url == review.url } && model.waitsForReview(pushed.items[index])
                      && model.reviewText(pushed.items[index]) == PRRow.reviewText(pushed.items[index], waits: true))
            }
            model.github = saved
            model.undoManager?.undo()
        }
        // T-818: Dismiss on one of the user's PRs hides it from the inbox until it changes; All shows it, "Dismissed".
        if let own = model.ownPullRequests.first {
            let filter = model.prFilter
            model.prFilter = .active
            await undoStep(model)
            model.dismissReview(own.url)
            let hidden = !model.ownPullRequests.contains { $0.url == own.url }
            model.prFilter = .all
            check("Dismiss takes one of the user's PRs out of the inbox; All shows it, \"Dismissed\" (T-818)",
                  hidden && model.ownPullRequests.contains { $0.url == own.url } && model.reviewText(own) == "Dismissed" && model.isDismissed(own),
                  "hidden \(hidden), \(model.reviewText(own))")
            model.prFilter = .active
            let saved = model.github
            if var commented = saved, let index = commented.items.firstIndex(where: { $0.url == own.url }) {
                commented.items[index].activity.append(.init(kind: .commented, author: "a-bot[bot]", bot: true, at: .now.addingTimeInterval(60)))
                commented.items[index].activity.append(.init(kind: .commented, author: own.author, at: .now.addingTimeInterval(60)))
                model.github = commented
                check("a bot's comment or the user's own doesn't bring it back", !model.ownPullRequests.contains { $0.url == own.url })
                commented.items[index].activity.append(.init(kind: .commented, author: "noor", at: .now.addingTimeInterval(60)))
                model.github = commented
                check("someone else's comment brings it back", model.ownPullRequests.contains { $0.url == own.url })
            }
            if var pushed = saved, let index = pushed.items.firstIndex(where: { $0.url == own.url }) {
                pushed.items[index].lastCommitAt = .now.addingTimeInterval(60)
                model.github = pushed
                check("so does a new commit", model.ownPullRequests.contains { $0.url == own.url } && model.reviewText(pushed.items[index]) != "Dismissed")
            }
            model.github = saved
            model.undoManager?.undo()
            check("and Undo brings it back", model.ownPullRequests.contains { $0.url == own.url })
            // T-1039: a dismissed draft goes to Dismissed, not Drafts.
            if let draft = model.allOwnPullRequests.first(where: { $0.state == .draft }) {
                await undoStep(model)
                model.dismissReview(draft.url)
                let inDrafts = model.prInbox[.drafts]?.joined().contains { $0.url == draft.url } == true
                check("a dismissed draft is in Dismissed, not Drafts (T-1039)", model.prGroup(draft) == .dismissed && !inDrafts, "in drafts \(inDrafts)")
                model.undoManager?.undo()
            }
            model.prFilter = filter
        } else {
            check("the seed has a PR of the user's", false)
        }
        check("who waits breathes for what came after the user last looked", model.waitsBreathe)
        model.lookedAtWaits()
        check("and holds still once they look", !model.waitsBreathe)
        // A ping (T-893): a session's next words take its unread one's place; read, it leaves the session.
        guard let seeded = model.notices.first(where: { $0.kind == .session && $0.readAt == nil }), let pinger = seeded.source else {
            return check("a ping in the seed", false)
        }
        model.ping("Retry budget merged: restart HQ", source: pinger, links: model.defaultLinks(forSession: pinger))
        let row = model.notices.first { $0.source == pinger && $0.readAt == nil }
        check("a session's next ping takes its unread one's place, on its session", model.notices.filter { $0.source == pinger && $0.readAt == nil }.count == 1
              && row?.count == 2 && row?.text == "Retry budget merged: restart HQ" && model.session(pinger)?.ping?.text == row?.text, "\(String(describing: row))")
        if let id = row?.id {
            model.markRead(id, by: "the self-test")
            check("read, it leaves its session and who waits", model.session(pinger)?.ping == nil && !model.waitingItems.contains { $0.pings.contains { $0.id == id } })
            model.setDone(id, false)
            check("and unread, it's back", model.session(pinger)?.ping?.id == id)
        }
        let reminder = model.remind("Call noor", at: .now.addingTimeInterval(-1), links: ["task:13"])
        model.fireDue()
        // T-919: a due reminder counts on the Reminders button and the menu bar mark, not in who waits nor on the Dock.
        let counted = PageCounts(model)
        check("a due reminder gives a banner and counts on Reminders, not in who waits (T-919, T-921)",
              !model.waitingItems.contains { $0.pings.contains { $0.id == reminder.id } } && model.dueReminders.contains { $0.id == reminder.id }
              && counted.needs == model.waitingItems.count && counted.due == model.dueReminders.count
              && model.ghosttyLog.contains { $0.hasPrefix("banner Reminder: Call noor") }, "\(counted.needs) waiting, \(counted.due) due")
        // T-963: the section bar's counts, each from its one source.
        // Pull Requests: each PR in Review, Fix or Merge once, a stacked one in its base's entry or alone in its own group.
        let inbox = model.prInbox(searched: false)
        let toDo = Set([PRGroupKind.review, .fix, .merge].flatMap { (inbox[$0] ?? []).joined().map(\.url) }).count
        check("the section bar counts who waits on Sessions, Review, Fix and Merge on Pull Requests, nothing on Tasks and Files (T-963)",
              counted.waits(in: .sessions) == model.waitingItems.count && counted.waits(in: .pullRequests) == toDo
              && counted.waits(in: .tasks) == 0 && counted.waits(in: .files) == 0, "\(counted.waits(in: .sessions)) sessions, \(counted.prs) of \(toDo) PRs")
        model.syncMenuSoon()
        model.flushMenu()
        check("the menu bar mark counts who waits and the reminders due, the Dock who waits alone",
              MenuBarIcon.shared.count == counted.needs + counted.due && NSApp.dockTile.badgeLabel == (counted.needs > 0 ? "\(counted.needs)" : nil),
              "mark \(String(describing: MenuBarIcon.shared.count)), Dock \(String(describing: NSApp.dockTile.badgeLabel))")
        check("the menu bar mark's tooltip says both counts", MenuBarIcon.summary(needs: 2, due: 1) == "2 need you, 1 reminder due"
              && MenuBarIcon.summary(needs: 0, due: 3) == "3 reminders due" && MenuBarIcon.summary(needs: 0, due: 0) == nil)
        // T-925: the mark blinks while a session asks, until it's answered or the user looks; never in a test copy.
        let sessionsBefore = model.sessions
        model.lookedAtWaits()
        check("nothing new asks since the user looked: the mark holds still", !model.menuBarBlinks)
        if let asker = model.gridSessions.first(where: { $0.isRunning && $0.tty != nil }) {
            var item = asker
            item.status = SessionStatus(state: .waiting(.question), since: .now)
            model.put(item)
            check("a session that asks blinks the menu bar mark (T-925)", model.menuBarBlinks)
            model.syncMenuSoon()
            model.flushMenu()
            check("never in a test copy", Motion.still && !MenuBarIcon.shared.blinking)
            model.lookedAt(tty: asker.tty ?? "")
            check("a look at its terminal stops it", !model.menuBarBlinks)
            item.status = SessionStatus(state: .waiting(.plan), since: .now)
            model.put(item)
            check("its next question, a plan, blinks again", model.menuBarBlinks)
            model.lookedAtWaits()
            check("HQ coming to the front stops it", !model.menuBarBlinks)
            item.status = SessionStatus(state: .failed, since: .now)
            model.put(item)
            check("a failed session doesn't blink it", !model.menuBarBlinks)
            item.status = SessionStatus(state: .idle, since: .now)
            model.put(item)
            let pinged = model.ping("Ready to check", source: asker.id)
            check("nor does a ping", !model.menuBarBlinks)
            model.removeNotice(pinged.id)
        } else {
            check("a running session with a terminal to ask", false)
        }
        model.sessions = sessionsBefore
        // T-921: no Important: one stored quiet before v20.1 gives its banner too.
        let quiet = Notice(kind: .reminder, level: .update, text: "Water the ficus", at: .now, dueAt: .now.addingTimeInterval(-1))
        model.notices.append(quiet)
        model.fireDue()
        check("every due reminder gives a banner, one stored quiet too (T-921)", model.ghosttyLog.contains { $0.hasPrefix("banner Reminder: Water the ficus") }
              && model.dueReminders.contains { $0.id == quiet.id })
        model.notices.removeAll { $0.id == quiet.id }
        model.setDone(reminder.id, true)
        check("Done completes it: it leaves Due", !model.dueReminders.contains { $0.id == reminder.id })
        model.setDone(reminder.id, false)
        check("and undone, it's due again", model.dueReminders.contains { $0.id == reminder.id })
        model.snooze(reminder.id, until: .now.addingTimeInterval(3600))
        check("When puts it off until its time", model.upcomingReminders.contains { $0.id == reminder.id } && !model.dueReminders.contains { $0.id == reminder.id })
        if let index = model.notices.firstIndex(where: { $0.id == reminder.id }) { model.notices[index].dueAt = .now.addingTimeInterval(-1) }
        model.fireDue()
        check("it comes back when it's due", model.dueReminders.contains { $0.id == reminder.id })
        model.editReminder(reminder.id, text: "Call noor at 4", due: .now.addingTimeInterval(7200))
        let edited = model.notices.first { $0.id == reminder.id }
        check("an edited reminder takes its words and time", edited?.text == "Call noor at 4"
              && model.upcomingReminders.contains { $0.id == reminder.id })
        model.editReminder(reminder.id, text: "Call noor now", due: nil)
        check("with no time, it's due now", model.dueReminders.contains { $0.id == reminder.id })
        // T-893: the toolbar's Reminders: due ones first, then later ones; a mark, a face or a banner open it on the reminder.
        check("Reminders lists it as due", model.dueReminders.contains { $0.id == reminder.id }
              && model.remindersSummary.contains("due"), model.remindersSummary)
        model.showReminder(model.notices.first { $0.id == reminder.id } ?? reminder)
        check("its mark opens the Reminders popover on it", model.remindersShown && model.reminderShown == reminder.id && model.modal == nil)
        model.remindersShown = false
        model.addReminder("Water the plants", at: .now.addingTimeInterval(7200))
        let added = model.notices.last { $0.text == "Water the plants" }
        check("the popover's field adds one at its time, shown", added?.dueAt != nil && model.upcomingReminders.contains { $0.id == added?.id }
              && model.reminderShown == added?.id)
        if let added { model.removeNotice(added.id) }
        check("In 1 Hour on its banner puts it off an hour", model.actOnBanner("hour", opens: "notice:\(reminder.id.uuidString)")
              && model.upcomingReminders.contains { $0.id == reminder.id })
        check("Done on its banner completes it; a click on the banner itself isn't an action",
              model.actOnBanner("done", opens: "notice:\(reminder.id.uuidString)") && model.notices.first { $0.id == reminder.id }?.readAt != nil
              && !model.actOnBanner("com.apple.UNNotificationDefaultActionIdentifier", opens: "notice:\(reminder.id.uuidString)"))
        model.setDone(reminder.id, false)
        model.editReminder(reminder.id, text: "Call noor now", due: nil)
        for row in model.notices where row.readAt == nil && row.kind != .reminder { model.markRead(row.id, by: "the self-test") }
        for row in model.notices where row.kind == .reminder && row.dueAt == nil { model.setDone(row.id, true) }
        // T-893: what people wrote on a PR since the user last looked shows on its row; GitHub adds no notification.
        guard var snapshot = model.github, let index = snapshot.items.firstIndex(where: { $0.mine && $0.kind == .pullRequest && $0.state == .open }) else {
            return check("a PR of the user's in the fixture", false)
        }
        unreadChecks(model, snapshot: snapshot, index: index)
        snapshot = model.github ?? snapshot
        itemLineChecks(model, pr: snapshot.items[index])
    }

    /// A PR's new comments (T-893): what people wrote since its read mark and the user's own last word; opening it,
    /// Mark as Read and reading it on github.com clear them; a mention outside the inbox shows in Replies while new.
    private static func unreadChecks(_ model: AppModel, snapshot: GitHubSnapshot, index: Int) {
        let saved = snapshot
        var snapshot = snapshot
        let url = snapshot.items[index].url, viewer = snapshot.viewer
        let rows = model.notices.count
        model.seen[AppModel.readKey(url)] = .now.addingTimeInterval(-60)
        snapshot.items[index].activity = [
            .init(kind: .commented, author: "theo", at: .now.addingTimeInterval(-120), text: "Before the mark"),
            .init(kind: .approved, author: "noor", at: .now.addingTimeInterval(-30)),
            .init(kind: .commented, author: "codecov", bot: true, at: .now.addingTimeInterval(-30), text: "Coverage"),
            .init(kind: .approved, author: "lea", at: .now.addingTimeInterval(-20), text: "Nice", url: url + "#pullrequestreview-1"),
            .init(kind: .reviewed, author: "theo", at: .now.addingTimeInterval(-10), url: url + "#pullrequestreview-2"),
        ]
        model.github = snapshot
        let item = snapshot.items[index]
        check("a PR counts what people wrote since the user looked: words, a review; not a bare approval, a bot or older (T-893)",
              model.newActivity(item).map(\.author) == ["lea", "theo"], "\(model.newActivity(item).map(\.author))")
        check("and GitHub adds no notification", model.notices.count == rows)
        var answered = snapshot
        answered.items[index].activity.append(.init(kind: .commented, author: viewer, at: .now.addingTimeInterval(-5), text: "Done"))
        model.github = answered
        check("the user's own comment after them reads them", model.newActivity(answered.items[index]).isEmpty)
        model.github = snapshot
        model.open(.github(url))
        check("opening the PR reads it, at the first new one", model.newActivity(item).isEmpty && model.githubPage?.page == url + "#pullrequestreview-1",
              "\(String(describing: model.githubPage))")
        model.closeModal()
        model.markGitHubUnread(url)
        check("Mark as Unread makes the last one new again", model.newActivity(item).map(\.author) == ["theo"])
        model.markGitHubRead(url)
        check("Mark as Read reads it", model.newActivity(item).isEmpty && model.canMarkUnread(item))
        model.markGitHubUnread(url)
        model.noteThreads([GitHubThreads.Thread(reason: "author", url: url, title: item.title, updatedAt: .now)])
        check("unread on GitHub, it stays new", !model.newActivity(item).isEmpty)
        model.noteThreads([])
        check("read on github.com, it's read in HQ", model.newActivity(item).isEmpty)
        guard let issue = snapshot.items.first(where: { $0.kind == .issue }) else { return check("an issue in the fixture", false) }
        model.seen[AppModel.readKey(issue.url)] = nil
        let mention = GitHubThreads.Thread(reason: "mention", url: issue.url, title: issue.title, updatedAt: .now,
                                           latest: .init(kind: .commented, author: "noor", at: .now, text: "@alex can you look?"))
        model.noteThreads([mention])
        check("a mention outside the inbox shows in Replies while it's new", model.prInbox[.replies]?.joined().map(\.url) == [issue.url]
              && model.reviewText(issue) == "Open" && model.prDate(issue).what == "Mentioned you",
              "\(model.prReplies.map(\.url)) \(model.reviewText(issue))")
        model.open(.github(issue.url))
        model.closeModal()
        check("opened, it leaves Replies", model.prInbox[.replies] == nil)
        model.noteThreads([])
        model.github = saved
    }

    /// Copy and a drag to Ghostty give each item's line: its kind, key and title (T-348, T-358); Remind Me… opens New
    /// Reminder about the item (T-343); leaving a PR's page asks GitHub again (T-366).
    private static func itemLineChecks(_ model: AppModel, pr: GitHubItem) {
        let task = model.tasks.first { !$0.title.isEmpty }
        let session = model.sessions.first
        let file = model.files.first
        let artifact = model.artifacts.first
        check("a task's line is its kind, key and title", task.map { model.line(of: .task($0.id)) == "Task \($0.key): \($0.title)" } ?? false)
        check("a PR's names its repository and number", model.line(of: .github(pr.url)) == "PR \(pr.repo)#\(pr.number): \(pr.title)", model.line(of: .github(pr.url)))
        check("a session's, its id and name", session.map { model.line(of: .session($0.id)) == "Session \($0.id): \($0.name)" } ?? false)
        check("a file's, the name hq file show takes", file.map { model.line(of: .file($0.id)) == "File \"\($0.id.replacingOccurrences(of: ".md", with: ""))\"" } ?? false,
              file.map { model.line(of: .file($0.id)) } ?? "no file")
        check("an artifact's, its address and title", artifact.map { model.line(of: .artifact($0.id)) == "Artifact \($0.id.absoluteString): \($0.title)" } ?? false)
        check("a PR HQ doesn't know, from its address", model.line(of: .github("https://github.com/acme/api/issues/9")) == "Issue acme/api#9")
        check("and its icon is its kind's until GitHub brings it", GitHubStateIcon.icon("https://github.com/acme/api/issues/9", nil) == .issue
              && GitHubStateIcon.icon("https://github.com/acme/api/pull/10", nil) == .pullRequest && GitHubStateIcon.icon(pr.url, pr) == KitIcon.github(pr))
        if let task = require("a task with a title", task) {
            model.closeModal()
            model.beginReminder(about: .task(task.id))
            check("Remind Me… opens New Reminder about the item", model.modal == .newReminder && model.reminderAbout == .task(task.id))
            model.closeModal()
            model.beginReminder()
            check("New Reminder… alone is about nothing", model.reminderAbout == nil)
            model.closeModal()
        }
        let asked = model.githubAsks
        model.open(.github(pr.url))
        model.closeModal()
        check("leaving a PR's page asks GitHub again soon (T-366)", model.githubAsks == asked + 1)
    }

    /// The menu bar shows HQ's ring and dot): a template at rest, orange while something needs the user.
    private static func menuBarChecks() {
        func ink(_ image: NSImage, _ x: Int, _ y: Int) -> CGFloat {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: [.ctm: AffineTransform(scale: 2)]) else { return 0 }
            return NSBitmapImageRep(cgImage: cg).colorAt(x: x * cg.width / 18, y: y * cg.height / 18)?.alphaComponent ?? 0
        }
        let quiet = MenuBarIcon.mark(color: nil)
        let needs = MenuBarIcon.mark(color: Ink.needsYouNS)
        // In an 18 pt square: the ring's right side at (15, 9), the dot at (5, 5), nothing at the center.
        check("the menu bar mark is HQ's ring and dot, not a bell", ink(quiet, 15, 9) > 0.5 && ink(quiet, 5, 5) > 0.5 && ink(quiet, 9, 9) < 0.1,
              "ring \(ink(quiet, 15, 9)), dot \(ink(quiet, 5, 5)), center \(ink(quiet, 9, 9))")
        check("a template at rest, orange while something needs the user", quiet.isTemplate && !needs.isTemplate)
        let count = MenuBarIcon.countTitle(3)
        check("its count is drawn orange, never in the menu bar's dark text", count.string == "3"
              && (count.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == Ink.needsYouNS)
    }

    /// Slack links (T-312, T-313): on a task and a reminder, named after their message; opened in Slack; the token; a
    /// copied link offered once.
    private static func slackChecks(_ model: AppModel) async {
        func settle() async { try? await Task.sleep(for: .milliseconds(200)) }
        let url = SlackService.fixtureLink
        let route = ModalRoute.slack(url)
        check("a Slack link is its own kind of link, by its keys too", ModalRoute(itemKey: route.selectionKey) == route
              && ModalRoute(noticeKey: route.selectionKey) == route && ModalRoute(selectionKey: route.selectionKey) == route)
        guard let task = model.addTask(status: .todo, title: "Slack target") else { return check("a task for a Slack link", false) }
        check("Link… takes a pasted Slack link as one", LinkPicker.matches(model, task: task.id, query: url).first == route)
        let linked = agent("task link", ["task": task.key, "item": url])
        check("hq task link links a Slack message, named after it: who, where, its first line", linked["error"] == nil
              && model.outputs(ofTask: task.id).contains(route)
              && model.title(of: route) == "Julien in #registry: Can you check the eu-west upload retries before Monday?" && model.shortTitle(of: route) == "#registry",
              "\(linked) · \(model.title(of: route)) · \(model.shortTitle(of: route))")
        let shown = (agent("task show", ["task": task.key])["linked"] as? [JSONObject]) ?? []
        check("hq task show lists it as a Slack link", shown.contains { $0["kind"] as? String == "slack" && $0["url"] as? String == url }, "\(shown)")
        let modal = model.modal
        model.open(route)
        check("opening it goes to Slack, not a sheet", model.slackLog.last == url && model.modal == modal)
        let other = "https://example.slack.com/archives/C0EXAMPLE2/p1762500000000200"
        check("a Slack link not read yet is named by its kind", model.title(of: .slack(other)) == "Slack message" && model.shortTitle(of: .slack(other)) == "Slack"
              && model.title(of: .slack("https://example.slack.com/archives/C0EXAMPLE2")) == "Slack channel")
        model.unlink(route, from: task.id)
        check("and unlinks", !model.isLinked(route, to: task.id))

        let reminder = agent("remind", ["text": "Answer Julien", "at": "in 2h", "link": url])
        let reminded = model.notices.last
        check("hq remind --link takes a Slack link", reminder["error"] == nil && reminded?.links == [route.selectionKey], "\(reminder)")
        if let reminded { model.removeNotice(reminded.id) }

        model.setSlackToken("xoxp-selftest")
        await expect("a Slack token names its account in Settings", model.slackAccount == SlackService.fixtureAccount)
        model.setSlackToken(nil)
        await expect("and removing it forgets the account", model.slackAccount == nil)

        // The clipboard, as a test run keeps it: its Slack link comes every time, until × drops that copy (T-333).
        SlackClipboard.testText = "see \(url)"
        SlackClipboard.testChange += 1
        let first = await model.copiedSlackLink()
        let again = await model.copiedSlackLink()
        model.dropCopiedLink(url)
        let dropped = await model.copiedSlackLink()
        SlackClipboard.testChange += 1
        let copiedAgain = await model.copiedSlackLink()
        check("a copied Slack link comes every time, until × drops that copy; copied again, it comes again",
              first == url && again == url && dropped == nil && copiedAgain == url, "\([first, again, dropped, copiedAgain])")
        SlackClipboard.testText = "https://github.com/acme/registry/pull/77"
        SlackClipboard.testChange += 1
        let notSlack = await model.copiedSlackLink()
        check("and nothing else on the clipboard comes", notSlack == nil)
        SlackClipboard.testText = nil
        SlackClipboard.testChange += 1
        check("a task or reminder made from a Slack link is named after its message", model.name(fromSlack: url) == "Can you check the eu-west upload retries before Monday?"
              && model.name(fromSlack: other) == "Slack message")

        // New Task… (T-332) and the links of a form being written (T-333).
        check("Link… for a form offers tasks by key, minus what the form links", LinkPicker.matches(model, query: task.key, leaving: []).first == .task(task.id)
              && !LinkPicker.matches(model, query: task.key, leaving: [.task(task.id)]).contains(.task(task.id))
              && LinkPicker.matches(model, query: url, leaving: []).first == route)
        model.beginTask(.backlog)
        check("New Backlog Task… opens its sheet for a backlog task", model.modal == .newTask(.backlog) && model.title(of: .newTask(.backlog)) == "New Task"
              && ModalRoute.newTask(.backlog).selectionKey == "newTask:backlog")
        model.closeModal()
        if let made = model.addTask(status: .todo, title: "From the sheet", body: "Why", project: "Registry", links: [URL(string: url)!]) {
            check("a task added with a project, a description and links keeps them", made.project == "Registry" && made.body == "Why"
                  && made.links == [URL(string: url)!] && model.outputs(ofTask: made.id).contains(route))
            model.deleteTasks([made.id], action: "Delete")
        }
        model.deleteTasks([task.id], action: "Delete")
    }

    /// Settings › Keys and the menus agree both ways: it lists every menu shortcut, and each ⌘ key it lists under Everywhere is a menu's.
    private static func keysChecks() {
        // The system adds these to the Edit menu itself.
        let system: Set<Selector?> = [NSSelectorFromString("orderFrontCharacterPalette:"), NSSelectorFromString("startDictation:")]
        func shortcut(_ item: NSMenuItem) -> String? {
            guard !item.keyEquivalent.isEmpty, !system.contains(item.action) else { return nil }
            let key = item.keyEquivalent
            var flags = item.keyEquivalentModifierMask
            if key.count == 1, key.uppercased() == key, key.lowercased() != key { flags.insert(.shift) }
            let names: [String: String] = ["\r": "Return", "\u{7f}": "⌫", "\u{8}": "⌫", "-": "−",
                                           String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!): "↑",
                                           String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!): "↓"]
            let mods = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { flags.contains($0.0) }.map(\.1).joined()
            return mods + (names[key] ?? key.uppercased())
        }
        var menus: [String: String] = [:]
        // Hidden items too: a second key for one command (Quick Open's ⌘P) is a hidden item.
        var hidden: Set<String> = []
        func walk(_ menu: NSMenu) {
            menu.update()
            for item in menu.items {
                if let key = shortcut(item) { if item.isHidden || item.isAlternate { hidden.insert(key) } else { menus[key] = item.title } }
                if let sub = item.submenu { walk(sub) }
            }
        }
        if let main = NSApp.mainMenu { walk(main) }
        func tokens(_ list: [(String, String)]) -> Set<String> {
            Set(list.flatMap { $0.1.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init) })
        }
        // The Mac's own: every app has them, Settings › Keys doesn't repeat them.
        let standard: Set<String> = ["⌘Q", "⌘H", "⌥⌘H", "⌘W", "⌥⌘W", "⌘M", "⌘C", "⌘X", "⌘V", "⌥⇧⌘V", "⌘A", "⌘Z", "⇧⌘Z", "⌘,", "⌃⌘F", "⌘?"]
        let listed = tokens(KeysSettings.all)
        let unlisted = menus.filter { !standard.contains($0.key) && !listed.contains($0.key) }.map { "\($0.value) \($0.key)" }.sorted()
        check("Settings › Keys lists every menu shortcut (\(menus.count) in the menus)", !menus.isEmpty && unlisted.isEmpty, unlisted.joined(separator: ", "))
        // App.swift's key monitor: second keys for Quick Open and Zoom In.
        let monitored: Set<String> = ["⌘P", "⌘="]
        let missing = tokens(KeysSettings.keys).filter { $0.contains("⌘") && menus[$0] == nil && !hidden.contains($0) && !monitored.contains($0) }.sorted()
        check("each ⌘ key Settings › Keys lists is in a menu", missing.isEmpty, missing.joined(separator: ", "))
    }

    /// A session that asked something while HQ was off: `hq hook` kept the event; HQ replays it at launch, with its time.
    private static func spoolChecks(_ model: AppModel) {
        let id = "5eed0000-5b00-4000-8000-000000000001"
        let asked = Date.now.addingTimeInterval(-3600)
        let event = "{\"hook_event_name\":\"PreToolUse\",\"session_id\":\"\(id)\",\"cwd\":\"/tmp\",\"tool_name\":\"AskUserQuestion\","
            + "\"tool_input\":{\"questions\":[{\"question\":\"Which bucket?\",\"options\":[{\"label\":\"A\"}]}]}}"
        let url = Store.directory.appending(path: HookSpool.fileName)
        try? HookSpool.line(.init(event: event, at: asked))?.write(to: url)
        model.replayPendingHooks()
        let item = model.session(id)
        check("an event kept while HQ was off replays at launch, with its time", item?.status.needsYou == true
              && item.map { abs($0.status.since.timeIntervalSince(asked)) < 1 } == true, "\(String(describing: item?.status))")
        check("and the kept events are gone", !FileManager.default.fileExists(atPath: url.path))
        model.sessions.removeAll { $0.id == id }
    }

    // MARK: Faces

    private static func faceChecks(_ model: AppModel) async {
        let open = model.sessions.filter { $0.closedAt == nil }
        let signatures = open.map(\.face.signature)
        check("no two open sessions share an animal and background (T-862)", Set(signatures).count == signatures.count, "\(signatures)")
        check("faces are animals by default (T-862)", open.allSatisfy { $0.face.style == .animals } && Look.shared.faces == .animals)
        check("the open sessions are all different animals", Set(open.map(\.face.animal.animal)).count == open.count,
              "\(open.map(\.face.animal.animal))")
        let covered = AnimalArt.eyesUnderHats()
        check("no hat's brim reaches an animal's eyes (T-903)", covered.isEmpty, "\(covered)")
        model.saveSessionsNow()
        model.waitForSessionSave()
        check("the sessions are saved off the main thread (T-683)", Storage.savedOnMain == false, String(describing: Storage.savedOnMain))
        let stored = (try? Storage(url: Store.url))?.sessions() ?? []
        check("a session's face salt survives a relaunch",
              open.allSatisfy { session in stored.first { $0.id == session.id }?.faceSalt == session.faceSalt } && !stored.isEmpty)
        // A new session's face is set apart from the open ones: its animal and background (T-862).
        let id = "5eed0000-face-4000-8000-000000000001"
        let faces = open.map(\.face)
        let new = AnimalFace(id: id, salt: model.faceSalt(for: id))
        check("a new session's animal shares neither animal nor background with an open one",
              model.faceSalt(for: id) == FaceSpec.salt(for: id, among: faces, style: .animals)
              && !faces.map(\.animal.animal).contains(new.animal) && !faces.map(\.animal.background).contains(new.background),
              "\(new.animal) on \(new.background) among \(faces.map(\.animal.signature))")
        // People: background and headwear, skin tone, skin group (T-293). Six open faces leave a skin tone free of the nine.
        let few = Array(open.prefix(6).map { FaceSpec(id: $0.cardID, salt: $0.faceSalt) })
        let person = FaceSpec(id: id, salt: FaceSpec.salt(for: id, among: few))
        let groups = Dictionary(grouping: few) { FacePalette.group(ofSkin: $0.skin) }.mapValues(\.count)
        check("with people, a new face shares no background and headwear, nor skin tone, with an open one, in the group they show least",
              !few.map(\.signature).contains(person.signature) && !few.map(\.skin).contains(person.skin)
              && groups[FacePalette.group(ofSkin: person.skin), default: 0] == FacePalette.SkinGroup.allCases.map { groups[$0] ?? 0 }.min(),
              "skin \(person.skin + 1) among \(few.map { $0.skin + 1 })")
        // Settings › Appearance › Faces: People turns every session into its person, the same salt; Animals back.
        Look.shared.faces = .people
        model.refreshFaces()
        check("Faces › People draws every session as its person", model.sessions.allSatisfy { $0.face.style == .people }
              && open.allSatisfy { model.session($0.id)?.face == FaceSpec(id: $0.cardID, salt: $0.faceSalt) })
        Look.shared.faces = .animals
        model.refreshFaces()
        // Randomize Face (T-334): another face at once, the open sessions not looked at; Undo gives the old one back.
        if let first = open.first {
            let menu = NSHostingMenu(rootView: SessionMenu(session: first).environment(model))
            menu.update()
            check("Randomize Face is out of a session's menu: a button in its window", !menu.items.contains { $0.title == "Randomize Face" })
            await undoStep(model)
            model.randomizeFace(first.id)
            let changed = model.session(first.id)?.faceSalt ?? first.faceSalt
            check("Randomize Face gives the session another face", changed != first.faceSalt && changed >= FaceSpec.tries)
            model.undoManager?.undo()
            check("and Undo gives the old one back", model.session(first.id)?.faceSalt == first.faceSalt || model.undoManager == nil)
            if var back = model.session(first.id) { back.faceSalt = first.faceSalt; model.put(back) }
        }
    }

    // MARK: Sessions

    /// A command through the socket's router, as `hq` sends it.
    @discardableResult
    static func agent(_ command: String, _ args: [String: String]) -> JSONObject {
        let object = agentReply(command, args)
        return object["result"] as? JSONObject ?? object
    }

    /// The whole reply, warnings included, as the socket makes it: what the call reads from disk first, then the call (T-471).
    static func agentReply(_ command: String, _ args: [String: String]) -> JSONObject {
        let request = JSON.data(["command": command, "args": args])
        let done = AgentPrepare.run(request)
        defer { done?() }
        return (try? JSONSerialization.jsonObject(with: AgentRouter.handle(request))) as? JSONObject ?? [:]
    }

    private static func hook(_ name: String, _ id: String, _ extra: String = "", pid: Int32? = nil, ghostty: Bool? = nil) {
        var args = ["event": "{\"hook_event_name\":\"\(name)\",\"session_id\":\"\(id)\",\"cwd\":\"\(FileManager.default.currentDirectoryPath)\"\(extra)}"]
        if let pid { args["pid"] = "\(pid)" }
        if let ghostty { args["ghostty"] = ghostty ? "true" : "false" }
        agent("hook", args)
    }

    private static func sessionChecks(_ model: AppModel) async {
        // Empty sessions (T-354): a spare the claude daemon starts outside Ghostty stays off the grid, and one that ends with
        // nothing in it leaves no record; one with a prompt stays in Closed Sessions.
        let spare = "5e550000-0000-4000-8000-0000000000a1"
        hook("SessionStart", spare, #","source":"startup""#, ghostty: false)
        check("a Claude outside Ghostty with no prompt yet stays off the grid", model.session(spare) != nil && !model.gridSessions.contains { $0.id == spare })
        hook("SessionEnd", spare, #","reason":"other""#)
        check("an empty session that ends leaves no record", model.session(spare) == nil && !model.closedSessions.contains { $0.id == spare })
        let quick = "5e550000-0000-4000-8000-0000000000a2"
        hook("SessionStart", quick, #","source":"startup""#, ghostty: true)
        check("a Claude in Ghostty shows on the grid before its first prompt", model.gridSessions.contains { $0.id == quick })
        hook("UserPromptSubmit", quick, #","prompt":"Look at the logs""#)
        hook("SessionEnd", quick, #","reason":"prompt_input_exit""#)
        check("a session with a prompt stays in Closed Sessions", model.closedSessions.first?.id == quick)
        var stale = SessionItem(id: "5e550000-0000-4000-8000-0000000000a3", status: SessionStatus(state: .ended, since: .now), cwd: "/tmp",
                                repo: "", branch: "", origin: nil, started: .now, order: 1)
        stale.closedAt = .now
        model.put(stale)
        model.forgetEmptySessions()
        check("an empty session already closed goes at the next sweep", model.session(stale.id) == nil && model.session(quick) != nil)
        model.sessions.removeAll { $0.id == quick }
        let id = "5e550000-0000-4000-8000-000000000001"
        let end = model.gridSessions.count
        hook("SessionStart", id, #","source":"startup""#)
        check("a new session joins the end of the grid", model.gridSessions.last?.id == id && model.gridSessions.count == end + 1)
        hook("UserPromptSubmit", id, #","prompt":"Harden the registry push path\nwith retries""#)
        check("the first prompt names the session", model.session(id)?.name == "Harden the registry push path")
        hook("PermissionRequest", id, #","tool_name":"Bash","tool_input":{"command":"kubectl rollout restart deploy/api"}"#)
        check("a permission request needs the user, with the command", model.session(id)?.reason == "Wants to run Bash · kubectl rollout restart deploy/api")
        hook("PostToolUse", id, #","tool_name":"Bash","tool_input":{"command":"gh pr create --fill"},"tool_response":{"stdout":"https://github.com/acme/registry/pull/999\n"}"#)
        check("a PR the session opens links to it", model.session(id)?.links == ["https://github.com/acme/registry/pull/999"])
        // The artifacts connector's publishes land as the Artifact tool's did; a republish dates and renames it; a read adds nothing (T-1029).
        func connector(_ tool: String, _ url: String, _ title: String) {
            let answer = #"[{"type":"text","text":"{\"slug\":\"0000\",\"title\":\"\#(title)\",\"url\":\"\#(url)\"}"},{"type":"text","text":"Watching."}]"#
            hook("PostToolUse", id, #","tool_name":"mcp__claude-artifacts__\#(tool)","tool_input":{},"tool_response":\#(answer)"#)
        }
        let made = URL(string: "https://claude.ai/artifact/selftest-connector")!
        connector("publish_files", made.absoluteString, "Push retries")
        let captured = model.artifacts.first { $0.id == made }
        check("a publish through the artifacts connector lands with its title and session",
              captured?.title == "Push retries" && captured?.session == id, "\(String(describing: captured))")
        if let index = model.artifacts.firstIndex(where: { $0.id == made }) { model.artifacts[index].published = .distantPast }
        connector("edit_version", made.absoluteString, "Push retries v2")
        let republished = model.artifacts.first { $0.id == made }
        check("a republish through the connector dates and renames it", republished?.title == "Push retries v2"
              && (republished?.published ?? .distantPast) > .now.addingTimeInterval(-60), "\(String(describing: republished))")
        connector("get_artifact", "https://claude.ai/artifact/selftest-read", "Read only")
        check("reading an artifact through the connector adds nothing", !model.artifacts.contains { $0.id.lastPathComponent == "selftest-read" })
        model.artifacts.removeAll { $0.id == made }
        hook("Stop", id, #","last_assistant_message":"Done.""#)
        check("Stop leaves the session done and unread, not orange", model.session(id)?.status.isNew == true && model.session(id)?.status.needsYou == false)
        // A /rename writes the transcript only: HQ sees it without waiting for the next prompt.
        let transcript = Store.url.path + "-transcript.jsonl"
        try? "{\"type\":\"ai-title\",\"aiTitle\":\"Registry push path\"}\n".write(toFile: transcript, atomically: false, encoding: .utf8)
        hook("Stop", id, ",\"transcript_path\":\"\(transcript)\"")
        await settleReads(model)
        check("Stop reads the transcript's title", model.session(id)?.name == "Registry push path", model.session(id)?.name ?? "-")
        func append(_ text: String) {
            guard let handle = FileHandle(forWritingAtPath: transcript) else { return }
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        }
        // A name HQ gave the session gives way to a /rename.
        model.renameSession(id, to: "Named by HQ")
        append("{\"type\":\"custom-title\",\"customTitle\":\"Registry retries\"}\n")
        await expect("a /rename shows within a second or two, over a name HQ gave", model.session(id)?.name == "Registry retries", model.session(id)?.name ?? "-")
        // Far past the end HQ reads, Claude's next title doesn't undo the /rename.
        append(String(repeating: "{\"type\":\"progress\"}\n", count: 4_000) + "{\"type\":\"ai-title\",\"aiTitle\":\"Something else\"}\n")
        hook("Stop", id, ",\"transcript_path\":\"\(transcript)\"")
        check("a /rename stays when Claude retitles later", model.session(id)?.name == "Registry retries", model.session(id)?.name ?? "-")
        check("the last /rename is found however far back", TranscriptTitle.lastRename(transcript) == "Registry retries")
        // The user renames it in HQ after: the old /rename doesn't come back.
        model.renameSession(id, to: "My own name")
        append("{\"type\":\"custom-title\",\"customTitle\":\"Registry retries\"}\n")
        hook("Stop", id, ",\"transcript_path\":\"\(transcript)\"")
        check("an old /rename doesn't undo the user's rename in HQ", model.session(id)?.name == "My own name", model.session(id)?.name ?? "-")
        // Esc or Ctrl+C in the terminal: no Stop comes; the transcript's interrupt makes the session idle.
        hook("UserPromptSubmit", id, #","prompt":"Go on""#)
        check("a prompt makes it work", model.session(id)?.status.state == .working)
        if let handle = FileHandle(forWritingAtPath: transcript) {
            let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(.now)
            handle.seekToEndOfFile()
            handle.write(Data(#"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]},"timestamp":"\#(stamp)"}"#.utf8))
            handle.write(Data("\n".utf8))
            try? handle.close()
        }
        await expect("Esc in its terminal stops Working within a second or two", model.session(id)?.status.state == .idle,
              String(describing: model.session(id)?.status.state))
        let order = model.gridSessions.map(\.id)
        await undoStep(model)
        model.moveSession(id, to: 0)
        check("a card moves to where it's dropped", model.gridSessions.first?.id == id)
        model.undoManager?.undo()
        await expect("Undo puts the cards back", model.gridSessions.map(\.id) == order, "\(model.gridSessions.map { $0.id.prefix(4) })")
        hook("SessionEnd", id, #","reason":"prompt_input_exit""#)
        check("an ended session leaves the grid for Closed", !model.gridSessions.contains { $0.id == id } && model.closedSessions.first?.id == id)
        let before = model.ghosttyLog.count
        model.open(id)
        check("Resume opens a Ghostty tab and puts the card at the end", model.ghosttyLog.count == before + 1
              && model.ghosttyLog.last?.contains("claude --resume \(id)") == true && model.gridSessions.last?.id == id)
        check("HQ's own Resume brings Ghostty forward with the new tab (T-488)", model.ghosttyLog.last?.hasSuffix("(behind)") == false, model.ghosttyLog.last ?? "-")
        hook("SessionStart", id, #","source":"resume""#)
        check("a resumed session runs again", model.session(id)?.isRunning == true && model.session(id)?.closedAt == nil)
        // Running in no terminal HQ knows: focusing it opens its modal, which says so, instead of nothing.
        if var lone = model.session(id) {
            let saved = lone
            lone.tty = nil
            model.put(lone)
            model.closeModal()
            let logged = model.ghosttyLog.count
            model.openFace(id)
            check("a running session with no known terminal opens its modal on a face click", model.modal == .session(id)
                  && model.ghosttyLog.count == logged, String(describing: model.modal))
            model.closeModal()
            model.put(saved)
        }
        // The task dropped on a card links to its session.
        model.link(task: 45, session: id)
        check("a task dropped on a card works on its session", model.tasks(of: id).map(\.id) == [45] && model.sessions(on: 45).contains { $0.id == id })
        // Ended, its face stays on the task, dimmed; a double-click on it asks before resuming.
        hook("SessionEnd", id, #","reason":"prompt_input_exit""#)
        check("an ended session's face stays on its task, after the open ones",
              !model.sessions(on: 45).contains { $0.id == id } && model.sessions(on: 45, includeEnded: true).last?.id == id)
        let asks = model.ghosttyLog.count
        model.openFace(id)
        check("a double-click on an ended face asks before resuming", model.ghosttyLog.last == "ask resume \(id)" && model.ghosttyLog.count == asks + 1)
        hook("SessionStart", id, #","source":"resume""#)
        // Close Session: /exit in its terminal, then the terminal closes once Claude has quit.
        if var item = model.session(id) {
            item.pid = 999_999
            item.tty = "/dev/ttys099"
            model.put(item)
            model.closeSession(id)
            model.processExited(999_999)
            check("Close Session types /exit, then closes its terminal once Claude quits",
                  model.ghosttyLog.suffix(2) == ["clear the input, then type /exit in /dev/ttys099", "close /dev/ttys099"], "\(model.ghosttyLog.suffix(2))")
            hook("SessionStart", id, #","source":"resume""#)
        }
        // A background session (claude --bg) has no Ghostty terminal: Focus attaches it in a new tab, Close Session stops it.
        if var item = model.session(id) {
            item.pid = 999_998
            item.tty = "/dev/ttys098"
            model.put(item)
            model.backgroundHandles[id] = "bg123456"
            let logged = model.ghosttyLog.count
            model.open(id)
            check("a background session's face looks for the tab that shows it, and never opens one",
                  model.ghosttyLog.last == "focus the tab titled \(item.name)" && !model.ghosttyLog.dropFirst(logged).contains { $0.hasPrefix("new tab") },
                  model.ghosttyLog.last ?? "-")
            model.closeSession(id)
            check("Close Session stops a background session, with no /exit typed", model.ghosttyLog.last == "claude stop bg123456"
                  && model.closingTerminals[999_998] == nil, model.ghosttyLog.last ?? "-")
            model.processExited(999_998)
            check("an ended background session forgets its handle", model.backgroundHandles[id] == nil)
            hook("SessionStart", id, #","source":"resume""#)
        }
        // Start Session from Its History… (Fork Session went, T-408): the form at its level, named ⑂, its conversation so far.
        if let original = model.session(id) {
            model.beginStart(history: id)
            let draft = model.startDraft
            model.startFromDraft()
            let started = model.sessions.last { $0.name == "\(original.name) ⑂" }
            check("Start Session from Its History… fills the form (that session's history and level, ⑂) and resumes its conversation as a new session HQ knows",
                  draft?.history == id && draft?.parent == original.parent && draft?.folder == original.cwd
                  && started.map { model.ghosttyLog.last?.contains("claude --resume \(id) --fork-session --session-id \($0.id)") == true } == true,
                  "\(String(describing: draft)), \(model.ghosttyLog.last ?? "-")")
            if let started { model.sessions.removeAll { $0.id == started.id } }
            model.closeModal()
        }
        // A review session shows on its PR from the start.
        let review = model.startSession(named: "Review #7", in: NSTemporaryDirectory(), pullRequest: "https://github.com/acme/registry/pull/7")
        check("a review session is linked to its PR", model.session(review)?.links == ["https://github.com/acme/registry/pull/7"])
        model.sessions.removeAll { $0.id == review }
    }

    // MARK: Two writers

    /// The user's editors and Undo beside sessions writing the same notes: nothing either wrote is lost unseen.
    private static func editorChecks(_ model: AppModel) async {
        let body = "Goal.\n\n## Done when\n- [ ] one\n- [ ] two\n\n## Status\nStarted."
        guard let task = model.addTask(status: .todo, title: "Written by two", body: body),
              let other = model.addTask(status: .todo, title: "Opened next", body: "Mine alone.") else { return check("two tasks to edit", false) }
        func session(_ text: String) { agent("task edit", ["task": task.key, "body": text]) }
        await undoStep(model)

        // The outline's editor.
        model.editingDescription = task.id
        session("Goal.\n\n## Status\nRewritten by a session.")
        model.editingDescription = nil
        check("an untouched editor, closed after a session wrote, writes nothing", model.task(task.id)?.body == "Goal.\n\n## Status\nRewritten by a session.",
              model.task(task.id)?.body ?? "-")
        model.setDescription(task.id, body)
        model.editingDescription = task.id
        model.outlineDraft?.text = body.replacingOccurrences(of: "- [ ] one", with: "- [x] one")
        session(body.replacingOccurrences(of: "Started.", with: "Merged in #418."))
        model.editingDescription = nil
        check("the user's tick and the session's Status, on other lines, both stay",
              model.task(task.id)?.body == body.replacingOccurrences(of: "- [ ] one", with: "- [x] one").replacingOccurrences(of: "Started.", with: "Merged in #418."),
              model.task(task.id)?.body ?? "-")
        let banners = model.ghosttyLog.count
        await undoStep(model)
        model.editingDescription = task.id
        model.outlineDraft?.text = "Mine."
        session("Theirs.")
        model.editingDescription = nil
        check("the same lines changed by both: the user's text, and a banner says so (T-893)", model.task(task.id)?.body == "Mine."
              && model.ghosttyLog.count == banners + 1 && model.ghosttyLog.last?.contains("changed while you edited it") == true && model.ghosttyLog.last?.hasSuffix("→ task:\(task.id)") == true,
              model.task(task.id)?.body ?? "-")
        model.undoManager?.undo()
        await expect("and Undo brings back the other", model.task(task.id)?.body == "Theirs.", model.task(task.id)?.body ?? "-")

        // The task window's editor, left by ⌘J (the Reminders popover closes it): the draft stays with its task.
        model.open(.task(task.id))
        model.beginModalDescription(task.id)
        model.descriptionDraft = "Typed in the window."
        model.showReminders()
        model.remindersShown = false
        model.open(.task(other.id))
        model.closeModal()
        check("a description left by ⌘J is saved in its task, never in the next one opened",
              model.task(task.id)?.body == "Typed in the window." && model.task(other.id)?.body == "Mine alone." && !model.modalEditingDescription,
              "\(model.task(task.id)?.body ?? "-") / \(model.task(other.id)?.body ?? "-")")

        // Undo puts back what the user's edit changed, not what a session changed since.
        await undoStep(model)
        model.setStatus(other.id, .doing)
        await undoStep(model)
        agent("task edit", ["task": other.key, "body": "A session's update."])
        model.undoManager?.undo()
        await expect("⌘Z after a session's change keeps that change", model.task(other.id)?.status == .todo && model.task(other.id)?.body == "A session's update.",
                     "\(String(describing: model.task(other.id)?.status)) \(model.task(other.id)?.body ?? "-")")
        // Quit and Restart HQ with editors open.
        model.editingDescription = other.id
        model.outlineDraft?.text = "Typed just before Quit."
        let noticesFile = Store.directory.appending(path: AppModel.noticesFile)
        try? FileManager.default.removeItem(at: noticesFile)
        _ = model.remind("The second before Quit", at: .now.addingTimeInterval(3600))
        model.saveForQuit()
        PromptWaits.shared.resume()
        check("Quit saves an open editor and the reminders of the last second", model.task(other.id)?.body == "Typed just before Quit."
              && model.editingDescription == nil && FileManager.default.fileExists(atPath: noticesFile.path), model.task(other.id)?.body ?? "-")
        let fields = Set(Mirror(reflecting: other).children.compactMap(\.label))
        // listKey: an old note's list, read for the move to one list, never written.
        let notWritten: Set<String> = ["id", "created", "modified", "path", "listKey"]
        check("Undo knows every field of a task note", fields.subtracting(notWritten) == Set(TaskItem.noteFields.map(\.name)),
              "\(fields.symmetricDifference(TaskItem.noteFields.map(\.name)).subtracting(notWritten))")
        model.deleteTasks([task.id, other.id])

        // notifications.json: a row a newer build wrote costs that row only; a field added later never empties the file.
        let rows = #"{"notices":[{"kind":"reminder","level":"important","text":"Kept","at":"2026-11-10T09:00:00Z"},{"kind":"someday","level":"update","text":"New kind","at":"2026-11-10T09:00:00Z"}],"bellSeenAt":"2026-11-10T09:00:00Z"}"#
        let store = try? AppModel.noticeDecoder.decode(NoticeStore.self, from: Data(rows.utf8))
        check("reminders.json: a row HQ can't read costs that row, a missing field takes its default",
              store?.notices.map(\.text) == ["Kept"] && store?.dropped == 1 && store?.notices.first?.count == 1)
        // v19's notification center, once (T-893): reminders and a fresh unread ping stay, a review put Later becomes a
        // reminder, an unread GitHub row shows on its PR; updates, read rows and old pings go.
        let pr = "https://github.com/acme/registry/pull/9999"
        let seen = model.seen
        defer { model.seen = seen }
        model.seen[AppModel.readKey(pr)] = nil
        let hourAgo = Date.now.addingTimeInterval(-3600)
        var old = NoticeStore()
        old.notices = [
            Notice(kind: .reminder, level: .important, text: "Call the bank", at: hourAgo, dueAt: .now.addingTimeInterval(3600)),
            Notice(kind: .session, level: .important, source: "s-fresh", text: "Restart HQ", at: hourAgo),
            Notice(kind: .session, level: .important, source: "s-old", text: "Old ping", at: .now.addingTimeInterval(-3 * 86_400)),
            Notice(kind: .session, level: .update, source: "s-news", text: "Step 2 done", at: hourAgo),
            Notice(kind: .github, level: .update, source: pr, text: "noor commented", at: hourAgo),
            Notice(kind: .github, level: .update, source: pr, text: "read before", at: hourAgo, readAt: hourAgo),
        ]
        old.reviewsLater = [pr: .now.addingTimeInterval(7200)]
        let moved = model.migrated(old)
        check("v19's notifications move once: reminders and a fresh ping stay, a review put Later becomes a reminder (T-893)",
              Set(moved.notices.map(\.text)) == ["Call the bank", "Restart HQ", "Review registry #9999"]
                && moved.notices.first { $0.text == "Review registry #9999" }?.links == [ModalRoute.github(pr).selectionKey],
              "\(moved.notices.map(\.text))")
        check("and an unread GitHub row shows as new on its PR", model.seen[AppModel.readKey(pr)] == hourAgo.addingTimeInterval(-1))
    }

    // MARK: Vault

    /// The two lists' notes (v15) on a scratch vault: the move to one list with its backup (v16, T-471), a quit in its
    /// middle, then edits through the tree.
    private static func vaultChecks(_ model: AppModel) async {
        func settle(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)) }
        let root = URL(fileURLWithPath: Store.url.path + "-vault")
        let tasks = root.appending(path: "hq/tasks")
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: Store.backups)
        try? FileManager.default.createDirectory(at: tasks, withIntermediateDirectories: true)
        let old: [(Int, String)] = [
            (1, "---\ntitle: Backlog idea\nstatus: todo\naliases: [idea]\nlist: backlog\norder: 1\n---\nKeep this **body**.\n"),
            (2, "---\ntitle: Next up\nstatus: todo\ntags: [registry]\nlist: backlog\norder: 2\n---\n"),
            (3, "---\ntitle: In progress\nstatus: doing\nsessions: [abc]\nlist: overview\norder: 5\n---\nBody.\n\n**2026-11-03 16:12 · Claude**: a note.\n"),
            // Done today: a done story stays in the list until archived by hand.
            (4, "---\ntitle: Finished\nstatus: done\nlist: backlog\norder: 4\ndone: \(NoteDate.minute(.now))\n---\n"),
        ]
        for (id, text) in old { try? text.write(to: tasks.appending(path: "T-\(id).md"), atomically: true, encoding: .utf8) }
        model.tasks = []
        model.files = []
        model.vault = Vault(vault: root)
        model.startVault()
        check("Tasks load until the first scan is in: none read on the main thread", model.vaultLoading && model.tasks.isEmpty, "\(model.tasks.count) tasks")
        await expect("the first scan moves the lists' notes to one list and reads them", !model.vaultLoading && model.taskTree.top() == [3, 1, 2, 4],
                     "\(model.taskTree.top())")
        let backups = (try? FileManager.default.contentsOfDirectory(atPath: Store.backups.path)) ?? []
        check("the migration backs up hq/tasks first", backups.contains { $0.hasPrefix("tasks-") && $0.hasSuffix(".zip") }, "\(backups)")
        func note(_ id: Int) -> FrontMatter { FrontMatter((try? String(contentsOf: tasks.appending(path: "T-\(id).md"), encoding: .utf8)) ?? "") }
        check("the Backlog's todo notes become backlog; doing and done stay", note(1).string("status") == "backlog"
              && note(2).string("status") == "backlog" && note(3).string("status") == "doing" && note(4).string("status") == "done")
        check("one list: no note keeps a list key, the overview's tasks come first", (1...4).allSatisfy { !note($0).has("list") }
              && note(3).string("order") == "1" && note(4).string("order") == "4", "\(note(3).text) \(note(4).text)")
        check("done keeps its date", note(4).string("done") != nil)
        check("the one-list plan goes once every note is written", !FileManager.default.fileExists(atPath: Store.oneListJournal.path))
        check("a note without a type keeps none", (1...4).allSatisfy { note($0).string("type") == nil })
        check("other keys and bodies stay byte for byte",
              note(1).list("aliases") == ["idea"] && note(1).body == "Keep this **body**.\n" && note(3).body.contains("**2026-11-03 16:12 · Claude**: a note."))
        let snapshot = (1...4).map { (try? String(contentsOf: tasks.appending(path: "T-\($0).md"), encoding: .utf8)) ?? "" }
        model.rescanVault()
        for _ in 0..<100 where model.vaultScanning { try? await Task.sleep(for: .milliseconds(20)) }
        check("a second run changes nothing", (1...4).map { (try? String(contentsOf: tasks.appending(path: "T-\($0).md"), encoding: .utf8)) ?? "" } == snapshot)
        check("the outline reads one list", model.taskTree.top() == [3, 1, 2, 4], "\(model.taskTree.top())")
        // Edits write only what changed, one Undo each.
        await undoStep(model)
        model.indent(4)
        await expect("Tab nests a task: parent written", note(4).string("parent") != nil, note(4).text)
        model.undoManager?.undo()
        await expect("Undo Indent puts it back at the top", note(4).string("parent") == nil && model.taskTree.top() == [3, 1, 2, 4], note(4).text)
        model.toggleBacklog([1])
        await expect("Move Out of the Backlog writes todo and moves nothing", note(1).string("status") == "todo" && model.taskTree.top() == [3, 1, 2, 4])
        // Review was a status: a task still in Review becomes doing.
        check("an old note in Review reads as doing", TaskStatus(parsing: "review") == .doing)
        model.changeTask(3, "Seed") { $0.review = "PR is ready" }
        model.migrateReviews()
        await expect("a task in Review moves on: no reason left", model.task(3)?.review == nil && !note(3).has("review"))
        model.setDescription(2, "- [ ] one\n- [ ] two")
        model.toggleCheckbox(2, at: 1)
        await expect("a checkbox ticks in the note", note(2).body == "- [ ] one\n- [x] two\n", note(2).body)
        // Nothing moves on its own (T-345): a task done days ago stays in its place through a vault read.
        model.setStatus(1, .done)
        model.changeTask(1, "Seed") { $0.done = Date.now.addingTimeInterval(-72 * 3600) }
        await settle()
        model.rescanVault()
        for _ in 0..<100 where model.vaultScanning { try? await Task.sleep(for: .milliseconds(20)) }
        check("a task done days ago stays in its place", model.taskTree.top() == [3, 1, 2, 4], "\(model.taskTree.top())")
        // A quit in the middle of one list: its plan, written first, finishes at the next scan, even over a note it wrote already.
        try? "---\ntitle: Written already\nstatus: todo\norder: 7\n---\n".write(to: tasks.appending(path: "T-5.md"), atomically: true, encoding: .utf8)
        try? "---\ntitle: Not yet\nstatus: todo\nlist: backlog\norder: 1\n---\n".write(to: tasks.appending(path: "T-6.md"), atomically: true, encoding: .utf8)
        let plan: [Int: TaskMigration.OneList] = [5: .init(status: nil, order: 7), 6: .init(status: .backlog, order: 8)]
        try? JSONEncoder().encode(plan).write(to: Store.oneListJournal)
        model.rescanVault()
        await expect("a quit mid-run: the next scan finishes the plan it wrote first", !FileManager.default.fileExists(atPath: Store.oneListJournal.path)
                     && note(6).string("status") == "backlog" && note(6).string("order") == "8" && !note(6).has("list") && note(5).string("order") == "7"
                     && model.taskTree.top() == [3, 1, 2, 4, 5, 6], "\(note(6).text) \(model.taskTree.top())")
        model.deleteTasks([5, 6])
        await settle()

        await undoStep(model)
        model.deleteTasks([3])
        await expect("Delete moves the note to the Trash", !FileManager.default.fileExists(atPath: tasks.appending(path: "T-3.md").path))
        model.undoManager?.undo()
        await expect("Undo brings it back", FileManager.default.fileExists(atPath: tasks.appending(path: "T-3.md").path) && model.task(3) != nil)
    }

    // MARK: Labels

    /// Title words, completions, colors, the Story status and a description's first line.
    private static func labelChecks(_ model: AppModel) {
        guard let task = model.addTask(status: .todo, title: "Labels") else { return check("a task for labels", false) }
        let long = model.files.first { $0.title.count > AppModel.shortTitleLength }
        let pr = model.github?.items.first
        check("a link at rest reads T-34, #418 or a file's first letters", model.shortTitle(of: .task(task.id)) == task.key
              && pr.map { model.shortTitle(of: .github($0.url)) == "#\($0.number)" } ?? true
              && long.map { model.shortTitle(of: .file($0.id)).hasSuffix("…") && model.shortTitle(of: .file($0.id)).count <= AppModel.shortTitleLength + 1 } ?? true,
              "\(model.shortTitle(of: .task(task.id))) \(pr.map { model.shortTitle(of: .github($0.url)) } ?? "-") \(long.map { model.shortTitle(of: .file($0.id)) } ?? "-")")
        let untyped = agent("task add", ["title": "No type yet", "status": "backlog"])
        check("a task has no type", task.type == nil && untyped["type"] == nil && untyped["id"] != nil, "\(untyped)")
        if let key = require("the untyped task's key", untyped["id"] as? String), let id = require("its id", TaskItem.key(key)) {
            agent("task edit", ["task": key, "title": "Typed now #infra #bug"])
            check("task edit --title applies its #words; #bug is a tag (T-220)", model.task(id)?.type == nil && model.task(id)?.tags == ["infra", "bug"]
                  && model.task(id)?.title == "Typed now", "\(String(describing: model.task(id)))")
            let sub = agent("task add", ["title": "Its first part", "parent": key])
            let moved = agent("task move", ["task": key, "status": "doing"])
            check("a backlog task turned doing is doing, in its place", model.task(id)?.status == .doing)
            check("task move doing names the subtasks still todo", (moved["next"] as? String)?.contains("\(sub["id"] as? String ?? "?") Its first part") == true,
                  "\(moved["next"] ?? "none")")
            if let artifact = require("an artifact", model.artifacts.first) {
                agent("task link", ["task": key, "item": artifact.id.absoluteString])
                check("task link with an artifact's URL links the artifact", model.outputs(ofTask: id).contains(.artifact(artifact.id))
                      && model.task(id)?.links.isEmpty == true)
            }
            let unknown = URL(string: "https://claude.ai/artifact/selftest-unknown")!
            agent("task link", ["task": key, "item": unknown.absoluteString + "?sk=share"])
            check("task link with an artifact HQ doesn't know records it as an artifact (T-1029)",
                  model.artifacts.contains { $0.id == unknown && $0.tasks == [id] } && model.outputs(ofTask: id).contains(.artifact(unknown))
                  && model.task(id)?.links.isEmpty == true, "\(model.task(id)?.links ?? [])")
            model.artifacts.removeAll { $0.id == unknown }
            let doing = agent("task add", ["title": "Start now #doing"])
            check("#doing in a new task's title makes it doing; a task has no list", doing["list"] == nil && doing["status"] as? String == "doing", "\(doing)")
            // A subtask turning doing takes its backlog story to todo (T-471).
            let later = agent("task add", ["title": "A story for later", "status": "backlog"])
            if let story = (later["id"] as? String).flatMap(TaskItem.key) {
                let step = agent("task add", ["title": "Its first step", "parent": "T-\(story)"])
                agent("task move", ["task": step["id"] as? String ?? "", "status": "doing"])
                check("a subtask turning doing takes its backlog story to todo", model.task(story)?.status == .todo, "\(String(describing: model.task(story)?.status))")
                model.deleteTasks([story])
            }
            if let other = (doing["id"] as? String).flatMap(TaskItem.key) { model.deleteTasks([other]) }
            model.deleteTasks([id])
        }
        model.setProject(task.id, "Machine Identities")
        model.setTitle(task.id, "Rotate keys #doing #machine-identities #infra")
        let renamed = model.task(task.id)
        check("#status, #project and #tag in a title set the status, the project and a tag",
              renamed?.title == "Rotate keys" && renamed?.status == .doing && renamed?.project == "Machine Identities" && renamed?.tags.contains("infra") == true,
              "\(String(describing: renamed))")
        model.setTitle(task.id, "Rotate keys #story")
        check("#story is a tag, not a type: the status stays (T-220)", model.task(task.id)?.type == nil && model.task(task.id)?.tags.contains("story") == true && model.task(task.id)?.status == .doing
              && TaskStatus(parsing: "story") == nil, "\(String(describing: model.task(task.id)))")
        let legacy = FileManager.default.temporaryDirectory.appending(path: "T-9001.md")
        try? "---\ntitle: Old idea\nstatus: story\n---\n".write(to: legacy, atomically: true, encoding: .utf8)
        let read = Vault.task(at: legacy, modified: .now)
        check("a note still on the story status reads as a todo story", read?.status == .todo && read?.type == .story, "\(String(describing: read))")
        try? FileManager.default.removeItem(at: legacy)
        // A subtask's note read empty (downloading, mid-write) keeps its last read and its parent, then reads again.
        let notes = FileManager.default.temporaryDirectory.appending(path: "HQ-selftest-vault-\(UUID().uuidString)")
        let taskNotes = notes.appending(path: "hq/tasks")
        try? FileManager.default.createDirectory(at: taskNotes, withIntermediateDirectories: true)
        let child = taskNotes.appending(path: "T-2.md")
        try? "---\ntitle: Parent\nlist: overview\n---\n".write(to: taskNotes.appending(path: "T-1.md"), atomically: true, encoding: .utf8)
        try? "---\ntitle: Child\nparent: T-1\n---\n".write(to: child, atomically: true, encoding: .utf8)
        let vault = Vault(vault: notes)
        let first = try? vault.scan(Vault.Cache())
        try? "".write(to: child, atomically: false, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(5)], ofItemAtPath: child.path)
        let early = try? vault.scan(first?.cache ?? Vault.Cache())
        check("a subtask's note read empty keeps its parent and says so", early?.tasks.first { $0.id == 2 }?.parent == 1
              && early?.unreadable == ["T-2.md"], "\(early?.unreadable ?? []) \(String(describing: early?.tasks.first { $0.id == 2 }))")
        // HQ never writes over a note it couldn't read: it would take it for an empty one.
        if let read = early?.tasks.first(where: { $0.id == 2 }) {
            var renamed = read
            renamed.title = "Saved over"
            check("a save over a task note read empty writes nothing", (try? vault.save(renamed)) == nil
                  && (try? String(contentsOf: child, encoding: .utf8)) == "")
        } else {
            check("the subtask's last read", false)
        }
        try? "---\ntitle: Child, renamed\nparent: T-1\n---\n".write(to: child, atomically: true, encoding: .utf8)
        let again = try? vault.scan(early?.cache ?? Vault.Cache())
        check("and is read again once it's whole", again?.tasks.first { $0.id == 2 }?.title == "Child, renamed" && again?.unreadable.isEmpty == true)
        check("a vault that isn't there can't be scanned: it isn't an empty one", (try? Vault(vault: notes.appending(path: "gone")).scan(Vault.Cache())) == nil)
        try? FileManager.default.removeItem(at: notes)
        let completions = model.titleCompletions("do")
        check("completions after # list statuses first, then projects and tags", completions.first == "doing", "\(completions)")
        check("completions find projects by their dashed name", model.titleCompletions("mach").contains("Machine-Identities"), "\(model.titleCompletions("mach"))")
        let automatic = model.labelColor(.tag, "infra")
        check("a tag's color follows its name until picked", automatic == LabelColor.automatic("infra") && model.labelColor(.tag, "Infra") == automatic)
        let picked: LabelColor = automatic == .mint ? .pink : .mint
        model.setLabelColor(picked, .tag, "infra")
        check("a picked color sticks", model.labelColor(.tag, "infra") == picked)
        model.setLabelColor(nil, .tag, "infra")
        check("Automatic goes back to the name's color", model.labelColor(.tag, "infra") == automatic)
        // Labels gave up the status hues (T-1005): a stored one reads, then is stored, as the nearest hue left.
        let colors = model.labelColors
        model.labelColors = colors.merging(["tag:old-red": "red", "tag:old-orange": "orange", "project:old-yellow": "yellow",
                                            "project:old-green": "green", "tag:kept": "teal"]) { $1 }
        check("a retired label hue reads as its nearest", model.labelColor(.tag, "old-red") == .pink && model.labelColor(.tag, "old-orange") == .brown
              && model.labelColor(.project, "old-yellow") == .brown && model.labelColor(.project, "old-green") == .mint)
        AppLog.expected.append("moved to the nearest label hue")
        model.migrateLabelColors()
        let stored = (Prefs.defaults.dictionary(forKey: "labels.colors") as? [String: String]) ?? [:]
        check("and is stored again as it, the others kept", stored["tag:old-red"] == "pink" && stored["tag:old-orange"] == "brown"
              && stored["project:old-yellow"] == "brown" && stored["project:old-green"] == "mint" && stored["tag:kept"] == "teal", "\(stored)")
        model.labelColors = colors
        check("a description's first line drops markdown marks",
              Markdown.firstLine("\n# Retry **budget**\nMore") == "Retry budget" && Markdown.firstLine("```\ncode\n```") == "code"
                && Markdown.firstLine("- [ ] Ship [it](https://x.y) in `cli`") == "Ship it in cli", Markdown.firstLine("- [ ] Ship [it](https://x.y) in `cli`"))
        // The editor styles the whole note on every keystroke (T-368): a long one stays quick, in instructions: the gate's other runs only delay it (T-993).
        let longNote = String(repeating: "## Part\n\nSome **bold**, _italic_, `code` and [a link](https://x.y).\n\n- [ ] an item\n- [x] done\n\n```\nlet x = 1\n```\n\n", count: 300)
        let styled = NSTextStorage(string: longNote)
        let styleWork = (0..<5).map { _ in ThreadWork.millions { MarkdownStyle.apply(to: styled) } }.sorted()
        print("  perf: styling a 3,600-line note \(styleWork)M instructions")
        check("the editor styles a 3,600-line note in under 700 million instructions, the median of five", ThreadWork.counted && Double(styleWork[2]) < Stall.work(700),
              "median \(styleWork[2])M instructions")
        // The editor draws the text where the viewer does (T-368): the same height for the same markdown at the same width.
        let samples = [
            "One line.",
            "A first paragraph long enough to wrap onto a second line at four hundred points wide, and some more words to be sure it does.\n\nSecond.",
            "# Title\n\nText under it.\n\n## Section\n\nMore text.\n\n### Small\n\nEnd.",
            "Intro.\n\n- one\n- two\n- three\n\nAfter.",
            "## Done when\n- [x] At most 3 attempts\n- [ ] The canary stays green\n\n## Status\nMerged in **#418**, `canary` green.",
            "- a\n  - nested\n- b\n\n1. first\n2. second",
            "> A quote\n> on two lines.\n\nText.",
            "A line\nright under it, then a third long enough to wrap at four hundred points wide with more words to be sure.\n\n> One\n>\n> Two.",
            "- an item long enough to wrap at four hundred points wide, with more words to be sure it does wrap\n- b\n\nAfter.",
            "Text.\n\n```\nlet x = 1\nlet y = 2\n```\n\nAfter the code.",
            "#### Four\n\nText under it.\n\n##### Five\n\n###### Six\n\nEnd.",
        ]
        // A note's leading `# Title` in Title 1, 12 pt more below it (T-470).
        let titled = [
            "# Retry budget plan\n\nThe registry retries.\n\n## Why\n\nText.",
            "# Title, then a list\n- one\n- two",
            "# Title on a long line that wraps at four hundred points wide, with words enough to wrap\nText right under it.",
        ]
        var offsets: [String] = []
        for (sample, title) in samples.map({ ($0, false) }) + titled.map({ ($0, true) }) {
            let width: CGFloat = 400
            let rendered = NSHostingView(rootView: MarkdownView(sample, title: title).environment(model).frame(width: width).fixedSize(horizontal: false, vertical: true))
            let renderedHeight = rendered.fittingSize.height
            let storage = NSTextStorage(string: sample)
            MarkdownStyle.apply(to: storage, title: title)
            let layout = NSLayoutManager()
            storage.addLayoutManager(layout)
            let container = NSTextContainer(size: NSSize(width: width, height: 100_000))
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            layout.ensureLayout(for: container)
            let edited = layout.usedRect(for: container).height
            if abs(edited - renderedHeight) > 1 { offsets.append("\(sample.prefix(16).debugDescription): \(renderedHeight) rendered, \(edited) edited") }
        }
        check("the editor draws markdown as tall as the viewer, so switching moves nothing", offsets.isEmpty, offsets.joined(separator: "; "))
        // Every blank line shows in the editor (T-550): the first between blocks is their gap, the others and those at the start or end a whole line.
        let blanks = NSTextStorage(string: "\n\nOne.\n\n\n\nTwo.\n\n")
        MarkdownStyle.apply(to: blanks)
        let blankHeights = [0, 1, 7, 8, 9, 15].map { (blanks.attribute(.paragraphStyle, at: $0, effectiveRange: nil) as? NSParagraphStyle)?.minimumLineHeight ?? 0 }
        let line = MarkdownStyle.lineHeight(.body)
        check("each blank line in the editor shows: the first between blocks their gap, the others and those at the start and end a whole line",
              blankHeights == [line, line, Metric.markdownBlock - Metric.markdownLine, line, line, line], "\(blankHeights)")
        let titledNote = NSTextStorage(string: titled[0])
        MarkdownStyle.apply(to: titledNote, title: true)
        func size(_ needle: String) -> CGFloat? { (titledNote.attribute(.font, at: (titledNote.string as NSString).range(of: needle).location, effectiveRange: nil) as? NSFont)?.pointSize }
        // What the viewer draws since T-368 item 7: callouts, highlights.
        let callout = ViewerBlock.prepare(Markdown.blocks("> [!warning]- Before the release\n> Ship after the canary.\n>\n> - one"), style: .current)
        if case .callout(let kind, let title, let fold, let inside)? = callout.first {
            check("a `> [!kind]` quote is a callout: its kind, title, fold and blocks", kind == "warning" && title == "Before the release" && fold == "-" && inside.count == 2,
                  "\(kind) \(title) \(fold) \(inside.count)")
        } else {
            check("a `> [!kind]` quote is a callout", false, "\(callout)")
        }
        if case .block(.paragraph(let marked))? = ViewerBlock.prepare(Markdown.blocks("Never ==retry a 4xx== and `==code==`"), style: .current).first {
            let lit = marked.runs.filter { $0.backgroundColor != nil }.map { String(marked[$0.range].characters) }
            check("`==words==` are highlighted, their marks gone, never in code", String(marked.characters) == "Never retry a 4xx and ==code==" && lit == ["retry a 4xx"],
                  "\(String(marked.characters)) \(lit)")
        } else {
            check("a highlighted paragraph", false)
        }
        if case .block(.paragraph(let linked))? = ViewerBlock.prepare(Markdown.blocks("Fixed in acme/registry#43, not `acme/registry#44`"), style: .current).first {
            let links = linked.runs.compactMap { $0.link?.absoluteString }
            check("`owner/repo#43` is a link to its issue or PR on GitHub, never in code (T-987)",
                  links == ["https://github.com/acme/registry/issues/43"] && String(linked.characters).contains("acme/registry#43"), "\(links)")
        } else {
            check("a paragraph with a GitHub reference", false)
        }
        let pictures = ["![A chart](https://example.com/chart.png)", "![[diagram.png]]", "![[Retry budget plan]]"]
            .map { ViewerBlock.prepare(Markdown.blocks($0), style: .current).first }
        let kinds = pictures.map { block -> String in
            switch block {
            case .image(let url, let alt): "image \(url.absoluteString) \(alt)"
            case .embed(let name): "embed \(name)"
            default: "other"
            }
        }
        check("an image alone is drawn, `![[picture.png]]` too; `![[Note]]` is a card that opens it",
              kinds == ["image https://example.com/chart.png A chart", "image hq-note:diagram.png diagram.png", "embed Retry budget plan"], "\(kinds)")
        // A task key and an HQ file's [[link]] open over what's open, Back returning (T-368 item 6).
        if let note = require("two tasks and a note to link", model.tasks.count >= 2 ? model.files.first ?? model.addFile(title: "Linked note") : nil) {
            let (first, second) = (model.tasks[0].id, model.tasks[1].id)
            model.open(.task(first))
            let key = model.openMarkdownLink(URL(string: "\(Markdown.taskScheme):\(second)")!)
            let opened = model.modal == .task(second) && model.modalStack == [.task(first)]
            let name = note.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? note.title
            let link = model.openMarkdownLink(URL(string: "\(Markdown.noteScheme):\(name)")!)
            check("a task key in text opens the task over what's open, an HQ file's [[link]] the note, Back returning",
                  key && opened && link && model.modal == .file(note.id) && model.modalStack == [.task(first), .task(second)],
                  "\(String(describing: model.modal)) \(model.modalStack)")
            model.closeModal()
        }
        check("a note's leading # Title is in Title 1 in the editor, its other headings at theirs",
              size("Retry") == KitType.pageTitle.nsFont.pointSize && size("Why") == KitType.heading2.nsFont.pointSize, "\(size("Retry") ?? 0) \(size("Why") ?? 0)")
        // Links between tasks, one way; pins and labels on files.
        guard let other = model.addTask(status: .todo, title: "Linked") else { return check("a task to link", false) }
        let linked = agent("task link", ["task": task.key, "item": other.key])
        check("task link T-a T-b shows T-b under T-a, not T-a under T-b",
              (linked["related"] as? [String]) == [other.key] && model.outputs(ofTask: task.id).contains(.task(other.id))
                && !model.outputs(ofTask: other.id).contains(.task(task.id)) && model.tasksWithOutputs.contains(task.id), "\(linked)")
        check("a task can't link to itself", (agent("task link", ["task": task.key, "item": task.key])["error"] as? JSONObject) != nil)
        model.link(.task(task.id), to: other.id)
        model.unlink(.task(other.id), from: task.id)
        check("Unlink removes the link from that task only",
              !model.outputs(ofTask: task.id).contains(.task(other.id)) && model.outputs(ofTask: other.id).contains(.task(task.id)))
        model.unlink(.task(task.id), from: other.id)
        // Blocked, blocked by and after: in the note, through hq, read back as written.
        let blocked = agent("task block", ["task": other.key, "reason": "Waiting on a decision"])
        _ = agent("task link", ["task": task.key, "blocked-by": other.key])
        let afterLinked = agent("task link", ["task": other.key, "after": task.key])
        check("a link that would go in a circle is refused", (afterLinked["error"] as? JSONObject) != nil, "\(afterLinked)")
        model.flushNoteWrites()
        let note = model.task(task.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
        let blockedNote = model.task(other.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
        check("Blocked and blocked by go to the notes' front matter", (blocked["blocked"] as? Bool) == true
              && blockedNote.contains("blocked: true") && blockedNote.contains("blocked_reason: Waiting on a decision")
              && note.contains("blocked_by: [\(other.key)]"), note + blockedNote)
        if let path = require("the task's note", model.task(task.id)?.path), let read = require("the task read back", Vault.task(at: URL(fileURLWithPath: path), modified: .now)),
           let path2 = require("the other task's note", model.task(other.id)?.path), let read2 = require("the other task read back", Vault.task(at: URL(fileURLWithPath: path2), modified: .now)) {
            check("the notes read back as written", read.blockedBy == [other.id] && read2.blocked && read2.blockedReason == "Waiting on a decision")
        }
        check("a task blocked by a Blocked one is held, and says so", model.taskFlow.state(task.id) == .blockedBy
              && model.flowText(task.id) == "blocked by \(other.key)" && model.flowText(other.id) == "Blocked: Waiting on a decision")
        // A reason takes no line break (T-780): one typed or sent through hq folds to a space.
        model.setBlockedReason(other.id, "Waiting on\na decision")
        let edited = model.task(other.id)?.blockedReason
        _ = agent("task block", ["task": other.key, "reason": "Waiting on\r\na decision"])
        check("a Block reason with a line break keeps one line, edited or through hq (T-780)",
              edited == "Waiting on a decision" && model.task(other.id)?.blockedReason == "Waiting on a decision",
              "\(edited ?? "none") / \(model.task(other.id)?.blockedReason ?? "none")")
        model.setStatus(other.id, .done)
        check("done lets both go: Blocked clears, the link holds nothing", model.task(other.id)?.blocked == false && model.taskFlow.state(task.id) != .blockedBy)
        _ = agent("task unlink", ["task": task.key, "blocked-by": other.key])
        check("task unlink --blocked-by takes the link off", model.task(task.id)?.blockedBy.isEmpty == true)
        model.setStatus(other.id, .todo)
        if let old = require("a note titled Older note", model.addFile(title: "Older note")), let pinned = require("a note titled Pinned note", model.addFile(title: "Pinned note")) {
            model.setFileLabels(pinned.id, project: .some("Registry"), tags: ["#perf", "perf"])
            model.setFileLabels(pinned.id, pinned: true)
            model.flushNoteWrites()
            let saved = model.file(pinned.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            check("a file's project, tags and pin go to its front matter", saved.contains("pinned: true") && saved.contains("project: Registry") && saved.contains("perf")
                  && model.file(pinned.id)?.tags == ["perf"], saved)
            check("pinned files come first", model.listedFiles.first?.id == pinned.id)
            model.pinnedOnly = true
            check("Pinned Only shows pinned files only", model.listedFiles.allSatisfy(\.pinned) && model.listedFiles.contains { $0.id == pinned.id }
                  && !model.listedFiles.contains { $0.id == old.id }, model.listedFiles.map { "\($0.title) pinned \($0.pinned)" }.joined(separator: ", "))
            model.pinnedOnly = false
        }
        let imported = agent("artifact add", ["url": "https://claude.ai/artifact/AbC123?sk=secret", "title": "Bench", "date": "2026-11-03", "task": task.key])
        agent("artifact add", ["url": "https://claude.ai/artifact/AbC123", "title": "Bench speed"])
        let artifacts = model.artifacts.filter { $0.id.absoluteString == "https://claude.ai/artifact/AbC123" }
        check("artifact add imports an artifact once, without its share key, with its date and task",
              imported["url"] as? String == "https://claude.ai/artifact/AbC123" && artifacts.count == 1 && artifacts.first?.title == "Bench speed"
                && artifacts.first?.tasks == [task.id] && artifacts.first.map { NoteDate.day($0.published) } == "2026-11-03", "\(imported)")
        // Projects: a folder and repositories, where sessions on their tasks and PRs start.
        let folder = FileManager.default.temporaryDirectory.path
        let projectLinked = agent("project edit", ["project": "Registry", "folder": folder, "repo": "https://github.com/acme/registry.git, acme/image-sync"])
        check("project edit sets a project's folder and repositories", projectLinked["folder"] as? String == (folder as NSString).abbreviatingWithTildeInPath
              && (projectLinked["repos"] as? [String]) == ["acme/registry", "acme/image-sync"], "\(projectLinked)")
        check("ls projects lists it", ((agent("ls", ["kind": "projects"])["projects"] as? [JSONObject]) ?? []).contains { $0["name"] as? String == "Registry" })
        model.setProject(task.id, "Registry")
        if let sub = require("a task titled Part", model.addSubtask(to: task.id, title: "Part")) {
            model.beginStart(task: sub.id)
            check("Start Session on a subtask starts in its parent's project's folder",
                  model.startDraft?.folder == (folder as NSString).abbreviatingWithTildeInPath || model.startDraft?.folder == folder, model.startDraft?.folder ?? "-")
            model.closeModal()
            model.deleteTasks([sub.id])
        }
        check("a PR's repository finds its project", model.project(ofRepo: "Acme/image-sync") == "Registry")
        model.setLinks("Registry", folder: .some(nil), repos: [])
        // task show: the tasks it's part of, its subtasks and what's linked, in JSON and as text.
        if let middle = require("a task titled Middle", model.addSubtask(to: task.id, title: "Middle")), let leaf = require("a task titled Leaf", model.addSubtask(to: middle.id, title: "Leaf")) {
            model.link(task: middle.id, url: URL(string: "https://github.com/acme/registry/pull/9")!)
            let shown = agent("task show", ["task": middle.key])
            let parents = (shown["parents"] as? [JSONObject])?.compactMap { $0["id"] as? String }
            let subtasks = (shown["subtasks"] as? [JSONObject])?.compactMap { $0["id"] as? String }
            let linked = (shown["linked"] as? [JSONObject])?.compactMap { $0["url"] as? String }
            check("task show carries its parents, subtasks and links", parents == [task.key] && subtasks == [leaf.key]
                  && linked == ["https://github.com/acme/registry/pull/9"], "\(shown)")
            let text = AgentCLI.human(shown)
            check("and prints them", text.contains("\nPart of: \(task.key) [") && text.contains("Subtasks (") && text.contains("\n  \(leaf.key) [")
                  && text.contains("Linked:\n  ") && text.contains("pull/9"), text)
            model.deleteTasks([middle.id])
        }
        // A deleted task's id isn't given again while a file still names it: a new task inherits nothing.
        if let gone = require("a task titled Gone soon", model.addTask(status: .todo, title: "Gone soon")), let file = require("a note titled Notes on what went", model.addFile(title: "Notes on what went", task: gone.id)) {
            model.deleteTasks([gone.id])
            let named = model.files.first { $0.id == file.id }?.tasks ?? []
            let expected = model.nextTaskID
            let next = model.addTask(status: .todo, title: "Comes after")
            check("a new task never takes the id of a deleted one a file still names", next.map { $0.id != gone.id && model.outputs(ofTask: $0.id).isEmpty } == true,
                  "gone \(gone.id), new \(String(describing: next?.id)), the file names \(named) (\(file.tasks)), next was \(expected), files \(model.files.count)")
            if let next { model.deleteTasks([next.id]) }
            model.deleteFile(file.id)
        }
        // The inbox (T-868): Active is what needs the user, Review, Fix and Merge, and Waiting for review; All adds Waiting on
        // others, which Active folds into the card's foot line (T-961).
        let github = model.github
        let filter = model.prFilter
        if model.github == nil { model.github = GitHubService.fixture() }
        model.prFilter = .active
        let active = model.reviewRequests
        let inbox = model.prInbox
        let activeListed = AppModel.prListed(inbox, under: .active), allListed = AppModel.prListed(inbox, under: .all)
        check("the section's count is what the card lists, each PR once", model.search.isEmpty && model.prListedCount == activeListed.count
              && Set(allListed.map(\.item.url)).count == allListed.count,
              "\(model.prListedCount) counted, \(activeListed.count) listed")
        model.prFilter = .all
        let all = model.reviewRequests
        check("under All the section counts Waiting on others too", model.prListedCount == allListed.count, "\(model.prListedCount) of \(allListed.count)")
        // T-941: a review approved by someone else that still asks for the user's stays in Review under Active; T-946: its pill
        // says "Waiting for you", its tooltip who approved it.
        let approvedWaiting = (inbox[.review] ?? []).joined().filter { $0.review == .approved && model.waitsForReview($0) }
        check("Active shows a review someone else approved that waits for the user, in Review, \"Waiting for you\", approved by noor in its tooltip",
              active.map(\.url) == all.map(\.url) && approvedWaiting.map(\.number) == [436]
              && model.reviewText(approvedWaiting[0]) == "Waiting for you"
              && model.reviewHelp(approvedWaiting[0]) == "Approved by noor; your review is still asked",
              "\(active.count) of \(all.count), approved and waiting in Review: \(approvedWaiting.map { "#\($0.number) \(model.reviewText($0)) (\(model.reviewHelp($0)))" })")
        // T-945: every pill's words fit whole beside its seal in the 176 pt column, at any window width; who asked for
        // changes is in the tooltip.
        let font = NSFont.systemFont(ofSize: KitType.secondary.nsFont.pointSize, weight: .semibold)
        let pills = (model.github?.items ?? []).map { model.reviewText($0) }
            + ["Waiting for you", "You asked for changes", "Approved by you", "Changes requested", "Review required", "Dismissed"]
        let room = Metric.rowStatus - 2 * Space.sm - Metric.iconMark - Space.xs
        let wide = pills.filter { ($0 as NSString).size(withAttributes: [.font: font]).width > room }
        let changes = (model.github?.items ?? []).first { $0.mine && $0.review == .changesRequested }
        check("every PR pill's words fit beside its seal; changes requested names who in its tooltip",
              wide.isEmpty && changes.map { model.reviewText($0) == "Changes requested" && model.reviewHelp($0) == "Changes requested by theo" } == true,
              "too wide for \(room) pt: \(wide); \(changes.map { "\(model.reviewText($0)) / \(model.reviewHelp($0))" } ?? "no PR with changes requested")")
        let listedGroups = { (listed: [(item: GitHubItem, group: PRGroupKind)]) in Set(listed.map(\.group)) }
        check("Active leaves out Waiting on others, All lists it; the other groups are the same under both",
              !listedGroups(activeListed).contains(.waiting) && listedGroups(allListed).contains(.waiting)
              && activeListed.map(\.item.url) == allListed.filter { !AppModel.prOnlyUnderAll.contains($0.group) }.map(\.item.url),
              PRGroupKind.allCases.map { kind in "\(kind): \(activeListed.filter { $0.group == kind }.count)/\(allListed.filter { $0.group == kind }.count)" }.joined(separator: ", "))
        // T-936: the user's PRs that wait for a reviewer are Waiting for review, under Active and All (T-961); Waiting on
        // others holds the reviews they gave; what they dismissed is Dismissed (T-1039).
        let forReview = (inbox[.waitingReview] ?? []).joined()
        let others = (inbox[.waiting] ?? []).joined()
        check("the user's PRs waiting for a review are Waiting for review under both filters; Waiting on others is the reviews given (T-1039)",
              !forReview.isEmpty && !others.isEmpty
              && forReview.allSatisfy { $0.mine && !$0.reviewRequested && $0.review != .approved && $0.state == .open }
              && others.allSatisfy { !model.dismissed($0) && (!$0.mine || $0.reviewRequested) },
              "for review \(forReview.map(\.number)), waiting on others \(others.map(\.number))")
        // T-959: one of the user's, approved, stays in Merge while its checks run.
        let onChecks = (model.github?.items ?? []).filter { $0.mine && !$0.reviewRequested && $0.state == .open && $0.review == .approved && $0.checks == .running }
        check("the user's approved PR stays in Merge while its checks run",
              !onChecks.isEmpty && onChecks.allSatisfy { item in (inbox[.merge] ?? []).joined().contains(item) },
              onChecks.map { "#\($0.number): \(model.prGroup($0))" }.joined(separator: ", "))
        let grouped = { (kind: PRGroupKind) in inbox[kind]?.map { $0[0] } ?? [] }
        check("the inbox groups by what to do: Review what waits, Fix changes requested or failed checks, Merge what's approved",
              !grouped(.review).isEmpty && grouped(.review).allSatisfy(model.waitsForReview)
              && grouped(.fix).allSatisfy { $0.mine && ($0.review == .changesRequested || $0.checks == .failed) }
              && grouped(.merge).allSatisfy { $0.mine && $0.review == .approved && $0.checks != .failed }
              && !grouped(.waiting).isEmpty, PRGroupKind.allCases.map { "\($0): \(grouped($0).map(\.number))" }.joined(separator: ", "))
        check("each group lists the latest first", PRGroupKind.allCases.allSatisfy { kind in
            let dates = grouped(kind).map { $0.mine && !$0.reviewRequested ? $0.updatedAt : $0.reviewAskedAt }
            return dates == dates.sorted(by: >)
        })
        check("reviews come the latest asked first", all.map(\.reviewAskedAt) == all.map(\.reviewAskedAt).sorted(by: >),
              all.map { "\($0.number)" }.joined(separator: " "))
        let mine = model.ownPullRequests
        check("the user's own come the latest updated first", mine.count > 1 && mine.map(\.updatedAt) == mine.map(\.updatedAt).sorted(by: >),
              mine.map { "\($0.number)" }.joined(separator: " "))
        check("a chip's selection key names its link", ModalRoute(selectionKey: ModalRoute.github("https://github.com/a/b/pull/1").chipKey(task: 12))
              == .github("https://github.com/a/b/pull/1") && ModalRoute(selectionKey: "task:12") == nil)
        // hq ls prs: as on the page, by group, each with its status.
        let listed = (agent("ls", ["kind": "prs"])["prs"] as? [JSONObject]) ?? []
        let groups = listed.compactMap { ($0["group"] as? String).flatMap(PRGroupKind.init(rawValue:)) }
        let order = groups.compactMap { PRGroupKind.allCases.firstIndex(of: $0) }
        check("hq ls prs lists by group, Review first, as on the page", !groups.isEmpty && order == order.sorted() && groups.first == .review
              && (listed.first?["status"] as? String)?.lowercased().hasSuffix("waiting for you") == true, groups.map(\.rawValue).joined(separator: " "))
        let everyGroup = ((agent("ls", ["kind": "prs", "all": "true"])["prs"] as? [JSONObject]) ?? []).compactMap { $0["group"] as? String }
        check("hq ls prs lists Waiting for review and not Waiting on others, as Active does; --all, both",
              !groups.contains(.waiting) && !groups.contains(.dismissed) && groups.contains(.waitingReview)
              && everyGroup.contains(PRGroupKind.waiting.rawValue) && everyGroup.contains(PRGroupKind.waitingReview.rawValue),
              "\(groups.map(\.rawValue).joined(separator: " ")); --all: \(everyGroup.joined(separator: " "))")
        // T-939: a PR row's date column says what its date is.
        let dated = PRGroupKind.allCases.flatMap { (inbox[$0] ?? []).joined() }
        let wrong = dated.filter { item in
            let date = model.prDate(item)
            let expected: (String, Date) = item.mine ? ("Updated", item.updatedAt)
                : item.reviewRequestedAt.map { ("Review asked", $0) } ?? item.myReviewAt.map { ("Reviewed", $0) } ?? ("Updated", item.updatedAt)
            return date != expected
        }
        let help = RowDate.help("Review asked", .now.addingTimeInterval(-3600), now: .now)
        check("each PR row's date says what it is, Review asked, Reviewed or Updated, its full date in the tooltip",
              !dated.isEmpty && wrong.isEmpty && help.hasPrefix("Review asked ") && help.contains(" at "),
              "\(wrong.map { "#\($0.number) \(model.prDate($0).what)" }) · \(help)")
        // T-941: hq ls prs lists what the page lists, group by group, under each filter: the folded stacks' PRs too (T-961).
        for (pageFilter, args) in [(PRFilter.active, ["kind": "prs"]), (.all, ["kind": "prs", "all": "true"])] {
            model.prFilter = pageFilter
            let page = AppModel.prListed(model.prInbox, under: pageFilter).map { "\($0.group.rawValue) #\($0.item.number)" }
            let cli = ((agent("ls", args)["prs"] as? [JSONObject]) ?? []).compactMap { pr in
                (pr["group"] as? String).map { "\($0) #\(pr["number"] as? Int ?? 0)" }
            }
            check("hq ls prs lists what the page lists under \(pageFilter.title), stacked PRs folded on the page too", !page.isEmpty && cli == page
                  && (81...84).allSatisfy { number in cli.contains { $0.hasSuffix(" #\(number)") } },
                  "page: \(page.joined(separator: ", "))\ncli: \(cli.joined(separator: ", "))")
        }
        stackFoldChecks(model)
        model.prFilter = filter
        model.github = github
        check("the PR section says when GitHub last answered", PullRequestsSection.updated(.now, now: .now) == "Updated just now"
              && PullRequestsSection.updated(.now.addingTimeInterval(-180), now: .now).hasPrefix("Updated 3 min"),
              PullRequestsSection.updated(.now.addingTimeInterval(-180), now: .now))

        // Linking by hand: a file, an artifact, a PR and a task; Link… offers what isn't linked yet; each unlinks.
        if let target = require("a link target task", model.addTask(status: .todo, title: "Link target")), let other = require("another task", model.addTask(status: .todo, title: "Other")),
           let file = require("a file note to link", model.addFile(title: "Link me", body: "# Link me\n", session: nil, task: nil)) {
            let artifact = model.importArtifact(URL(string: "https://claude.ai/artifact/selftest-link")!, title: "Linked page")
            let pr = ModalRoute.github("https://github.com/acme/registry/pull/77")
            let routes: [ModalRoute] = [.file(file.id), .artifact(artifact.id), pr, .task(other.id)]
            check("Link… offers files and artifacts not linked yet", LinkPicker.matches(model, task: target.id, query: "Link").contains(.file(file.id))
                  && LinkPicker.matches(model, task: target.id, query: "Linked page") == [.artifact(artifact.id)])
            // T-298: a task by its key or words, a pasted address first; T-299: any web page links and shows.
            let page = "https://www.example.com/docs/page/"
            check("Link… finds a task by its key, and puts a pasted address first", LinkPicker.matches(model, task: target.id, query: other.key).first == .task(other.id)
                  && LinkPicker.matches(model, task: target.id, query: "Oth").contains(.task(other.id))
                  && LinkPicker.matches(model, task: target.id, query: page).first == .web(page)
                  && LinkPicker.matches(model, task: target.id, query: "https://github.com/acme/registry/pull/77").first == pr
                  && !LinkPicker.matches(model, task: target.id, query: target.key).contains(.task(target.id)))
            let viaCLI = agent("task link", ["task": target.key, "item": page])
            check("a web page links to a task and shows under it, named by its address", viaCLI["error"] == nil
                  && model.outputs(ofTask: target.id).contains(.web(page)) && model.title(of: .web(page)) == "example.com/docs/page"
                  && model.shortTitle(of: .web(page)) == "example.com" && ModalRoute(itemKey: ModalRoute.web(page).selectionKey) == .web(page),
                  "\(model.outputs(ofTask: target.id))")
            model.unlink(.web(page), from: target.id)
            check("and unlinks", !model.isLinked(.web(page), to: target.id))
            for route in routes { model.link(route, to: target.id) }
            check("a file, an artifact, a PR and a task link to a task by hand", routes.allSatisfy { model.isLinked($0, to: target.id) }
                  && Set(routes).isSubset(of: Set(model.outputs(ofTask: target.id))), "\(model.outputs(ofTask: target.id))")
            check("and Link… no longer offers them", !LinkPicker.matches(model, task: target.id, query: "").contains(.file(file.id)))
            let unlinked = agent("task unlink", ["task": target.key, "item": other.key])
            check("task unlink unlinks a task", !model.isLinked(.task(other.id), to: target.id) && unlinked["error"] == nil, "\(unlinked)")
            check("and says when there's nothing to unlink", agent("task unlink", ["task": target.key, "item": other.key])["error"] != nil)
            for route in routes { model.unlink(route, from: target.id) }
            check("each unlinks", routes.allSatisfy { !model.isLinked($0, to: target.id) })
            check("a dragged item's key names it again", routes.allSatisfy { ModalRoute(itemKey: $0.selectionKey) == $0 })
            // A file's checkbox ticks from its view, one Undo step.
            model.editFileBody(file.id, "# Link me\n\n- [ ] one\n- [ ] two\n")
            model.toggleFileCheckbox(file.id, at: 1)
            check("a click on a file's checkbox ticks it in the note, one Undo step", (model.fileBody(file.id) ?? "").contains("- [ ] one\n- [x] two")
                  && model.undoManager?.undoActionName == "Tick Checkbox", model.fileBody(file.id) ?? "")
            model.deleteTasks([target.id, other.id])
            model.deleteFile(file.id)
            model.artifacts.removeAll { $0.id == artifact.id }
        }
        // The terminal the user looks at: its done session is read; one that waits for an answer stays.
        var done = SessionItem(id: "look-done", status: SessionStatus(state: .done, unread: true, since: .now), cwd: "/tmp", repo: "", branch: "",
                               origin: nil, started: .now, order: 900)
        done.tty = "/dev/ttys901"
        var asks = SessionItem(id: "look-asks", status: SessionStatus(state: .waiting(.question), unread: true, since: .now), cwd: "/tmp", repo: "", branch: "",
                               origin: nil, started: .now, order: 901)
        asks.tty = "/dev/ttys902"
        model.put(done)
        model.put(asks)
        check("a card blinks while its session asks; one done unread doesn't", !model.blinks(done) && model.blinks(asks))
        model.lookedAt(tty: "/dev/ttys902")
        model.lookedAt(tty: "/dev/ttys901")
        check("looking at a done session's terminal reads it; a question waits", model.session("look-done")?.status.unread == false
              && model.session("look-asks")?.status.needsYou == true)
        check("and neither blinks", model.session("look-asks").map(model.blinks) == false && model.session("look-done").map(model.blinks) == false)
        // A ping is read once its session's terminal is focused, its face gone from who waits; another's stays (T-697).
        var pinging = SessionItem(id: "look-ping", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "", branch: "",
                                  origin: nil, started: .now, order: 902)
        pinging.tty = "/dev/ttys903"
        var neighbor = pinging
        neighbor.id = "look-other"
        neighbor.tty = "/dev/ttys904"
        model.put(pinging)
        model.put(neighbor)
        let ping = model.ping("Canary green, merge?", source: pinging.id)
        let otherPing = model.ping("Need a look", source: neighbor.id)
        model.lookedAt(tty: "/dev/ttys901")
        check("a session's unread ping makes its terminal worth watching", model.terminalLookMatters
              && model.waitingItems.contains { $0.session?.id == pinging.id })
        model.lookedAt(tty: "/dev/ttys903")
        check("focusing a session's terminal reads its pings, and its face leaves who waits",
              model.notices.first { $0.id == ping.id }?.readAt != nil && !model.waitingItems.contains { $0.session?.id == pinging.id })
        check("another session's ping stays", model.notices.first { $0.id == otherPing.id }?.readAt == nil
              && model.waitingItems.contains { $0.session?.id == neighbor.id })
        model.notices.removeAll { $0.id == ping.id || $0.id == otherPing.id }
        model.sessions.removeAll { $0.id.hasPrefix("look-") }
        // A task added below one with a project takes it; a first child has it from its parent.
        if let above = require("a task titled Above", model.addTask(status: .todo, title: "Above")) {
            model.setProject(above.id, "Registry")
            let below = model.addTask(after: above.id)
            check("a task added below one with a project takes its project", below?.project == "Registry", "\(String(describing: below?.project))")
            let child = model.addSubtask(to: above.id)
            check("a subtask takes its parent's project", child?.project == "Registry")
            if let child, let first = model.addTask(after: above.id) {
                // N on a task open with subtasks: its new first child, with the project too.
                check("a new first child takes the project in effect", first.project == "Registry" && model.taskTree.parent(of: first.id) == above.id,
                      "\(String(describing: first.project)) under \(String(describing: model.taskTree.parent(of: first.id)))")
                _ = child
            }
            model.deleteTasks([above.id] + (below.map { [$0.id] } ?? []))
        }
        // View › Zoom scales every size and font, and Actual Size brings them back.
        let row = Metric.outlineRow
        let text = KitType.title.nsFont.pointSize
        model.zoom(by: 2)
        let zoomed = model.zoom
        check("Zoom In scales rows, spacing and text", zoomed == 1.3 && Metric.outlineRow == row * 1.3 && Space.md == 12 * 1.3
              && abs(KitType.title.nsFont.pointSize - text * 1.3) < 0.01, "zoom \(zoomed), row \(Metric.outlineRow), text \(KitType.title.nsFont.pointSize)")
        model.zoom = 1
        check("Actual Size puts them back", Metric.outlineRow == row && KitType.title.nsFont.pointSize == text)
        // Remove from HQ takes an artifact off the list; the page stays on claude.ai.
        let elsewhere = ArtifactItem(id: URL(string: "https://claude.ai/artifact/selftest-v3")!, title: "Pitch visuals", session: "s-2",
                                     published: .now, tasks: [])
        model.artifacts.append(elsewhere)
        model.removeArtifact(elsewhere.id)
        check("Remove from HQ takes an artifact off the list", !model.artifacts.contains { $0.id == elsewhere.id })
        // Link to Task…'s finder: a number finds its task first, words find titles.
        if let found = require("a task titled Findable widget", model.addTask(status: .todo, title: "Findable widget")) {
            check("the task finder finds a task by its number and by its title",
                  TaskFinder.matches(model, query: "\(found.id)").first?.id == found.id
                  && TaskFinder.matches(model, query: "findable").contains { $0.id == found.id })
            model.deleteTasks([found.id])
        }
        // A search shows the tasks whose title has it, and their parents: not their siblings.
        if let parent = require("a task titled Searchable parent", model.addTask(status: .todo, title: "Searchable parent")), let hit = require("a task titled Needle here", model.addSubtask(to: parent.id, title: "Needle here")),
           require("a task titled Hay", model.addSubtask(to: parent.id, title: "Hay")) != nil {
            model.taskSearch = "needle"
            let snapshot = OutlineSnapshot.make(model)
            check("a search shows the tasks that match and their parents, not their siblings",
                  snapshot.children(of: .header).contains(.task(parent.id)) && snapshot.children(of: .task(parent.id)) == [.task(hit.id)],
                  "\(snapshot.children(of: .task(parent.id)))")
            // It finds backlog and done tasks while they're hidden, and a project or a tag by its name (T-471).
            model.setStatus(parent.id, .backlog)
            model.setStatus(hit.id, .done)
            check("a search finds hidden backlog and done tasks", OutlineSnapshot.make(model).children(of: .task(parent.id)) == [.task(hit.id)])
            model.setProject(parent.id, "Needlework")
            model.setStatus(hit.id, .todo)
            model.taskSearch = "needlework"
            check("a search finds a project by its name", OutlineSnapshot.make(model).children(of: .header).contains(.task(parent.id)))
            model.taskSearch = ""
            model.deleteTasks([parent.id])
        }
        // The Backlog and Done toggles (T-471): each hides its tasks at every level, a backlog one with all under it; a done
        // task with an open one under it stays.
        if let open = require("a task titled Open now", model.addTask(status: .todo, title: "Open now")), let openDone = require("a task titled Done here", model.addSubtask(to: open.id, title: "Done here")),
           let openLater = require("a task titled Later here", model.addSubtask(to: open.id, title: "Later here")),
           let later = require("a task titled A story for later", model.addTask(status: .backlog, title: "A story for later")), let laterStep = require("a task titled Its step", model.addSubtask(to: later.id, title: "Its step")),
           let finished = require("a task titled Finished, but not all", model.addTask(status: .todo, title: "Finished, but not all")), let leftover = require("a task titled Left over", model.addSubtask(to: finished.id, title: "Left over")) {
            model.setStatus(openDone.id, .done)
            model.setStatus(openLater.id, .backlog)
            model.setStatus(finished.id, .done)
            let saved = (model.showBacklog, model.showDone)
            (model.showBacklog, model.showDone) = (false, false)
            var snapshot = OutlineSnapshot.make(model)
            let tops = snapshot.children(of: .header)
            check("at rest: no backlog or done task at any level, a backlog story with its steps",
                  tops.contains(.task(open.id)) && !tops.contains(.task(later.id)) && snapshot.children(of: .task(open.id)).isEmpty
                  && OutlineSnapshot.matches(model).contains(open.id), "\(snapshot.children(of: .task(open.id)))")
            check("a done task with an open one under it stays, so no open task hides",
                  tops.contains(.task(finished.id)) && snapshot.children(of: .task(finished.id)) == [.task(leftover.id)])
            model.showBacklog = true
            snapshot = OutlineSnapshot.make(model)
            check("Backlog shows them where they sit, steps too", snapshot.children(of: .header).contains(.task(later.id))
                  && snapshot.children(of: .task(later.id)) == [.task(laterStep.id)] && snapshot.children(of: .task(open.id)) == [.task(openLater.id)])
            (model.showBacklog, model.showDone) = (false, true)
            snapshot = OutlineSnapshot.make(model)
            check("Done shows done tasks where they sit", snapshot.children(of: .task(open.id)) == [.task(openDone.id)])
            (model.showBacklog, model.showDone) = saved
            model.deleteTasks([open.id, later.id, finished.id])
        }
        // --parent moves a task under another, or out to the top.
        if let child = require("a task titled Child", model.addTask(status: .todo, title: "Child")) {
            let moved = agent("task edit", ["task": child.key, "parent": task.key])
            check("task edit --parent makes it the last subtask", model.taskTree.parent(of: child.id) == task.id && model.taskTree.children(of: task.id).last == child.id,
                  "\(moved)")
            let refused = agent("task edit", ["task": task.key, "parent": child.key])
            check("and refuses a parent inside its own subtree", refused["error"] != nil && model.taskTree.parent(of: task.id) == nil, "\(refused)")
            _ = agent("task edit", ["task": child.key, "parent": "none"])
            check("--parent none makes it top level", model.taskTree.parent(of: child.id) == nil)
            model.deleteTasks([child.id])
        }
        check("Import Artifact takes only claude.ai artifact links",
              AppModel.artifactURL(" https://claude.ai/artifact/x?sk=k#top\n")?.absoluteString == "https://claude.ai/artifact/x"
                && AppModel.artifactURL("https://claude.ai/chat/x") == nil && AppModel.artifactURL("http://claude.ai/artifact/x") == nil
                && AppModel.artifactURL("not a link") == nil)
        model.deleteTasks([task.id, other.id])
    }

    // MARK: CLI

    private static func cliChecks(_ model: AppModel) async {
        func settle(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)) }
        if let add = AgentCommands.all.first(where: { $0.name == "task add" }) {
            let dashed = try? AgentCLI.parse(["--not-mine: a title"], for: add)
            let ended = try? AgentCLI.parse(["--project", "HQ", "--", "--backlog"], for: add)
            let typed = Result { try AgentCLI.parse(["A title", "--type", "bug"], for: add) }
            check("a title may start with --, a bare -- ends the options, and --type is unknown", dashed?["title"] == "--not-mine: a title"
                  && ended?["title"] == "--backlog" && ended?["backlog"] == nil && (try? typed.get()) == nil,
                  "\(String(describing: dashed)) \(String(describing: ended)) \(typed)")
        }
        let session = "5e550000-0000-4000-8000-000000000001"
        let added = agent("task add", ["title": "Dedup layers on push #perf", "project": "Registry", "body": "Goal.", "status": "backlog", "_session": session])
        let key = added["id"] as? String ?? ""
        let id = TaskItem.key(key) ?? -1
        check("task add --status backlog makes a backlog task first in the list, with project, tags and the session; no type, no list",
              added["status"] as? String == "backlog" && added["list"] == nil && model.taskTree.top().first == id && added["type"] == nil && model.task(id)?.type == nil
                && added["project"] as? String == "Registry" && (added["tags"] as? [String]) == ["perf"] && model.task(id)?.sessions == [session], "\(added)")
        let now = agent("task add", ["title": "Pair on this"])
        check("task add makes a todo task first in the list", now["status"] as? String == "todo" && model.taskTree.top().first == TaskItem.key(now["id"] as? String ?? ""))
        if let mine = TaskItem.key(now["id"] as? String ?? "") {
            model.setStatus(mine, .done)
            model.setStatus(mine, .todo)
            if let other = model.sessions.first(where: { $0.id != session })?.id {
                let refused = (agent("task edit", ["task": "T-\(mine)", "project": "Registry", "_session": other])["error"] as? JSONObject) ?? [:]
                check("a session's edit of a task it isn't on is refused, naming the task", refused["code"] as? String == "not_mine"
                      && (refused["message"] as? String ?? "").contains("Pair on this") && model.task(mine)?.project == nil, "\(refused)")
                let moveRefused = (agent("task move", ["task": "T-\(mine)", "status": "doing", "_session": other])["error"] as? JSONObject)?["code"] as? String
                check("and so is a move", moveRefused == "not_mine" && model.task(mine)?.status == .todo)
                // Every command that changes a task asks the same (T-323).
                func code(_ result: JSONObject) -> String? { (result["error"] as? JSONObject)?["code"] as? String }
                let subtasks = model.taskTree.children(of: mine).count
                let refusals = [
                    code(agent("task link", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "_session": other])),
                    code(agent("task unlink", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "_session": other])),
                    code(agent("task add", ["title": "Not mine to add", "parent": "T-\(mine)", "_session": other])),
                ]
                check("task link, unlink and add --parent refuse a task the session isn't on", refusals.allSatisfy { $0 == "not_mine" }
                      && model.task(mine)?.links.isEmpty == true && model.taskTree.children(of: mine).count == subtasks, "\(refusals)")
                let linked = agent("task link", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "not-mine": "true", "_session": other])
                let added = agent("task add", ["title": "Named by the user", "parent": "T-\(mine)", "not-mine": "true", "_session": other])
                check("and take --not-mine", code(linked) == nil && model.task(mine)?.links.count == 1 && added["parent"] as? String == "T-\(mine)",
                      "\(linked) \(added)")
                if let child = TaskItem.key(added["id"] as? String ?? "") { model.deleteTasks([child]) }
                agent("task unlink", ["task": "T-\(mine)", "item": "https://github.com/acme/registry/pull/418", "not-mine": "true", "_session": other])
                agent("task edit", ["task": "T-\(mine)", "project": "Registry", "not-mine": "true", "_session": other])
                check("--not-mine lets it through, without linking the session", model.task(mine)?.project == "Registry"
                      && model.task(mine)?.sessions.contains(other) == false)
                // Changed once, not taken: the note says so and how to take it, as the refusal does (T-992).
                let take = "`hq task move T-\(mine) doing --not-mine` takes it"
                let once = agentReply("task edit", ["task": "T-\(mine)", "add-tag": "named", "not-mine": "true", "_session": other])
                let note = (once["warnings"] as? [String])?.first ?? ""
                check("a --not-mine change says the session still isn't on the task, and how to take it (T-992)",
                      note.contains("still isn't on T-\(mine)") && note.contains(take) && (refused["message"] as? String ?? "").contains(take), note)
                agent("task move", ["task": "T-\(mine)", "status": "doing", "not-mine": "true", "_session": other])
                check("starting the task links the session", model.task(mine)?.sessions.contains(other) == true)
                agent("task edit", ["task": "T-\(mine)", "add-tag": "owned", "_session": other])
                check("then it's the session's: no flag needed", model.task(mine)?.tags.contains("owned") == true)
                agent("task edit", ["task": "T-\(mine)", "add-tag": "terminal"])
                check("a terminal needs no flag", model.task(mine)?.tags.contains("terminal") == true)
            }
        }
        let sub = agent("task add", ["title": "Part of it", "parent": key])
        check("task add --parent makes a subtask", sub["parent"] as? String == key && model.taskTree.children(of: id).count == 1)
        // A wrong move is recorded and undone: the session's task under its own, as the EP session did.
        if let stray = TaskItem.key(agent("task add", ["title": "Stray", "_session": session])["id"] as? String ?? "") {
            let before = model.task(stray)
            agent("task edit", ["task": "T-\(stray)", "parent": key, "_session": session])
            check("a session moves its own task under another of its own", model.task(stray)?.parent == id)
            let history = agent("task history", ["task": "T-\(stray)"])
            let changes = ((history["edits"] as? [JSONObject])?.first?["changes"] as? [String]) ?? []
            check("task history shows the move: the parent, old → new", changes.contains("parent none → \(key)"), "\(history)")
            let asked = agent("task undo", ["task": "T-\(stray)"])
            check("task undo without --yes only says what it would put back", asked["wouldRevert"] != nil && model.task(stray)?.parent == id)
            agent("task undo", ["task": "T-\(stray)", "yes": "true"])
            check("task undo --yes puts the task back where it was", model.task(stray)?.parent == nil
                  && model.task(stray)?.order == before?.order, "\(String(describing: model.task(stray)?.parent))")
            agent("task delete", ["task": "T-\(stray)", "yes": "true"])
        }
        let review = agent("task move", ["task": key, "status": "review"])
        check("task move review is refused, pointing to hq ping", (review["error"] as? JSONObject)?["code"] as? String == "usage"
              && ((review["error"] as? JSONObject)?["message"] as? String)?.contains("hq ping") == true, "\(review)")
        let pinged = agent("ping", ["text": "Canary green", "link": key])
        check("hq ping is a ping with its link", pinged["state"] as? String == "ping"
              && ((pinged["links"] as? [JSONObject])?.first?["id"] as? String) == key, "\(pinged)")
        let reminded = agent("remind", ["text": "Check the canary", "at": "in 2h"])
        check("hq remind sets a reminder for later", reminded["state"] as? String == "later" && reminded["due"] != nil, "\(reminded)")
        // T-311: a reminder that links a task marks the task's row until it's done; the one due first wins.
        if let id = TaskItem.key(key) {
            let later = model.remind("Look at T-12 later", at: .now.addingTimeInterval(7200), links: [ModalRoute.task(id).selectionKey])
            let due = model.remind("Look at T-12 now", at: .now.addingTimeInterval(-60), links: [ModalRoute.task(id).selectionKey])
            let shown = model.reminder(for: .task(id))
            check("a task linked by a reminder shows it, the one due first, orange", shown?.id == due.id && model.reminderMark(due).due
                  && !model.reminderMark(later).due, "\(shown?.text ?? "none")")
            model.setDone(due.id, true)
            check("done, the next one shows", model.reminder(for: .task(id))?.id == later.id)
            model.removeNotice(due.id)
            model.removeNotice(later.id)
            check("none left, no mark", model.reminder(for: .task(id)) == nil)
        }
        let unreadable = agent("remind", ["text": "Check", "at": "someday"])
        check("hq remind refuses a time it can't read", (unreadable["error"] as? JSONObject)?["code"] as? String == "usage")
        let mine = agent("remind", ["text": "Look at the canary again", "at": "in 3h", "_session": session])
        let mineID = String((mine["id"] as? String ?? "").prefix(8))
        let others = agent("reminder delete", ["id": String((reminded["id"] as? String ?? "").prefix(8)), "_session": session])
        check("a session can't delete a reminder it didn't set", (others["error"] as? JSONObject)?["code"] as? String == "not_mine", "\(others)")
        let completed = agent("reminder done", ["id": mineID, "_session": session])
        check("hq reminder done completes a reminder this session set", completed["read"] != nil, "\(completed)")
        agent("reminder delete", ["id": mineID, "_session": session])
        check("hq reminder delete removes one this session set", !model.notices.contains { $0.text == "Look at the canary again" })
        let rows = (agent("ls", ["kind": "reminders"])["reminders"] as? [JSONObject]) ?? []
        check("hq ls reminders lists them, later ones as later", rows.contains { $0["text"] as? String == "Check the canary" && $0["state"] as? String == "later" })
        check("hq ls notifications is gone", agent("ls", ["kind": "notifications"])["error"] != nil)
        model.flushNoteWrites()
        if let path = model.task(id)?.path {
            try? (try? String(contentsOfFile: path, encoding: .utf8))?.replacingOccurrences(of: "status:", with: "type: bug\naliases: [dedup]\nstatus:")
                .write(toFile: path, atomically: true, encoding: .utf8)
            await settle(0.8)
            let statusBefore = model.task(id)?.status.rawValue
            agent("task edit", ["task": key, "body": "New description.", "add-tag": "chunks", "remove-tag": "perf"])
            await settle()
            let note = FrontMatter((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
            check("task edit changes what it's given and keeps the rest",
                  note.body == "New description.\n" && note.list("tags") == ["chunks"] && note.string("type") == "bug"
                    && note.list("aliases") == ["dedup"] && note.string("status") == statusBefore, note.text)
        }
        agent("task link", ["task": key, "item": "https://github.com/acme/registry/pull/418"])
        check("task link adds a PR", model.task(id)?.links.map(\.absoluteString) == ["https://github.com/acme/registry/pull/418"])
        // ls tasks lists todo and doing, as the page at rest; --backlog adds the backlog, --search finds any status (T-471).
        let atRest = agent("ls", ["kind": "tasks"])["tasks"] as? [JSONObject] ?? []
        let listed = agent("ls", ["kind": "tasks", "backlog": "true"])["tasks"] as? [JSONObject] ?? []
        let found = agent("ls", ["kind": "tasks", "search": model.task(id)?.title ?? "-"])["tasks"] as? [JSONObject] ?? []
        check("ls tasks lists the open ones, --backlog the backlog too, --search any status",
              atRest.allSatisfy { ["todo", "doing"].contains($0["status"] as? String ?? "") && $0["list"] == nil && $0["type"] == nil }
                && listed.contains { $0["status"] as? String == "backlog" } && found.contains { $0["id"] as? String == key },
              "\(atRest.count) \(listed.count) \(found.count)")
        let file = agent("file new", ["title": "Push path plan", "body": "# Push path plan\n", "_session": session, "task": key])
        check("file new links the file to its task and session", (file["tasks"] as? [String]) == [key] && model.files.contains { $0.tasks == [id] && $0.sessions == [session] })
        check("a note made for a task is in the task's project", model.files.first { $0.title == "Push path plan" }?.project == model.project(ofTask: id),
              "\(String(describing: model.files.first { $0.title == "Push path plan" }?.project)) vs \(String(describing: model.project(ofTask: id)))")
        check("file show takes a name without .md", agent("file show", ["file": "\(Vault.dayString(.now)) - Push path plan"])["body"] as? String == "# Push path plan\n")
        agent("file new", ["title": "Push path, second pass", "body": "# Push path, second pass\n", "_session": session, "task": key])
        let commas = agent("ping", ["text": "Second pass ready", "link": "\(key),\(Vault.dayString(.now)) - Push path, second pass"])
        check("hq ping --link takes a file name with a comma in it", (commas["links"] as? [JSONObject])?.count == 2, "\(commas)")
        if let second = model.files.first(where: { $0.title == "Push path, second pass" }) { model.deleteFile(second.id) }
        if let made = model.files.first(where: { $0.title == "Push path plan" }), let path = made.path {
            model.setProject(of: .file(made.id), "Registry")
            check("a file's row sets its project", model.file(made.id)?.project == "Registry")
            await undoStep(model)
            model.deleteFile(made.id)
            check("Delete on a file moves its note to the Trash", model.file(made.id) == nil && !FileManager.default.fileExists(atPath: path))
            model.undoManager?.undo()
            await expect("Undo brings it back", model.file(made.id) != nil && FileManager.default.fileExists(atPath: path))
            let asked = agent("file delete", ["file": made.id])
            check("file delete without --yes only says what it would delete", asked["wouldDelete"] as? String == made.id && model.file(made.id) != nil)
            agent("file delete", ["file": made.id, "yes": "true"])
            check("file delete --yes moves the note to the Trash", model.file(made.id) == nil && !FileManager.default.fileExists(atPath: path))
        }
        // task delete takes the task and its subtasks, only with --yes.
        if let parent = agent("task add", ["title": "Delete me"])["id"] as? String,
           let child = agent("task add", ["title": "Delete me too", "parent": parent])["id"] as? String {
            let asked = agent("task delete", ["task": parent])
            check("task delete without --yes only says what it would delete", asked["wouldDelete"] as? [String] == [parent, child]
                  && model.task(TaskItem.key(parent)) != nil)
            let deleted = agent("task delete", ["task": parent, "yes": "true"])
            check("task delete --yes deletes the task and its subtasks", deleted["deleted"] as? [String] == [parent, child]
                  && model.task(TaskItem.key(parent)) == nil && model.task(TaskItem.key(child)) == nil)
        }
        await noteStaysChecks(model)

        // A session started with a first message: a prompt file any shell reads whole.
        let message = "Work on \(key): it's \"quoted\", costs $5, runs `ls`,\nhas lines\nand 🦀."
        let before = model.ghosttyLog.count
        let started = agent("session new", ["name": "\(key) Dedup", "task": key, "message": message, "_cwd": "/tmp"])
        let spawned = started["id"] as? String ?? "-"
        let command = model.ghosttyLog.count > before ? model.ghosttyLog[before] : ""
        let promptPath = Store.directory.appending(path: "Prompts/\(spawned).md").path
        check("session new types claude with its id, name and the prompt file",
              command.contains("claude --session-id \(spawned) --name '\(key) Dedup' \"$(cat '\(promptPath)')\""), command)
        check("the prompt file keeps quotes, $, backticks, newlines and emoji",
              (try? String(contentsOfFile: promptPath, encoding: .utf8)) == message)
        check("the new session works on the task, at the end of the grid", model.task(id)?.sessions.contains(spawned) == true && model.gridSessions.last?.id == spawned)
        model.ghosttyFails = true
        model.beginStart(task: id)
        model.startFromDraft()
        await expect("a start Ghostty refuses keeps the form and says why", model.modal == .start && model.startDraft != nil && model.problem == .ghosttyUnreachable)
        model.ghosttyFails = false
        model.closeModal()
        model.problem = nil
        check("session new needs a name", (agent("session new", ["name": " ", "_cwd": "/tmp"])["error"] as? JSONObject)?["code"] as? String == "usage")
    }

    /// Ends Undo's group as the end of an event does: a test copy gets no events, so without it every change since the last
    /// Undo is one step (T-909). The next change is then an Undo step of its own; a group that stays open fails.
    static func undoStep(_ model: AppModel) async {
        guard let undo = model.undoManager else { return }
        await UITest.endUndoGroup(model)
        for _ in 0..<50 where undo.groupingLevel > 0 { try? await Task.sleep(for: .milliseconds(20)) }
        if undo.groupingLevel > 0 { check("Undo's group closes between two steps", false, "still open, level \(undo.groupingLevel)") }
    }

    /// Two changes with a step between: one Undo takes back the second alone (T-909).
    private static func undoStepChecks(_ model: AppModel) async {
        guard let task = model.addTask(status: .todo, title: "Two steps"), model.undoManager != nil else { return }
        await undoStep(model)
        model.setStatus(task.id, .doing)
        await undoStep(model)
        model.setStatus(task.id, .done)
        model.undoManager?.undo()
        check("with a step between two changes, Undo takes back the second alone", model.task(task.id)?.status == .doing,
              String(describing: model.task(task.id)?.status))
        model.deleteTasks([task.id])
    }

    /// A check of what happens a moment later: passes as soon as `ok` holds, at most `seconds`.
    static func expect(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "", within seconds: Double = 3) async {
        var passed = ok()
        let deadline = Date.now.addingTimeInterval(seconds)
        while !passed && Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            passed = ok()
        }
        check(name, passed, passed ? "" : detail())
    }

    /// Waits for the reads of sessions' files a hook started off the main thread (T-683).
    static func settleReads(_ model: AppModel) async {
        for _ in 0..<200 where model.sessionReads > 0 { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// What a check needs: a lookup that found nothing records one FAIL naming it.
    static func require<T>(_ what: String, _ value: T?) -> T? {
        if value == nil { check("the self-test finds \(what)", false, "not found") }
        return value
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate and closes sheets first: an open sheet refuses terminate.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
