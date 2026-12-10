import AppKit
import HQKit
import IOKit.pwr_mgt
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
@testable import HQCore

extension Snapshot {
    static func pages(_ model: AppModel) -> [Page] {
        func copySlackLink() {
            RecordedWorld.clipboard(SlackService.fixtureLink)
        }
        /// A prompt HQ holds for a seed session, as `hq hook --answer` makes one (T-976).
        func hold(_ model: AppModel, _ session: String, _ tool: String, _ input: [String: Any], suggestions: [[String: Any]]? = nil) {
            var event: [String: Any] = ["hook_event_name": "PermissionRequest", "session_id": session, "cwd": "/tmp", "tool_name": tool, "tool_input": input]
            if let suggestions { event["permission_suggestions"] = suggestions }
            guard let data = try? JSONSerialization.data(withJSONObject: event), let prompt = need(PendingPrompt(event: data), "prompt from its hook event") else { return }
            model.prompts = [prompt]
            model.open(.session(session))
        }
        let flow = "```mermaid\ngraph LR\n  part[Upload part] -->|503| budget{Budget left?}\n  budget -->|yes| part\n  budget -->|no| fail[Return the error]\n```"
        let pr = "https://github.com/acme/registry/pull/418"
        return [
            Page(name: "cockpit"),
            // The Synthwave theme (T-1036): the night violet page under its sunset sky, something waiting, in its film grain; at
            // the user's zoom, the grain and the scanlines on the screen's pixels.
            Page(name: "cockpit-synthwave", theme: .synthwave),
            Page(name: "cockpit-synthwave-zoom", zoom: 1.15, theme: .synthwave),
            Page(name: "cockpit-synthwave-scanlines", theme: .synthwave) { _ in Look.shared.texture = .scanlines },
            Page(name: "cockpit-synthwave-scanlines-zoom", zoom: 1.15, theme: .synthwave) { _ in Look.shared.texture = .scanlines },
            Page(name: "cockpit-synthwave-plain", theme: .synthwave) { _ in Look.shared.texture = .none },
            // Nothing waits: its calm night sky.
            Page(name: "cockpit-synthwave-calm", theme: .synthwave) { model in
                model.sessions = model.sessions.filter { !$0.status.needsYou }
                model.notices = model.notices.filter { $0.dueAt != nil }
            },
            // A review dismissed, under All: "Dismissed" in its own group, no orange (T-693, T-1039), and #430, whose reminder is
            // still to come, in Snoozed, its pill saying until when; each fold saying Hide; the image-sync stack open and the drafts shown (T-961);
            // static-cdn #512, a folded stack's base, selected: its tile's count on the selection.
            Page(name: "cockpit-dismissed") { model in
                model.settings.prFilter = .all
                model.openStacks = ["https://github.com/acme/image-sync/pull/80"]
                model.expandedCards = [.drafts, .snoozed, .dismissed]
                if let review = need(model.reviewRequests.first(where: model.waitsForReview), "review that waits") { model.dismissReview(review.url) }
                model.selectedItem = ModalRoute.github("https://github.com/acme/static-cdn/pull/512").selectionKey
            },
            // Snoozed and Dismissed shown under Active, Sessions folded to bring them up: #430, its reminder still to come, "Until …"
            // in Snoozed, above a review the user dismissed.
            Page(name: "cockpit-later") { model in
                model.settings.folded = [.sessions]
                model.expandedCards = [.snoozed, .dismissed]
                if let review = need(model.reviewRequests.first(where: model.waitsForReview), "review that waits") { model.dismissReview(review.url) }
            },
            // The Projects filter on (T-863): Registry and CDN hidden, the count shown beside the glyph, on its own glass (T-927).
            Page(name: "cockpit-projects") { $0.settings.projectFilter = .hiding([AppModel.projectKey("Registry"), AppModel.projectKey("CDN")]) },
            // One project shown: its name beside the glyph (T-927).
            Page(name: "cockpit-project-one") { $0.settings.projectFilter = .only([AppModel.projectKey("HQ")]) },
            // The Projects popover (T-910): Registry and CDN unchecked, what waits there on their lines.
            Page(name: "cockpit-projects-open", capture: .popover) { model in
                model.settings.projectFilter = .hiding([AppModel.projectKey("Registry"), AppModel.projectKey("CDN")])
                model.projectsOpen = true
            },
            // The Reminders popover past its height: the list scrolls, its bar at the popover's right edge (T-917).
            Page(name: "cockpit-reminders-open", capture: .popover) { model in
                for n in 1...8 {
                    model.notices.append(Notice(kind: .reminder, text: "Follow up on part \(n) of the rollout", links: n.isMultiple(of: 3) ? ["task:13"] : [],
                                                at: seeded, dueAt: seeded.addingTimeInterval(Double(n) * 86_400)))
                }
                model.remindersShown = true
            },
            // A reminder edited in its row's place: its words in a field, its time the one button (T-918).
            Page(name: "cockpit-reminder-edit", capture: .popover) { model in
                model.reminderEditing = model.upcomingReminders.first { !$0.links.isEmpty }?.id
                model.remindersShown = true
            },
            // Files open past twenty rows: they scroll inside the card, scrolled a little so both edges fade (T-527).
            Page(name: "cockpit-files-open") { model in
                for n in 1...26 { _ = model.addFile(title: "Notes on part \(n) of the long list", date: seeded.addingTimeInterval(-Double(n) * 3600)) }
                model.expandedCards = [.files]
                await ready()
                let tall = CGFloat(PRCards.scrollsPast) * Metric.itemRow
                @MainActor func found() -> NSScrollView? {
                    mainWindow?.contentView.flatMap { views(NSScrollView.self, in: $0).first { abs($0.frame.height - tall) < 1 } }
                }
                @MainActor func seen() -> String {
                    let heights = mainWindow?.contentView.map { views(NSScrollView.self, in: $0).map { "\(Int($0.frame.height))" }.joined(separator: ", ") }
                    return "its scroll views \(heights ?? "none: no window") pt tall, \(model.listedFiles.count) files, cards open \(model.expandedCards.map(\.rawValue))"
                }
                // Its rows may land after the page holds still (T-1025): the list is waited for, and a late one said.
                if found() == nil {
                    let before = seen(), started = Date.now
                    await until(5) { found() != nil }
                    if found() != nil { print("  the Files card's list came \(Int(Date.now.timeIntervalSince(started) * 1000)) ms after the page held still; then \(before)") }
                }
                guard let list = found() else { return fail("the Files card's files scroll in no list \(Int(tall)) pt tall, as past twenty rows: \(seen())") }
                scroll(toTopOf: list, below: Metric.boxRow * 3)
                list.contentView.scroll(to: NSPoint(x: 0, y: Metric.itemRow * 2.5))
                list.reflectScrolledClipView(list.contentView)
                await ready()
            },
            Page(name: "cockpit-zoom", zoom: 1.3),
            // Tasks with the Backlog toggle on: backlog tasks where they sit, flat, the dashed glyph (T-471).
            Page(name: "cockpit-backlog") { model in
                model.settings.showBacklog = true
                await ready()
                scroll(to: 1)
                select(task: 36)
            },
            // Tasks with the Done toggle on: done tasks where they sit.
            Page(name: "cockpit-done") { model in
                model.settings.showDone = true
                await ready()
                scroll(to: 1)
            },
            // A selected task with every kind of link, one a Slack message too long for a line (T-377, T-429).
            Page(name: "cockpit-links") { model in
                SeedData.linkEveryKind(model)
                await ready()
                scroll(toTopOf: TaskOutlineView.self, below: Metric.skyHeight / 4)
                select(task: 13)
            },
            Page(name: "cockpit-description-edit") { model in
                // Drawn on screen first, then edited from its first line as a double-click there does: the editor opens at the
                // text's height, and its caret never scrolls the text while the box grows to its own.
                model.shownDescriptions.insert(13)
                await ready()
                scroll(to: 0.45)
                await ready()
                model.editorCaret = .zero
                model.editDescription(13)
                await ready()
                scroll(to: 0.45)
            },
            Page(name: "cockpit-folded") { $0.settings.folded = [.pullRequests, .files] },
            Page(name: "cockpit-nested") { model in
                // A block inside a story, with a block of its own: every tray's edges (T-445).
                if let inner = need(model.addSubtask(to: 51, title: "Token exchange in the init container"), "story T-51 to add to") {
                    _ = model.addSubtask(to: inner.id, title: "Read the token from the projected volume")
                    _ = model.addSubtask(to: inner.id, title: "Refresh it before it expires")
                }
                _ = model.addSubtask(to: 51, title: "Retry while the identity isn't ready")
                await ready()
                scroll(toTopOf: TaskOutlineView.self, below: Metric.skyHeight / 4)
            },
            // Stories open on one line, one folded with its progress under its line; their paddings in the layout probe (T-962).
            Page(name: "cockpit-stories") { model in
                model.setFold(22, .hidden)
                await ready()
                scroll(toTopOf: TaskOutlineView.self, below: Metric.skyHeight / 4)
            },
            // An open story selected, the rows with the keyboard: its ring goes round its whole tray, its subtasks too.
            Page(name: "cockpit-story-selected") { model in
                model.setFold(22, .hidden)
                await ready()
                guard let root = mainWindow?.contentView, let outline = need(views(TaskOutlineView.self, in: root).first, "task outline"),
                      let coordinator = need(outline.coordinator, "outline coordinator") else { return }
                TestRun.keyWindow = true
                coordinator.select([13])
                mainWindow?.makeFirstResponder(outline)
                coordinator.keyboardChanged()
                scroll(toTopOf: TaskOutlineView.self, below: Metric.skyHeight / 4)
                await ready()
            },
            // A folded story and open ones at the window's foot, under the bottom light: the page's color under their trays,
            // as under cards, never the sky (T-1125).
            Page(name: "cockpit-stories-foot") { model in
                model.setFold(22, .hidden)
                await ready()
                scroll(task: 22, above: Metric.skyHeight / 4)
            },
            // Sessions' header pinned under the toolbar, its cards passing under it (T-542).
            Page(name: "cockpit-pinned") { _ in
                await ready()
                scroll(toTopOf: SessionGrid.GridView.self, below: -Metric.card / 2)
            },
            // Pull Requests' header just pinned: Sessions' header, pushed above the line, shows nowhere under the toolbar (T-980).
            Page(name: "cockpit-pinned-prs") { _ in
                await ready()
                scroll(toTopOf: SessionGrid.GridView.self) { grid in -(cardsEnd(grid) + Space.xxl + Space.xs + Space.sm) }
                await ready()
            },
            // A PR row selected, its section with the keyboard: RowHighlight, as the task list's selection (T-1148).
            Page(name: "cockpit-pr-selected") { model in
                guard let item = need(model.github?.items.first(where: { $0.kind == .pullRequest }), "pull request") else { return }
                model.select(ModalRoute.github(item.url).selectionKey, in: .pullRequests, inModal: false)
                await ready()
                scroll(toTopOf: SessionGrid.GridView.self) { grid in -(cardsEnd(grid) + Space.xxl + Space.xs + Space.sm) }
                await ready()
            },
            // Pull Requests' header half way up, pushing Sessions' away: its band whole over the cards gone under it (T-980).
            Page(name: "cockpit-handoff-prs") { _ in
                await ready()
                scroll(toTopOf: SessionGrid.GridView.self) { grid in -(cardsEnd(grid) + Space.xxl + Space.xs) + Metric.sectionBar / 2 }
                await ready()
            },
            // Files' header pinned: the seed's biggest team, open before the scroll, folded (T-542).
            Page(name: "cockpit-pinned-files") { model in
                model.openTeam = seedTeam(model)
                await ready()
                scroll(toTopOf: TaskOutlineView.self, below: Metric.skyHeight / 3)
                await ready()
                if model.openTeam != nil { fail("an open team stays open under Files' pinned header") }
            },
            // Tasks' header arriving: Files' header leaves before it, its foot on the arriving one's top (T-542).
            Page(name: "cockpit-pinned-handoff") { _ in
                await ready()
                scroll(toTopOf: TaskOutlineView.self, below: Metric.sectionBar / 2)
            },
            // At the user's zoom: Tasks' header pinned over its cards (T-542).
            Page(name: "cockpit-pinned-zoom", zoom: 1.15) { _ in
                await ready()
                scroll(toTopOf: TaskOutlineView.self, below: -Metric.skyHeight / 2)
            },
            Page(name: "cockpit-search") { $0.search = "cdn" },
            Page(name: "cockpit-banner") { $0.problem = .ghosttyAccess },
            Page(name: "cockpit-empty") { $0.search = "zzzz" },
            // Every section with nothing in it (T-902): its header's line alone, with the link that helps.
            Page(name: "cockpit-nothing") { model in
                model.sessions = []
                model.files = []
                model.artifacts = []
                model.tasks = model.tasks.map { task in
                    var task = task
                    if task.status.isOpen { task.status = .backlog }
                    return task
                }
                if var github = model.github {
                    github.items = github.items.filter { model.prGroup($0) == .waiting && $0.state != .draft }
                    model.github = github
                }
            },
            // The seed's biggest team open over the cards under it and Files, one of its rows selected.
            Page(name: "cockpit-team") { model in
                model.openTeam = seedTeam(model)
                if let lead = need(model.openTeam, "team"), let row = need(model.team(of: lead).first, "row in its team") {
                    model.selectSection(.sessions)
                    model.selectedSession = row.session.id
                }
                await ready()
                scroll(toTopOf: SessionGrid.GridView.self, below: Metric.skyHeight / 4)
            },
            // Sessions' header pinned over the seed's biggest team, open: its top goes under the band, as the cards do.
            Page(name: "cockpit-team-pinned") { model in
                model.openTeam = seedTeam(model)
                await ready()
                scroll(toTopOf: SessionGrid.GridView.self, below: -Metric.card / 2)
                await ready()
                if model.openTeam == nil { fail("an open team folds under Sessions' own pinned header") }
            },
            // Two drags at once, through AppKit's own drop path, to see both: a session over the second card (its ring) and
            // over the top of the open team's third row (the line among its rows).
            Page(name: "cockpit-drop") { model in
                await dragScene(model) { grid, team, rows, loose in
                    if let row = need(team.rowFrame(rows[2]), "third row in the team") { hover(team, loose, from: grid, at: NSPoint(x: row.midX, y: row.minY + 2)) }
                    if let card = need(grid.item(at: IndexPath(item: 1, section: 0))?.view.frame, "second card") { hover(grid, loose, from: grid, at: NSPoint(x: card.midX, y: card.midY)) }
                }
            },
            // At the user's zoom: its first row's ring, and the line where it lands before the first card, past the grid's edge.
            Page(name: "cockpit-drop-team", zoom: 1.15) { model in
                await dragScene(model) { grid, team, rows, loose in
                    if let row = need(team.rowFrame(rows[0]), "first row in the team") { hover(team, loose, from: grid, at: NSPoint(x: row.midX, y: row.midY)) }
                    if let card = need(grid.item(at: IndexPath(item: 0, section: 0))?.view.frame, "first card") {
                        let twoColumns = SessionGrid.columns(for: grid.frame.width) > 1
                        hover(grid, loose, from: grid, at: twoColumns ? NSPoint(x: card.minX + 4, y: card.midY) : NSPoint(x: card.midX, y: card.minY + 3))
                    }
                }
            },
            Page(name: "modal-task", capture: .sheet) { $0.open(.task(13)) },
            // A task's window in Synthwave: its calm night sky.
            Page(name: "modal-task-synthwave", capture: .sheet, theme: .synthwave) { $0.open(.task(13)) },
            // A subtask's top: its parent's long title, then since when it's in its status (T-1120).
            Page(name: "modal-subtask", capture: .sheet) { $0.open(.task(53)) },
            // At the user's zoom: no wider than a 756 pt window (T-544).
            Page(name: "modal-task-zoom", capture: .sheet, zoom: 1.15) { $0.open(.task(13)) },
            // What blocks it (T-760): a long reason, several blocking tasks, one of them done.
            Page(name: "modal-task-blocked", capture: .sheet) { model in
                model.block(13, reason: "Waiting on the storage team's answer about the multipart complete retries, and on the canary in eu-west "
                            + "staying green for a full day before the budget goes to every region")
                for other in [16, 22, 7, 33] { model.addLink(13, .blockedBy, other) }
                if let done = need(model.tasks.first(where: { $0.status == .done && $0.parent == nil }), "done task at the top") { model.addLink(13, .blockedBy, done.id) }
                model.open(.task(13))
            },
            // Its relations, then its subtasks as the list's cards (2026-11-10).
            Page(name: "modal-task-subtasks", capture: .sheet) { model in
                model.open(.task(16))
                await ready()
                scrollSheetToEnd()
            },
            // Its links at the window's end: a long Slack message cut at the end, a web address in the middle (T-429).
            Page(name: "modal-task-links", capture: .sheet) { model in
                SeedData.linkEveryKind(model)
                model.open(.task(13))
                await ready()
                scrollSheetToEnd()
            },
            Page(name: "modal-task-edit", capture: .sheet) { model in
                model.open(.task(13))
                model.editDescription(13)
            },
            // The Archive (T-471): its stories by when they went, a search that finds tasks under a story, nothing archived,
            // and an archived task's window.
            Page(name: "modal-archive", capture: .sheet) { model in
                model.archiveShown = SeedData.archive(now: model.now)
                model.open(.archive)
            },
            Page(name: "modal-archive-search", capture: .sheet) { model in
                model.archiveShown = SeedData.archive(now: model.now)
                model.archiveQuery = "drag"
                model.open(.archive)
            },
            Page(name: "modal-archive-empty", capture: .sheet) { model in
                model.archiveShown = .empty
                model.open(.archive)
            },
            Page(name: "modal-archived-task", capture: .sheet) { model in
                model.archiveShown = SeedData.archive(now: model.now)
                model.open(.archive)
                model.open(.archivedTask(301), push: true)
            },
            Page(name: "modal-reminder", capture: .sheet) { model in
                RecordedWorld.clipboard(nil)
                model.beginReminder()
            },
            Page(name: "modal-new-task", capture: .sheet) { model in
                RecordedWorld.clipboard(nil)
                model.beginTask(.todo)
            },
            Page(name: "modal-new-file", capture: .sheet) { $0.beginNewFile() },
            Page(name: "modal-import-artifact", capture: .sheet) { $0.beginImport() },
            // A Slack link copied before New Reminder… and New Task… (T-313).
            Page(name: "modal-reminder-slack", capture: .sheet) { model in
                copySlackLink()
                model.beginReminder()
            },
            // Remind Me… on a task (T-343): linked, named after it; the copied Slack link stays out.
            Page(name: "modal-remind-task", capture: .sheet) { model in
                copySlackLink()
                model.beginReminder(about: .task(13))
            },
            Page(name: "modal-new-task-slack", capture: .sheet) { model in
                copySlackLink()
                model.beginTask(.todo)
            },
            Page(name: "modal-caught-up", capture: .sheet) { model in
                model.sessions = model.sessions.filter { !$0.status.needsYou }
                model.notices = model.notices.filter { $0.dueAt != nil }
                model.beginReminder()
            },
            // A pinged session's window: its ping on top, in full, with what it links (T-893).
            Page(name: "modal-session-ping", capture: .sheet) { model in if let pinged = need(model.sessions.first(where: { $0.ping != nil }), "session with a ping") { model.open(.session(pinged.id)) } },
            Page(name: "modal-session-ping-synthwave", capture: .sheet, theme: .synthwave) { model in if let pinged = need(model.sessions.first(where: { $0.ping != nil }), "session with a ping") { model.open(.session(pinged.id)) } },
            Page(name: "modal-session-question", capture: .sheet) { $0.open(.session("250a8563-5c74-4592-a463-b41398dc5b55")) },
            Page(name: "modal-session-plan", capture: .sheet) { $0.open(.session("83b6ab7a-8155-40ac-b149-16e2b8313b81")) },
            // The answer forms (T-976): a question with tabs, a diagram and previews; a multi-select one; a plan; a permission.
            Page(name: "modal-answer-question", capture: .sheet) { model in
                hold(model, "250a8563-5c74-4592-a463-b41398dc5b55", "AskUserQuestion", ["questions": [
                    ["question": "Which **retry budget** should uploads share? It follows acme/registry#43.\n\n\(flow)", "header": "Budget", "multiSelect": false, "options": [
                        ["label": "Per upload (Recommended)", "description": "One budget of 3 for every part of an upload: a slow part can't starve the others.",
                         "preview": "```swift\nlet budget = RetryBudget(attempts: 3)\nfor part in upload.parts {\n    try await part.send(within: budget)\n}\n```"],
                        ["label": "Per part", "description": "3 attempts for each part, as today.",
                         "preview": "```swift\nfor part in upload.parts {\n    try await part.send(attempts: 3)\n}\n```"],
                        ["label": "None", "description": "Fail the upload on the first `503`."]]],
                    ["question": "Which sizes get the budget?", "header": "Sizes", "multiSelect": true, "options": [
                        ["label": "Small", "description": "Under 8 MB"], ["label": "Large", "description": "8 MB and up"]]]]])
            },
            Page(name: "modal-answer-multi", capture: .sheet) { model in
                hold(model, "250a8563-5c74-4592-a463-b41398dc5b55", "AskUserQuestion", ["questions": [
                    ["question": "Which checks should run before a release?", "header": "Checks", "multiSelect": true, "options": [
                        ["label": "Unit tests", "description": "HQKit's, in seconds."],
                        ["label": "UI test", "description": "Real clicks into a test copy, about a minute."],
                        ["label": "Perf budgets", "description": "Launch and scroll times on a copy of the store."]]],
                    ["question": "Who reviews?", "header": "Reviewer", "multiSelect": false, "options": [
                        ["label": "Me", "description": ""], ["label": "Nobody", "description": ""]]]]])
            },
            Page(name: "modal-answer-plan", capture: .sheet) { model in
                hold(model, "83b6ab7a-8155-40ac-b149-16e2b8313b81", "ExitPlanMode", ["plan":
                    "# Chunk cache eviction\n\nEvict by size, oldest first, once the cache passes its budget.\n\n\(flow)\n\n## Steps\n\n1. Measure the cache's size on each write.\n2. Evict the oldest chunks past **2 GB**.\n3. Log each eviction with its chunk and age.\n\n| Step | Files | Risk |\n|:--|:--|:--|\n| Measure | `cache.rs` | low |\n| Evict | `cache.rs`, `lru.rs` | medium |"])
            },
            // A permission HQ doesn't hold (T-985): its description, why, and Focus.
            Page(name: "modal-unheld-permission", capture: .sheet) { model in
                let id = "5eed0000-0000-4000-8000-00000000000b"
                if var item = model.session(id) {
                    item.toolDetail = "Restart the staging API to pick up the new retry budget"
                    model.put(item)
                }
                model.unheld[id] = .oldHook
                model.open(.session(id))
            },
            Page(name: "modal-unheld-question", capture: .sheet) { model in
                let id = "250a8563-5c74-4592-a463-b41398dc5b55"
                if var item = model.session(id) {
                    item.questionCount = 3
                    model.put(item)
                }
                model.unheld[id] = .oldHook
                model.open(.session(id))
            },
            Page(name: "modal-answer-permission", capture: .sheet) { model in
                hold(model, "5eed0000-0000-4000-8000-00000000000b", "Bash",
                     ["command": "kubectl rollout restart deploy/registry-api -n registry-staging", "description": "Restart the staging API to pick up the new retry budget"],
                     suggestions: [["type": "addRules", "rules": [["toolName": "Bash", "ruleContent": "kubectl rollout restart:*"]], "behavior": "allow", "destination": "localSettings"]])
            },
            Page(name: "modal-file", capture: .sheet) { model in if let file = need(model.files.first, "file") { model.open(.file(file.id)) } },
            Page(name: "modal-file-edit", capture: .sheet) { model in
                if let file = need(model.files.first, "file") { model.open(.file(file.id)); model.beginFileEdit(file.id) }
            },
            // Find in a note (T-922): every match marked in its text, a table cell and code, the one shown apart.
            Page(name: "modal-file-find", capture: .sheet) { model in
                let body = "Each upload part gets at most 3 attempts, then the retry budget says no.\n\n"
                    + "| Error | Retry |\n|---|---|\n| 503 | retry with jitter |\n| 404 | never |\n\n```\nlet retry = Budget(attempts: 3)\n```\n\n- Retry only idempotent calls\n"
                guard let file = need(model.addFile(title: "Retry budget", body: body), "file it adds") else { return }
                model.open(.file(file.id))
                await ready()
                await find(model, "retry")
            },
            Page(name: "modal-file-full", capture: .sheet) { model in model.settings.wideNotes = true; model.showBlockControls = true; if let file = need(model.files.first, "file") { model.open(.file(file.id)) } },
            // T-490: a wide table in place, cut and fading, Expand in its corner as under the pointer.
            Page(name: "modal-file-wide", capture: .sheet) { model in
                if let file = need(model.addFile(title: "Errors by region, last 14 days", body: "One row per region, bucket and day.\n\n" + wideTable), "file it adds") {
                    model.showBlockControls = true
                    model.open(.file(file.id))
                }
            },
            // T-368: what the viewer draws: task keys, a highlight, H4 to H6, callouts, a note's card.
            Page(name: "modal-file-markdown", capture: .sheet) { model in
                let body = "Split into T-47 and T-48, ==never retry a 4xx==.\n\n#### Rules\n\nAt most 3 attempts.\n\n##### Fine print\n\nBase 100 ms.\n\n"
                    + "> [!warning] Before the release\n> Ship only after T-49 is green for 30 minutes.\n\n> [!tip]- Folded at first\n> Hidden.\n\n"
                    + "> [!question] Why per upload?\n> A push of 40 layers must not retry 120 times.\n\n![[Retry budget plan]]"
                if let file = need(model.addFile(title: "Markdown parts", body: body), "file it adds") { model.open(.file(file.id)) }
            },
            // T-490: a table and a diagram expanded over the note.
            Page(name: "modal-expanded-table", capture: .sheet) { model in
                if let file = need(model.files.first, "file") { model.open(.file(file.id)) }
                if case .table(let layout)? = ViewerBlock.prepare(Markdown.blocks(wideTable), style: .current).first {
                    model.expand(ExpandedBlock(heading: "Errors by region, last 14 days", content: .table(layout)))
                }
            },
            Page(name: "modal-expanded-diagram", capture: .sheet) { model in
                if let file = need(model.files.first, "file") { model.open(.file(file.id)) }
                model.expand(ExpandedBlock(heading: "The retry path", content: .diagram(
                    "graph LR\n  push[Upload part] -->|503| retry{Budget left?}\n  retry -->|yes| push\n  retry -->|no| fail[Return the error]")))
            },
            Page(name: "modal-artifact", capture: .sheet) { model in if let artifact = need(model.artifacts.first, "artifact") { model.open(.artifact(artifact.id)) } },
            Page(name: "modal-artifact-synthwave", capture: .sheet, theme: .synthwave) { model in if let artifact = need(model.artifacts.first, "artifact") { model.open(.artifact(artifact.id)) } },
            Page(name: "modal-pr", capture: .sheet) { $0.open(.github(pr)) },
            // A PR HQ hasn't read from GitHub yet (T-888): its window, its page, HQ asking.
            Page(name: "modal-pr-unfetched", capture: .sheet) { $0.open(.github("https://github.com/acme/registry/pull/9999")) },
            // Rename… (T-905): the name edited in place in the session's window.
            Page(name: "modal-session-rename", capture: .sheet) { model in if let idle = need(model.gridSessions.first(where: { $0.status.state == .idle }), "idle session") { model.beginRename(idle.id) } },
            // Find in the page (T-876): the bar under the header, every match marked, the one shown apart.
            Page(name: "modal-artifact-find", capture: .sheet) { model in
                guard let artifact = need(model.artifacts.first, "artifact") else { return }
                model.open(.artifact(artifact.id))
                await ready()
                await until(2.5) { model.pageFind?.web?.web.map { !$0.isLoading && $0.url != nil } == true }
                await find(model, "upload")
            },
            Page(name: "modal-review", capture: .sheet) { $0.open(.github("https://github.com/acme/static-cdn/pull/512")) },
            // Its push button and Link... in the text color, not the theme's accent.
            Page(name: "modal-review-synthwave", capture: .sheet, theme: .synthwave) { $0.open(.github("https://github.com/acme/static-cdn/pull/512")) },
            Page(name: "modal-start", capture: .sheet) { $0.beginStart(task: 13) },
            // Its pop-ups in the text color, not the theme's accent (T-1240).
            Page(name: "modal-start-synthwave", capture: .sheet, theme: .synthwave) { $0.beginStart(task: 13) },
            // At 150%: no bigger than the window, its fields scrolling under its header, its buttons whole (T-564).
            Page(name: "modal-start-zoom", capture: .sheet, zoom: 1.5) { $0.beginStart(task: 13) },
            Page(name: "modal-closed", capture: .sheet) { $0.open(.closedSessions) },
            // T-505: open when HQ quit, gone at launch: the offer at the top.
            Page(name: "modal-closed-reopen", capture: .sheet) { model in
                model.reopenOffer = ReopenOffer(ids: model.closedSessions.prefix(3).map(\.id), at: .now)
                model.open(.closedSessions)
            },
            // Teams and roles (T-408, T-415, T-411): the form from a team's lead, Roles, a role's text edited, a lead's window,
            // a team closed together.
            Page(name: "modal-start-child", capture: .sheet) { model in
                if let lead = need(seedTeam(model), "team") { model.beginStart(parent: lead) }
            },
            Page(name: "modal-start-history", capture: .sheet) { model in
                if let lead = need(seedTeam(model), "team"), let worker = need(model.team(of: lead).last?.session.id, "worker in the team") { model.beginStart(history: worker) }
            },
            Page(name: "modal-roles", capture: .sheet) { $0.openRoles("Leader") },
            // At the user's zoom, used by every seed session: its Used by wraps onto three lines (T-451).
            Page(name: "modal-roles-zoom", capture: .sheet, zoom: 1.15) { model in
                let names = ["T-201 Map region filter", "T-302 Retry loop", "T-304/305 Pooled buffers", "T-363 Token only to registry",
                             "T-310 Logs everywhere", "T-467 HQ v15"]
                for (var session, name) in zip(model.sessions.filter(\.isRunning), names) {
                    session.role = "Worker"
                    session.customName = name
                    model.put(session)
                }
                model.openRoles("Worker")
            },
            Page(name: "modal-roles-edit", capture: .sheet) { model in
                model.openRoles("Worker")
                model.beginRoleEdit(.text)
            },
            Page(name: "modal-session-team", capture: .sheet) { model in
                if let lead = need(seedTeam(model), "team") { model.open(.session(lead)) }
            },
            Page(name: "modal-closed-team", capture: .sheet) { model in
                if let lead = need(seedTeam(model), "team") {
                    for id in [lead] + model.team(of: lead).map(\.session.id) { close(model, id, at: .now) }
                }
                model.open(.closedSessions)
            },
            // T-770: an open leader heads its closed sessions, folded; a search shows the ones it found, open.
            Page(name: "modal-closed-lead", capture: .sheet) { model in
                closeTeamUnder(model)
                model.open(.closedSessions)
            },
            Page(name: "modal-closed-search", capture: .sheet) { model in
                if let found = need(closeTeamUnder(model), "team to close") { model.closedQuery = found }
                model.open(.closedSessions)
            },
            Page(name: "modal-closed-none", capture: .sheet) { model in
                model.closedQuery = "nothing like this"
                model.open(.closedSessions)
            },
            Page(name: "modal-back", capture: .sheet) { model in
                model.open(.task(13))
                model.open(.session("ef032aac-66d1-4b82-b6e1-03b8ee32dc93"), push: true)
            },
            Page(name: "quickopen", capture: .quickOpen) { model in
                AppDelegate.shared?.toggleQuickOpen()
                model.quickOpenQuery = "retry"
            },
            // Closed sessions in their own group, one selected: Resume on ⌘Return (T-966).
            Page(name: "quickopen-closed", capture: .quickOpen) { model in
                AppDelegate.shared?.toggleQuickOpen()
                model.quickOpenQuery = "cdn"
                // A new query puts the selection back on the first row once it shows.
                await ready()
                model.quickOpenIndex = QuickOpen.results(model, query: "cdn").indices.dropFirst().first {
                    QuickOpen.results(model, query: "cdn")[$0].kind == .closed
                } ?? 0
            },
            Page(name: "setup", capture: .sheet) { $0.showSetup = true },
        ]
    }

    /// Every page's start: the page reset, then the seed, its clock and what no page keeps.
    static func reset(_ model: AppModel) {
        TestReset.page(model, mainWindow)
        // Each page on the same seed: a page that empties Needs You leaves it full for the next ones.
        SeedData.fill(model, now: seeded)
        // Its times read against the seed's clock, however long the pass has run.
        model.tick(seeded)
        model.runtime.installedClaude = nil
        if SeedData.large { SeedData.fillLarge(model, now: seeded) }
        for leak in TestReset.leaks(model, mainWindow) { fail("the page before left \(leak)") }
        model.shownDescriptions = [44]
        GridProbes.shared.remove(prefix: "story-")
        // A page's selected task would dim the next pages' cards, and its keyboard would ring the next page's selection.
        TestRun.keyWindow = false
        if let root = mainWindow?.contentView { views(TaskOutlineView.self, in: root).first?.deselectAll(nil) }
        // A page's drag over the sessions ends.
        if let root = mainWindow?.contentView {
            views(SessionGrid.CardCollection.self, in: root).first?.draggingExited(nil)
            for team in views(TeamCardView.self, in: root) { team.draggingExited(nil) }
        }
    }

    /// The page scrolled to a share of its height.
    private static func scroll(to share: CGFloat) {
        guard let scroll = need(TestReset.pageScroll(mainWindow), "page scroll view"), let document = need(scroll.documentView, "page in its scroll view") else { return }
        let top = -scroll.contentView.contentInsets.top
        let y = top + max(0, (document.frame.height - scroll.contentView.bounds.height - top) * share)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// The page scrolled so a view's top sits `below` points under the window's content top.
    private static func scroll(toTopOf view: NSView, below: CGFloat) {
        guard let scroll = need(TestReset.pageScroll(mainWindow), "page scroll view"), let document = need(scroll.documentView, "page in its scroll view") else { return }
        let frame = view.convert(view.bounds, to: document)
        let top = -scroll.contentView.contentInsets.top
        let y = (document.isFlipped ? frame.minY : document.frame.height - frame.maxY) + top - below
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(max(top, y), document.frame.height - scroll.contentView.bounds.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// The same, for the window's first view of a type: the outline, the sessions' grid.
    private static func scroll<T: NSView>(toTopOf type: T.Type, below: CGFloat) { scroll(toTopOf: type) { _ in below } }

    /// The page scrolled so a task's row ends `above` points over the window's foot.
    private static func scroll(task id: Int, above: CGFloat) {
        guard let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first, let coordinator = outline.coordinator,
              let scroll = TestReset.pageScroll(mainWindow), let document = scroll.documentView else { return }
        let row = coordinator.row(of: id)
        guard need(row >= 0 ? row : nil, "row for T-\(id)") != nil else { return }
        let frame = outline.convert(outline.rect(ofRow: row), to: document)
        let bottom = document.isFlipped ? frame.maxY : document.frame.height - frame.minY
        let top = -scroll.contentView.contentInsets.top
        let y = bottom + above - scroll.contentView.bounds.height
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(max(top, y), document.frame.height - scroll.contentView.bounds.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private static func scroll<T: NSView>(toTopOf type: T.Type, below: (T) -> CGFloat) {
        guard let view = need(mainWindow?.contentView.flatMap({ views(type, in: $0).first }), "\(type) to scroll to") else { return }
        scroll(toTopOf: view, below: below(view))
    }

    /// The open sheet's page scrolled to its end.
    private static func scrollSheetToEnd() {
        guard let scroll = need(TestReset.pageScroll(mainWindow?.attachedSheet), "sheet scroll view"), let document = need(scroll.documentView, "sheet page in its scroll view") else { return }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(document.frame.height - scroll.contentView.bounds.height, 0)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Where the grid's cards end under its top, not the room it keeps for an open team.
    private static func cardsEnd(_ grid: NSView) -> CGFloat {
        grid.subviews.map { grid.isFlipped ? $0.frame.maxY : grid.bounds.height - $0.frame.minY }.max() ?? 0
    }

    /// The window's find bar shown with `query`, on its second match.
    private static func find(_ model: AppModel, _ query: String) async {
        guard let find = model.pageFind else { return fail("its window has no find bar") }
        find.query = query
        find.show()
        await until { find.index == 1 }
        find.next()
        await until { find.index == 2 }
    }

    /// A session ended and closed at `time`.
    private static func close(_ model: AppModel, _ id: String, at time: Date) {
        guard var item = need(model.session(id), "session \(id.prefix(8))") else { return }
        item.live.end(.now)
        item.pid = nil
        item.closedAt = time
        model.put(item)
    }

    /// The seed's biggest team: its top session.
    private static func seedTeam(_ model: AppModel) -> String? {
        model.gridRoots.max { model.team(of: $0.id).count < model.team(of: $1.id).count }.flatMap { model.team(of: $0.id).isEmpty ? nil : $0.id }
    }

    /// The seed's biggest team's sessions closed under its leader, still open, a minute apart: the name of the last one.
    @discardableResult
    private static func closeTeamUnder(_ model: AppModel) -> String? {
        guard let lead = need(seedTeam(model), "team") else { return nil }
        let team = model.team(of: lead).map(\.session.id)
        for (offset, id) in team.enumerated() { close(model, id, at: Date.now.addingTimeInterval(-60 * Double(offset + 1))) }
        return team.last.flatMap { model.session($0)?.name }
    }

    /// The seed's biggest team open, its card in view, and a session with no team to drag over the grid and its rows.
    private static func dragScene(_ model: AppModel, _ hovers: (SessionGrid.CardCollection, TeamCardView, [String], String) -> Void) async {
        model.openTeam = seedTeam(model)
        await ready()
        await until { mainWindow?.contentView.map { views(TeamCardView.self, in: $0).contains { $0.content?.open == true } } ?? false }
        guard let lead = model.openTeam, let root = mainWindow?.contentView, let grid = views(SessionGrid.CardCollection.self, in: root).first,
              let team = views(TeamCardView.self, in: root).first, case let rows = model.team(of: lead).map(\.session.id), rows.count > 2,
              let loose = model.gridRoots.last(where: { $0.isRunning && $0.id != lead && model.team(of: $0.id).isEmpty })?.id else {
            return fail("a drag page: no open team and loose session")
        }
        scroll(toTopOf: SessionGrid.GridView.self, below: Metric.skyHeight / 4)
        hovers(grid, team, rows, loose)
    }

    /// A dragged session held over a point of a view, as AppKit hands a drag to it.
    private static func hover(_ view: NSView, _ id: String, from source: NSView, at point: NSPoint) {
        let drag = FakeDrag(session: id, source: source, at: view.convert(point, to: nil))
        _ = (view as NSDraggingDestination).draggingEntered?(drag)
        _ = (view as NSDraggingDestination).draggingUpdated?(drag)
    }

    /// A selected outline row, to see its fill.
    private static func select(task id: Int) {
        guard let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first,
              let coordinator = outline.coordinator else { return }
        let row = coordinator.row(of: id)
        if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false) }
    }

    static func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }
}
