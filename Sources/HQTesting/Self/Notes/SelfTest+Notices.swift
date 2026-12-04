import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Notifications

    static func noticeChecks(_ model: AppModel) async {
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
                      && model.reviewText(pushed.items[index]) == GitHubItem.reviewText(pushed.items[index], waits: true))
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
        let quiet = Notice(kind: .reminder, text: "Water the ficus", at: .now, dueAt: .now.addingTimeInterval(-1))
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
}
