import AppKit
import HQKit
import IOKit.pwr_mgt
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Screenshot mode for agents and review.
///   APP_STORE=/tmp/HQ-test.store APP_SEED=1 APP_SNAPSHOT=/tmp/HQ-shots HQ
/// writes <page>-<width>-<mode>.png for every page at 1504 and 756 pt wide (the two
/// half screens), settings-<tab>-<mode>.png, and a -layout.json next to each, then quits.
/// APP_SNAPSHOT_PAGES=sessions,tasks limits the pages; add "settings" for Settings.
/// APP_KIT_GALLERY=1 captures gallery-<mode>.png instead.
enum Snapshot {
    /// Pages are being captured: the clock stays on the seed's.
    static private(set) var running = false
    /// The two half-screen sizes HQ is designed for (DESIGN.md §3).
    static let sizes: [CGSize] = [CGSize(width: 1504, height: 1662), CGSize(width: 756, height: 950)] // grid: ok real half-screen sizes
        .filter { size in widths.map { $0.contains(Int(size.width)) } ?? true } + (widths ?? []).filter { $0 != 1504 && $0 != 756 }.map { CGSize(width: $0, height: 950) } // grid: ok the 756 snapshot's height
    /// APP_SNAPSHOT_WIDTHS=1200,756: other widths, such as the user's own half screen.
    private static var widths: [Int]? {
        ProcessInfo.processInfo.environment["APP_SNAPSHOT_WIDTHS"].map { $0.split(separator: ",").compactMap { Int($0) } }
    }

    struct Page {
        enum Capture { case window, sheet, quickOpen, popover }
        let name: String
        var capture = Capture.window
        let configure: (AppModel) async -> Void
    }

    /// The seed's clock, the same for every page of a run.
    private static let seeded = Date.now

    /// A 14-day error table, 84 rows of ten columns, one note long enough to wrap: an expanded table's page (T-490).
    static let wideTable: String = {
        let regions = ["us-east-1", "eu-west-1", "ap-south-1"], buckets = ["blobs-01", "blobs-02"]
        var lines = ["| Region | Bucket | Day | Requests | 5xx | 503 on complete | Retries | Retry share | p95 complete | Notes |",
                     "|---|---|---|--:|--:|--:|--:|--:|--:|---|"]
        for day in 1...14 {
            for (index, (region, bucket)) in regions.flatMap({ region in buckets.map { (region, $0) } }).enumerated() {
                let requests = 12_000 + (day * 431 + index * 977) % 9_000
                let errors = 8 + (day * 7 + index * 13) % 40
                let note = day == 9 && index == 2 ? "Complete timed out behind a slow S3 shard; the budget held and the client saw one 503" : ""
                lines.append("| \(region) | \(bucket) | Nov \(day) | \(requests.formatted()) | \(errors) | \(errors / 3) | \(errors / 2) | "
                             + "\(String(format: "%.2f", Double(errors / 2) / Double(requests) * 100))% | \(900 + errors * 9) ms | \(note) |")
            }
        }
        return lines.joined(separator: "\n")
    }()

    static func pages(_ model: AppModel) -> [Page] {
        func copySlackLink() {
            SlackClipboard.testText = SlackService.fixtureLink
            SlackClipboard.testChange += 1
        }
        func reset(_ model: AppModel) {
            model.closeModal()
            model.showBlockControls = false
            // Each page on the same seed: a page that empties Needs You leaves it full for the next ones.
            SeedData.fill(model, now: seeded)
            // Its times read against the seed's clock, however long the pass has run.
            model.tick(seeded)
            model.installedClaude = nil
            model.reopenOffer = nil
            if SeedData.large { SeedData.fillLarge(model, now: seeded) }
            model.zoom = 1
            model.search = ""
            model.problem = nil
            model.projectFilter = .all
            model.projectsOpen = false
            model.showSetup = false
            model.showBacklog = false
            model.showDone = false
            model.wideNotes = false
            model.taskSearch = ""
            model.archiveQuery = ""
            model.closedQuery = ""
            model.archiveShown = nil
            model.archiveSelection = nil
            model.folded = []
            model.fold = [:]
            GridProbes.shared.remove(prefix: "story-")
            model.prFilter = .active
            model.pinnedOnly = false
            model.expandedCards = []
            model.openStacks = []
            model.editingDescription = nil
            model.shownDescriptions = [44]
            (mainWindow?.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            mainWindow?.makeFirstResponder(nil)
            // A page's selected task would dim the next pages' cards.
            if let root = mainWindow?.contentView { views(TaskOutlineView.self, in: root).first?.deselectAll(nil) }
            // A page's drag over the sessions ends.
            if let root = mainWindow?.contentView {
                views(SessionGrid.CardCollection.self, in: root).first?.draggingExited(nil)
                for team in views(TeamCardView.self, in: root) { team.draggingExited(nil) }
            }
            // A selected session keeps its team open, and the toolbar marks the selected section: nothing selected, as a click on nothing.
            model.selectSection(nil)
            model.parkedItems = [:]
            model.openTeam = nil
            model.prompts = []
            model.answerNotes = [:]
            model.unheld = [:]
            scroll(to: 0)
        }
        /// A prompt HQ holds for a seed session, as `hq hook --answer` makes one (T-976).
        func hold(_ model: AppModel, _ session: String, _ tool: String, _ input: [String: Any], suggestions: [[String: Any]]? = nil) {
            var event: [String: Any] = ["hook_event_name": "PermissionRequest", "session_id": session, "cwd": "/tmp", "tool_name": tool, "tool_input": input]
            if let suggestions { event["permission_suggestions"] = suggestions }
            guard let data = try? JSONSerialization.data(withJSONObject: event), let prompt = PendingPrompt(event: data) else { return }
            model.prompts = [prompt]
            model.open(.session(session))
        }
        let flow = "```mermaid\ngraph LR\n  part[Upload part] -->|503| budget{Budget left?}\n  budget -->|yes| part\n  budget -->|no| fail[Return the error]\n```"
        let pr = "https://github.com/acme/registry/pull/418"
        return [
            Page(name: "cockpit") { reset($0) },
            // A review dismissed, under All: "Dismissed" in its own group, no orange (T-693, T-1039), each fold saying Hide;
            // the image-sync stack open and the drafts shown (T-961).
            Page(name: "cockpit-dismissed") { model in
                reset(model)
                model.prFilter = .all
                model.openStacks = ["https://github.com/acme/image-sync/pull/80"]
                model.expandedCards = [.drafts, .dismissed]
                if let review = model.reviewRequests.first(where: model.waitsForReview) { model.dismissReview(review.url) }
            },
            // The Projects filter on (T-863): Registry and CDN hidden, the count shown beside the glyph, on its own glass (T-927).
            Page(name: "cockpit-projects") { model in
                reset(model)
                model.projectFilter = .hiding([AppModel.projectKey("Registry"), AppModel.projectKey("CDN")])
            },
            // One project shown: its name beside the glyph (T-927).
            Page(name: "cockpit-project-one") { model in
                reset(model)
                model.projectFilter = .only([AppModel.projectKey("HQ")])
            },
            // The Projects popover (T-910): Registry and CDN unchecked, what waits there on their lines.
            Page(name: "cockpit-projects-open", capture: .popover) { model in
                reset(model)
                model.projectFilter = .hiding([AppModel.projectKey("Registry"), AppModel.projectKey("CDN")])
                model.projectsOpen = true
            },
            // The Reminders popover past its height: the list scrolls, its bar at the popover's right edge (T-917).
            Page(name: "cockpit-reminders-open", capture: .popover) { model in
                reset(model)
                for n in 1...8 {
                    model.notices.append(Notice(kind: .reminder, level: .update, text: "Follow up on part \(n) of the rollout", links: n.isMultiple(of: 3) ? ["task:13"] : [],
                                                at: seeded, dueAt: seeded.addingTimeInterval(Double(n) * 86_400)))
                }
                model.remindersShown = true
            },
            // A reminder edited in its row's place: its words in a field, its time the one button (T-918).
            Page(name: "cockpit-reminder-edit", capture: .popover) { model in
                reset(model)
                model.reminderEditing = model.upcomingReminders.first { !$0.links.isEmpty }?.id
                model.remindersShown = true
            },
            // Files open past twenty rows: they scroll inside the card, scrolled a little so both edges fade (T-527).
            Page(name: "cockpit-files-open") { model in
                reset(model)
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
            Page(name: "cockpit-zoom") { model in
                reset(model)
                model.zoom = 1.3
            },
            // Tasks with the Backlog toggle on: backlog tasks where they sit, flat, the dashed glyph (T-471).
            Page(name: "cockpit-backlog") { model in
                reset(model)
                model.showBacklog = true
                await ready()
                scrollToBottom()
                select(task: 36)
            },
            // Tasks with the Done toggle on: done tasks where they sit.
            Page(name: "cockpit-done") { model in
                reset(model)
                model.showDone = true
                await ready()
                scrollToBottom()
            },
            // A selected task with every kind of link, one a Slack message too long for a line (T-377, T-429).
            Page(name: "cockpit-links") { model in
                reset(model)
                SeedData.linkEveryKind(model)
                await ready()
                if let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first {
                    scroll(toTopOf: outline, below: Metric.skyHeight / 4)
                }
                select(task: 13)
            },
            Page(name: "cockpit-description-edit") { model in
                reset(model)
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
            Page(name: "cockpit-folded") { model in
                reset(model)
                model.folded = [.pullRequests, .files]
            },
            Page(name: "cockpit-nested") { model in
                // A block inside a story, with a block of its own: every tray's edges (T-445).
                reset(model)
                if let inner = model.addSubtask(to: 51, title: "Token exchange in the init container") {
                    _ = model.addSubtask(to: inner.id, title: "Read the token from the projected volume")
                    _ = model.addSubtask(to: inner.id, title: "Refresh it before it expires")
                }
                _ = model.addSubtask(to: 51, title: "Retry while the identity isn't ready")
                await ready()
                if let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first {
                    scroll(toTopOf: outline, below: Metric.skyHeight / 4)
                }
            },
            // Stories open on one line, one folded with its progress under its line; their paddings in the layout probe (T-962).
            Page(name: "cockpit-stories") { model in
                reset(model)
                model.setFold(22, .hidden)
                await ready()
                if let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first {
                    scroll(toTopOf: outline, below: Metric.skyHeight / 4)
                }
            },
            // Sessions' header pinned under the toolbar, its cards passing under it (T-542).
            Page(name: "cockpit-pinned") { model in
                reset(model)
                await ready()
                if let root = mainWindow?.contentView, let grid = views(SessionGrid.GridView.self, in: root).first { scroll(toTopOf: grid, below: -Metric.card / 2) }
            },
            // Pull Requests' header just pinned: Sessions' header, pushed above the line, shows nowhere under the toolbar (T-980).
            Page(name: "cockpit-pinned-prs") { model in
                reset(model)
                await ready()
                if let root = mainWindow?.contentView, let grid = views(SessionGrid.GridView.self, in: root).first {
                    // Its cards, not the room it keeps for an open team.
                    let cards = grid.subviews.map { grid.isFlipped ? $0.frame.maxY : grid.bounds.height - $0.frame.minY }.max() ?? 0
                    scroll(toTopOf: grid, below: -(cards + Space.xxl + Space.xs + Space.sm))
                }
                await ready()
            },
            // Pull Requests' header half way up, pushing Sessions' away: its band whole over the cards gone under it (T-980).
            Page(name: "cockpit-handoff-prs") { model in
                reset(model)
                await ready()
                if let root = mainWindow?.contentView, let grid = views(SessionGrid.GridView.self, in: root).first {
                    let cards = grid.subviews.map { grid.isFlipped ? $0.frame.maxY : grid.bounds.height - $0.frame.minY }.max() ?? 0
                    scroll(toTopOf: grid, below: -(cards + Space.xxl + Space.xs) + Metric.sectionBar / 2)
                }
                await ready()
            },
            // Files' header pinned: the seed's biggest team, open before the scroll, folded (T-542).
            Page(name: "cockpit-pinned-files") { model in
                reset(model)
                model.openTeam = seedTeam(model)
                await ready()
                if let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first { scroll(toTopOf: outline, below: Metric.skyHeight / 3) }
                await ready()
                if model.openTeam != nil { fail("an open team stays open under Files' pinned header") }
            },
            // Tasks' header arriving: Files' header leaves before it, its foot on the arriving one's top (T-542).
            Page(name: "cockpit-pinned-handoff") { model in
                reset(model)
                await ready()
                if let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first { scroll(toTopOf: outline, below: Metric.sectionBar / 2) }
            },
            // At the user's zoom: Tasks' header pinned over its cards (T-542).
            Page(name: "cockpit-pinned-zoom") { model in
                reset(model)
                model.zoom = 1.15
                await ready()
                if let root = mainWindow?.contentView, let outline = views(TaskOutlineView.self, in: root).first { scroll(toTopOf: outline, below: -Metric.skyHeight / 2) }
            },
            Page(name: "cockpit-search") { model in
                reset(model)
                model.search = "cdn"
            },
            Page(name: "cockpit-banner") { model in
                reset(model)
                model.problem = .ghosttyAccess
            },
            Page(name: "cockpit-empty") { model in
                reset(model)
                model.search = "zzzz"
            },
            // Every section with nothing in it (T-902): its header's line alone, with the link that helps.
            Page(name: "cockpit-nothing") { model in
                reset(model)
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
                reset(model)
                model.openTeam = seedTeam(model)
                if let lead = model.openTeam, let row = model.team(of: lead).first {
                    model.selectSection(.sessions)
                    model.selectedSession = row.session.id
                }
                await ready()
                if let root = mainWindow?.contentView, let grid = views(SessionGrid.GridView.self, in: root).first { scroll(toTopOf: grid, below: Metric.skyHeight / 4) }
            },
            // Two drags at once, through AppKit's own drop path, to see both: a session over the second card (its ring) and
            // over the top of the open team's third row (the line among its rows).
            Page(name: "cockpit-drop") { model in
                reset(model)
                await dragScene(model) { grid, team, rows, loose in
                    if let row = team.rowFrame(rows[2]) { hover(team, loose, from: grid, at: NSPoint(x: row.midX, y: row.minY + 2)) }
                    if let card = grid.item(at: IndexPath(item: 1, section: 0))?.view.frame { hover(grid, loose, from: grid, at: NSPoint(x: card.midX, y: card.midY)) }
                }
            },
            // At the user's zoom: its first row's ring, and the line where it lands before the first card, past the grid's edge.
            Page(name: "cockpit-drop-team") { model in
                reset(model)
                model.zoom = 1.15
                await dragScene(model) { grid, team, rows, loose in
                    if let row = team.rowFrame(rows[0]) { hover(team, loose, from: grid, at: NSPoint(x: row.midX, y: row.midY)) }
                    if let card = grid.item(at: IndexPath(item: 0, section: 0))?.view.frame {
                        let twoColumns = SessionGrid.columns(for: grid.frame.width) > 1
                        hover(grid, loose, from: grid, at: twoColumns ? NSPoint(x: card.minX + 4, y: card.midY) : NSPoint(x: card.midX, y: card.minY + 3))
                    }
                }
            },
            Page(name: "modal-task", capture: .sheet) { reset($0); $0.open(.task(13)) },
            // At the user's zoom: no wider than a 756 pt window (T-544).
            Page(name: "modal-task-zoom", capture: .sheet) { model in
                reset(model)
                model.zoom = 1.15
                model.open(.task(13))
            },
            // What blocks it (T-760): a long reason, several blocking tasks, one of them done.
            Page(name: "modal-task-blocked", capture: .sheet) { model in
                reset(model)
                model.block(13, reason: "Waiting on the storage team's answer about the multipart complete retries, and on the canary in eu-west "
                            + "staying green for a full day before the budget goes to every region")
                for other in [16, 22, 7, 33] { model.addLink(13, .blockedBy, other) }
                if let done = model.tasks.first(where: { $0.status == .done && $0.parent == nil }) { model.addLink(13, .blockedBy, done.id) }
                model.open(.task(13))
            },
            // Its relations, then its subtasks as the list's cards (2026-11-10).
            Page(name: "modal-task-subtasks", capture: .sheet) { model in
                reset(model)
                model.open(.task(16))
                await ready()
                guard let sheet = mainWindow?.attachedSheet?.contentView,
                      let scroll = views(NSScrollView.self, in: sheet).max(by: { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }),
                      let document = scroll.documentView else { return }
                scroll.contentView.scroll(to: NSPoint(x: 0, y: max(document.frame.height - scroll.contentView.bounds.height, 0)))
                scroll.reflectScrolledClipView(scroll.contentView)
            },
            // Its links at the window's end: a long Slack message cut at the end, a web address in the middle (T-429).
            Page(name: "modal-task-links", capture: .sheet) { model in
                reset(model)
                SeedData.linkEveryKind(model)
                model.open(.task(13))
                await ready()
                guard let sheet = mainWindow?.attachedSheet?.contentView,
                      let scroll = views(NSScrollView.self, in: sheet).max(by: { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }),
                      let document = scroll.documentView else { return }
                scroll.contentView.scroll(to: NSPoint(x: 0, y: max(document.frame.height - scroll.contentView.bounds.height, 0)))
                scroll.reflectScrolledClipView(scroll.contentView)
            },
            Page(name: "modal-task-edit", capture: .sheet) { model in
                reset(model)
                model.open(.task(13))
                model.editDescription(13)
            },
            // The Archive (T-471): its stories by when they went, a search that finds tasks under a story, nothing archived,
            // and an archived task's window.
            Page(name: "modal-archive", capture: .sheet) { model in
                reset(model)
                model.archiveShown = SeedData.archive(now: model.now)
                model.open(.archive)
            },
            Page(name: "modal-archive-search", capture: .sheet) { model in
                reset(model)
                model.archiveShown = SeedData.archive(now: model.now)
                model.archiveQuery = "drag"
                model.open(.archive)
            },
            Page(name: "modal-archive-empty", capture: .sheet) { model in
                reset(model)
                model.archiveShown = .empty
                model.open(.archive)
            },
            Page(name: "modal-archived-task", capture: .sheet) { model in
                reset(model)
                model.archiveShown = SeedData.archive(now: model.now)
                model.open(.archive)
                model.open(.archivedTask(301), push: true)
            },
            Page(name: "modal-reminder", capture: .sheet) { model in
                reset(model)
                SlackClipboard.testText = nil
                SlackClipboard.testChange += 1
                model.beginReminder()
            },
            Page(name: "modal-new-task", capture: .sheet) { model in
                reset(model)
                SlackClipboard.testText = nil
                SlackClipboard.testChange += 1
                model.beginTask(.todo)
            },
            Page(name: "modal-new-file", capture: .sheet) { reset($0); $0.beginNewFile() },
            Page(name: "modal-import-artifact", capture: .sheet) { reset($0); $0.beginImport() },
            // A Slack link copied before New Reminder… and New Task… (T-313).
            Page(name: "modal-reminder-slack", capture: .sheet) { model in
                reset(model)
                copySlackLink()
                model.beginReminder()
            },
            // Remind Me… on a task (T-343): linked, named after it; the copied Slack link stays out.
            Page(name: "modal-remind-task", capture: .sheet) { model in
                reset(model)
                copySlackLink()
                model.beginReminder(about: .task(13))
            },
            Page(name: "modal-new-task-slack", capture: .sheet) { model in
                reset(model)
                copySlackLink()
                model.beginTask(.todo)
            },
            Page(name: "modal-caught-up", capture: .sheet) { model in
                reset(model)
                model.sessions = model.sessions.filter { !$0.status.needsYou }
                model.notices = model.notices.filter { $0.dueAt != nil }
                model.beginReminder()
            },
            // A pinged session's window: its ping on top, in full, with what it links (T-893).
            Page(name: "modal-session-ping", capture: .sheet) { model in reset(model); if let pinged = model.sessions.first(where: { $0.ping != nil }) { model.open(.session(pinged.id)) } },
            Page(name: "modal-session-question", capture: .sheet) { reset($0); $0.open(.session("250a8563-5c74-4592-a463-b41398dc5b55")) },
            Page(name: "modal-session-plan", capture: .sheet) { reset($0); $0.open(.session("83b6ab7a-8155-40ac-b149-16e2b8313b81")) },
            // The answer forms (T-976): a question with tabs, a diagram and previews; a multi-select one; a plan; a permission.
            Page(name: "modal-answer-question", capture: .sheet) { model in
                reset(model)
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
                reset(model)
                hold(model, "250a8563-5c74-4592-a463-b41398dc5b55", "AskUserQuestion", ["questions": [
                    ["question": "Which checks should run before a release?", "header": "Checks", "multiSelect": true, "options": [
                        ["label": "Unit tests", "description": "HQKit's, in seconds."],
                        ["label": "UI test", "description": "Real clicks into a test copy, about a minute."],
                        ["label": "Perf budgets", "description": "Launch and scroll times on a copy of the store."]]],
                    ["question": "Who reviews?", "header": "Reviewer", "multiSelect": false, "options": [
                        ["label": "Me", "description": ""], ["label": "Nobody", "description": ""]]]]])
            },
            Page(name: "modal-answer-plan", capture: .sheet) { model in
                reset(model)
                hold(model, "83b6ab7a-8155-40ac-b149-16e2b8313b81", "ExitPlanMode", ["plan":
                    "# Chunk cache eviction\n\nEvict by size, oldest first, once the cache passes its budget.\n\n\(flow)\n\n## Steps\n\n1. Measure the cache's size on each write.\n2. Evict the oldest chunks past **2 GB**.\n3. Log each eviction with its chunk and age.\n\n| Step | Files | Risk |\n|:--|:--|:--|\n| Measure | `cache.rs` | low |\n| Evict | `cache.rs`, `lru.rs` | medium |"])
            },
            // A permission HQ doesn't hold (T-985): its description, why, and Focus.
            Page(name: "modal-unheld-permission", capture: .sheet) { model in
                reset(model)
                let id = "5eed0000-0000-4000-8000-00000000000b"
                if var item = model.session(id) {
                    item.toolDetail = "Restart the staging API to pick up the new retry budget"
                    model.put(item)
                }
                model.unheld[id] = .oldHook
                model.open(.session(id))
            },
            Page(name: "modal-unheld-question", capture: .sheet) { model in
                reset(model)
                let id = "250a8563-5c74-4592-a463-b41398dc5b55"
                if var item = model.session(id) {
                    item.questionCount = 3
                    model.put(item)
                }
                model.unheld[id] = .oldHook
                model.open(.session(id))
            },
            Page(name: "modal-answer-permission", capture: .sheet) { model in
                reset(model)
                hold(model, "5eed0000-0000-4000-8000-00000000000b", "Bash",
                     ["command": "kubectl rollout restart deploy/registry-api -n registry-staging", "description": "Restart the staging API to pick up the new retry budget"],
                     suggestions: [["type": "addRules", "rules": [["toolName": "Bash", "ruleContent": "kubectl rollout restart:*"]], "behavior": "allow", "destination": "localSettings"]])
            },
            Page(name: "modal-file", capture: .sheet) { model in reset(model); if let file = model.files.first { model.open(.file(file.id)) } },
            Page(name: "modal-file-edit", capture: .sheet) { model in
                reset(model)
                if let file = model.files.first { model.open(.file(file.id)); model.beginFileEdit(file.id) }
            },
            // Find in a note (T-922): every match marked in its text, a table cell and code, the one shown apart.
            Page(name: "modal-file-find", capture: .sheet) { model in
                reset(model)
                let body = "Each upload part gets at most 3 attempts, then the retry budget says no.\n\n"
                    + "| Error | Retry |\n|---|---|\n| 503 | retry with jitter |\n| 404 | never |\n\n```\nlet retry = Budget(attempts: 3)\n```\n\n- Retry only idempotent calls\n"
                guard let file = model.addFile(title: "Retry budget", body: body) else { return }
                model.open(.file(file.id))
                await ready()
                model.pageFind?.query = "retry"
                model.pageFind?.show()
                try? await Task.sleep(for: .milliseconds(200))
                model.pageFind?.next()
                try? await Task.sleep(for: .milliseconds(300))
            },
            Page(name: "modal-file-full", capture: .sheet) { model in reset(model); model.wideNotes = true; model.showBlockControls = true; if let file = model.files.first { model.open(.file(file.id)) } },
            // T-490: a wide table in place, cut and fading, Expand in its corner as under the pointer.
            Page(name: "modal-file-wide", capture: .sheet) { model in
                reset(model)
                if let file = model.addFile(title: "Errors by region, last 14 days", body: "One row per region, bucket and day.\n\n" + wideTable) {
                    model.showBlockControls = true
                    model.open(.file(file.id))
                }
            },
            // T-368: what the viewer draws: task keys, a highlight, H4 to H6, callouts, a note's card.
            Page(name: "modal-file-markdown", capture: .sheet) { model in
                reset(model)
                let body = "Split into T-47 and T-48, ==never retry a 4xx==.\n\n#### Rules\n\nAt most 3 attempts.\n\n##### Fine print\n\nBase 100 ms.\n\n"
                    + "> [!warning] Before the release\n> Ship only after T-49 is green for 30 minutes.\n\n> [!tip]- Folded at first\n> Hidden.\n\n"
                    + "> [!question] Why per upload?\n> A push of 40 layers must not retry 120 times.\n\n![[Retry budget plan]]"
                if let file = model.addFile(title: "Markdown parts", body: body) { model.open(.file(file.id)) }
            },
            // T-490: a table and a diagram expanded over the note.
            Page(name: "modal-expanded-table", capture: .sheet) { model in
                reset(model)
                if let file = model.files.first { model.open(.file(file.id)) }
                if case .table(let layout)? = ViewerBlock.prepare(Markdown.blocks(wideTable), style: .current).first {
                    model.expand(ExpandedBlock(heading: "Errors by region, last 14 days", content: .table(layout)))
                }
            },
            Page(name: "modal-expanded-diagram", capture: .sheet) { model in
                reset(model)
                if let file = model.files.first { model.open(.file(file.id)) }
                model.expand(ExpandedBlock(heading: "The retry path", content: .diagram(
                    "graph LR\n  push[Upload part] -->|503| retry{Budget left?}\n  retry -->|yes| push\n  retry -->|no| fail[Return the error]")))
            },
            Page(name: "modal-artifact", capture: .sheet) { model in reset(model); if let artifact = model.artifacts.first { model.open(.artifact(artifact.id)) } },
            Page(name: "modal-pr", capture: .sheet) { reset($0); $0.open(.github(pr)) },
            // A PR HQ hasn't read from GitHub yet (T-888): its window, its page, HQ asking.
            Page(name: "modal-pr-unfetched", capture: .sheet) { reset($0); $0.open(.github("https://github.com/acme/registry/pull/9999")) },
            // Rename… (T-905): the name edited in place in the session's window.
            Page(name: "modal-session-rename", capture: .sheet) { model in reset(model); if let idle = model.gridSessions.first(where: { $0.status.state == .idle }) { model.beginRename(idle.id) } },
            // Find in the page (T-876): the bar under the header, every match marked, the one shown apart.
            Page(name: "modal-artifact-find", capture: .sheet) { model in
                reset(model)
                guard let artifact = model.artifacts.first else { return }
                model.open(.artifact(artifact.id))
                await ready()
                for _ in 0..<50 where model.pageFind?.web?.web.map({ $0.isLoading || $0.url == nil }) ?? true { try? await Task.sleep(for: .milliseconds(50)) }
                model.pageFind?.query = "upload"
                model.pageFind?.show()
                try? await Task.sleep(for: .milliseconds(300))
                model.pageFind?.next()
                try? await Task.sleep(for: .milliseconds(300))
            },
            Page(name: "modal-review", capture: .sheet) { reset($0); $0.open(.github("https://github.com/acme/static-cdn/pull/512")) },
            Page(name: "modal-start", capture: .sheet) { reset($0); $0.beginStart(task: 13) },
            // At 150%: no bigger than the window, its fields scrolling under its header, its buttons whole (T-564).
            Page(name: "modal-start-zoom", capture: .sheet) { model in
                reset(model)
                model.zoom = 1.5
                model.beginStart(task: 13)
            },
            Page(name: "modal-closed", capture: .sheet) { reset($0); $0.open(.closedSessions) },
            // T-505: open when HQ quit, gone at launch: the offer at the top.
            Page(name: "modal-closed-reopen", capture: .sheet) { model in
                reset(model)
                model.reopenOffer = ReopenOffer(ids: model.closedSessions.prefix(3).map(\.id), at: .now)
                model.open(.closedSessions)
            },
            // Teams and roles (T-408, T-415, T-411): the form from a team's lead, Roles, a role's text edited, a lead's window,
            // a team closed together.
            Page(name: "modal-start-child", capture: .sheet) { model in
                reset(model)
                if let lead = seedTeam(model) { model.beginStart(parent: lead) }
            },
            Page(name: "modal-start-history", capture: .sheet) { model in
                reset(model)
                if let lead = seedTeam(model), let worker = model.team(of: lead).last?.session.id { model.beginStart(history: worker) }
            },
            Page(name: "modal-roles", capture: .sheet) { reset($0); $0.openRoles("Leader") },
            // At the user's zoom, used by every seed session: its Used by wraps onto three lines (T-451).
            Page(name: "modal-roles-zoom", capture: .sheet) { model in
                reset(model)
                model.zoom = 1.15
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
                reset(model)
                model.openRoles("Worker")
                model.beginRoleEdit(.text)
            },
            Page(name: "modal-session-team", capture: .sheet) { model in
                reset(model)
                if let lead = seedTeam(model) { model.open(.session(lead)) }
            },
            Page(name: "modal-closed-team", capture: .sheet) { model in
                reset(model)
                if let lead = seedTeam(model) {
                    for id in [lead] + model.team(of: lead).map(\.session.id) {
                        guard var item = model.session(id) else { continue }
                        var live = item.live
                        live.end(.now)
                        item.live = live
                        item.pid = nil
                        item.closedAt = .now
                        model.put(item)
                    }
                }
                model.open(.closedSessions)
            },
            // T-770: an open leader heads its closed sessions, folded; a search shows the ones it found, open.
            Page(name: "modal-closed-lead", capture: .sheet) { model in
                reset(model)
                closeTeamUnder(model)
                model.open(.closedSessions)
            },
            Page(name: "modal-closed-search", capture: .sheet) { model in
                reset(model)
                if let found = closeTeamUnder(model) { model.closedQuery = found }
                model.open(.closedSessions)
            },
            Page(name: "modal-back", capture: .sheet) { model in
                reset(model)
                model.open(.task(13))
                model.open(.session("ef032aac-66d1-4b82-b6e1-03b8ee32dc93"), push: true)
            },
            Page(name: "quickopen", capture: .quickOpen) { model in
                reset(model)
                AppDelegate.shared?.toggleQuickOpen()
                model.quickOpenQuery = "retry"
            },
            // Closed sessions in their own group, one selected: Resume on ⌘Return (T-966).
            Page(name: "quickopen-closed", capture: .quickOpen) { model in
                reset(model)
                AppDelegate.shared?.toggleQuickOpen()
                model.quickOpenQuery = "cdn"
                // A new query puts the selection back on the first row once it shows.
                await ready()
                model.quickOpenIndex = QuickOpen.results(model, query: "cdn").indices.dropFirst().first {
                    QuickOpen.results(model, query: "cdn")[$0].kind == .closed
                } ?? 0
            },
            Page(name: "setup", capture: .sheet) { reset($0); $0.showSetup = true },
        ]
    }

    /// The page's scroll view, scrolled to a share of its height.
    /// The page scrolled `points` further down (up when negative).
    private static func scroll(by points: CGFloat) {
        guard let root = mainWindow?.contentView,
              let scroll = views(NSScrollView.self, in: root).max(by: { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }) else { return }
        let origin = scroll.contentView.bounds.origin
        scroll.contentView.scroll(to: NSPoint(x: origin.x, y: origin.y + points))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private static func scroll(to share: CGFloat) {
        guard let root = mainWindow?.contentView,
              let scroll = views(NSScrollView.self, in: root).max(by: { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }),
              let document = scroll.documentView else { return }
        let top = -scroll.contentView.contentInsets.top
        let y = top + max(0, (document.frame.height - scroll.contentView.bounds.height - top) * share)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private static func scrollToBottom() { scroll(to: 1) }

    /// The page scrolled so a view's top sits `below` points under the window's content top.
    private static func scroll(toTopOf view: NSView, below: CGFloat) {
        guard let root = mainWindow?.contentView,
              let scroll = views(NSScrollView.self, in: root).max(by: { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }),
              let document = scroll.documentView else { return }
        let frame = view.convert(view.bounds, to: document)
        let top = -scroll.contentView.contentInsets.top
        let y = (document.isFlipped ? frame.minY : document.frame.height - frame.maxY) + top - below
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(max(top, y), document.frame.height - scroll.contentView.bounds.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// The seed's biggest team: its top session.
    private static func seedTeam(_ model: AppModel) -> String? {
        model.gridRoots.max { model.team(of: $0.id).count < model.team(of: $1.id).count }.flatMap { model.team(of: $0.id).isEmpty ? nil : $0.id }
    }

    /// The seed's biggest team's sessions closed under its leader, still open, a minute apart: the name of the last one.
    @discardableResult
    private static func closeTeamUnder(_ model: AppModel) -> String? {
        guard let lead = seedTeam(model) else { return nil }
        let team = model.team(of: lead).map(\.session.id)
        for (offset, id) in team.enumerated() {
            guard var item = model.session(id) else { continue }
            var live = item.live
            live.end(.now)
            item.live = live
            item.pid = nil
            item.closedAt = Date.now.addingTimeInterval(-60 * Double(offset + 1))
            model.put(item)
        }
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
        if let page = views(SessionGrid.GridView.self, in: root).first { scroll(toTopOf: page, below: Metric.skyHeight / 4) }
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
        let row = outline.row(forItem: coordinator.node(.task(id)))
        if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false) }
    }

    private static func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Each line reaches the log at once: the watchdog judges a pass by it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        // APP_SNAPSHOT_PART=2/3: every third page from the second, for passes side by side.
        let part: [Int] = (env["APP_SNAPSHOT_PART"] ?? "1/1").split(separator: "/").compactMap { Int($0) }
        let (first, every) = part.count == 2 && part[1] > 0 ? (part[0] - 1, part[1]) : (0, 1)
        running = true
        Task {
            // A sleeping display gives a capture nothing.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            keepScreenAwake("Snapshots")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            await until(5) { mainWindow != nil }
            await ready()
            guard let main = mainWindow else {
                print("SNAPSHOT no window")
                NSApp.terminate(nil)
                return
            }

            if KitGallery.enabled {
                resize(main, to: CGSize(width: 1504, height: 1662)) // grid: ok real half-screen size
                let name = ["faces", "animals", "props"].contains(KitGallery.mode ?? "") ? KitGallery.mode ?? "gallery" : "gallery"
                for mode in ["light", "dark"] {
                    appearance(mode)
                    await ready()
                    await holdRepeating()
                    await capture(main, to: "\(dir)/\(name)-\(mode).png")
                }
                await finish(dir)
                return
            }

            let modes = env["APP_SNAPSHOT_MODES"].map { $0.split(separator: ",").map(String.init) } ?? ["light", "dark"]
            for size in sizes {
                resize(main, to: size)
                for mode in modes {
                    appearance(mode)
                    for (index, page) in pages(model).enumerated() where index % every == first && only?.contains(page.name) ?? true {
                        // A page that showed the sidebar in a narrow window grew it: back to this size.
                        if main.frame.width != size.width { resize(main, to: size) }
                        // A page that zoomed made the page and its search field again: back to 1, settled before the next page's state.
                        if model.zoom != 1 { model.zoom = 1; await ready() }
                        let gone = goneShown
                        let path = "\(dir)/\(page.name)-\(Int(size.width))-\(mode).png"
                        making = path
                        await page.configure(model)
                        making = nil
                        if page.capture == .sheet { await until { main.attachedSheet != nil } }
                        await ready()
                        await holdRepeating()
                        if page.capture == .sheet, main.attachedSheet == nil { fail("\(path): its sheet never opened") }
                        if goneShown != gone { fail("\(path): its sheet shows This Item Is Gone") }
                        // WebKit draws nothing while the screen is locked or hidden: snap.sh ends with one WARN naming these.
                        if screenHidden, showsWeb(main) { print("SNAPSHOT BLANK \(path): the screen is locked or hidden, its web page drew nothing") }
                        switch page.capture {
                        case .window:
                            if env["APP_DEBUG_TOOLBAR"] == "1" { debugToolbar(main, "\(page.name) \(Int(size.width))") }
                            await capture(main, to: path)
                        case .sheet, .quickOpen, .popover: await captureRegion(of: main, to: path)
                        }
                        if page.capture == .quickOpen { AppDelegate.shared?.quickOpenPanel.dismiss() }
                        if page.capture == .popover { model.projectsOpen = false; model.remindersShown = false }
                        if page.capture == .sheet {
                            model.showSetup = false
                            model.closeModal()
                            await until { main.attachedSheet == nil }
                        }
                    }
                }
            }

            // APP_SNAPSHOT_SETTINGS=0: a pass that leaves Settings to another. Settings in this pass's modes.
            if only == nil && env["APP_SNAPSHOT_SETTINGS"] != "0" || only?.contains("settings") == true {
                openSettings()
                await until { settingsWindow(besides: main) != nil }
                for mode in modes {
                    appearance(mode)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        await ready()
                        let path = "\(dir)/settings-\(tab.rawValue)-\(mode).png"
                        if let settings = settingsWindow(besides: main) { await capture(settings, to: path) } else { fail("\(path): no Settings window") }
                    }
                }
            }
            await finish(dir)
        }
    }

    /// APP_DEBUG_TOOLBAR=1: which toolbar items show, and which went to the overflow menu.
    private static func debugToolbar(_ window: NSWindow, _ name: String) {
        guard let toolbar = window.toolbar else { return }
        let visible = Set((toolbar.visibleItems ?? []).map(\.itemIdentifier))
        let items = toolbar.items.map { item in
            "\(item.itemIdentifier.rawValue) \(item.label)\(visible.contains(item.itemIdentifier) ? "" : " [hidden]")"
        }
        FileHandle.standardError.write(Data("TOOLBAR \(name): \(items.joined(separator: " | "))\n".utf8))
        // What's really drawn: every button in the title bar, left to right.
        func buttons(_ view: NSView) -> [NSView] {
            let name = String(describing: Swift.type(of: view))
            return (name.contains("ItemViewer") || name.contains("Overflow") || view is NSButton ? [view] : []) + view.subviews.flatMap(buttons)
        }
        let frame = window.contentView?.superview
        let drawn = frame.map(buttons)?.filter { !$0.isHiddenOrHasHiddenAncestor && $0.frame.height < 60 }
            .map { ($0.convert($0.bounds, to: nil).minX, "\(Swift.type(of: $0)) \($0.accessibilityLabel() ?? $0.accessibilityIdentifier())") }
            .sorted { $0.0 < $1.0 }
            .map { "\(Int($0.0)): \($0.1)" } ?? []
        FileHandle.standardError.write(Data("DRAWN \(name): \(drawn.joined(separator: " | "))\n".utf8))
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.canBecomeMain && !$0.isSheet && !($0 is NSPanel) }
    }

    /// Pages that showed This Item Is Gone: a page that names an item the seed doesn't have.
    static var goneShown = 0
    private static var failures = 0

    /// A page that isn't what it says: the run ends with exit code 1.
    private static func fail(_ why: String) {
        failures += 1
        print("SNAPSHOT FAIL " + (making.map { "\($0): \(why)" } ?? why))
    }

    /// The PNG of the page being set up: a failure its own lookups find names it, as the gate's tally reads them.
    private static var making: String?

    /// Waits until a page is ready to capture: no diagram drawing, no web view loading, and every window held still.
    private static func ready() async {
        await until(4) { MermaidRenderer.shared.drawing == 0 && !NSApp.windows.contains { $0.isVisible && webLoading($0.contentView) } }
        await Driver.holdStill(2, drawn: true)
    }

    /// Animations that repeat for ever (a card's breath at its peak, a face's sway, a spinner) held at one point, then drawn:
    /// a page draws the same every run.
    private static func holdRepeating() async {
        var held = false
        func hold(_ layer: CALayer) {
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key), animation.repeatCount == .infinity else { continue }
                let end = animation.beginTime + animation.duration
                guard layer.speed != 0 || layer.timeOffset != end else { continue }
                layer.speed = 0
                layer.timeOffset = end
                held = true
            }
            layer.sublayers?.forEach(hold)
        }
        for window in NSApp.windows where window.isVisible {
            if let layer = window.contentView?.superview?.layer ?? window.contentView?.layer { hold(layer) }
        }
        // Drawn again only when an animation was held: else the page is as ready() left it.
        if held { await Driver.holdStill(2, drawn: true) }
    }

    private static func until(_ seconds: Double = 2, _ done: () -> Bool) async {
        let deadline = Date.now.addingTimeInterval(seconds)
        while !done(), Date.now < deadline { try? await Task.sleep(for: .milliseconds(16)) }
    }

    private static func webLoading(_ view: NSView?) -> Bool {
        guard let view else { return false }
        if let web = view as? WKWebView { return web.isLoading }
        return view.subviews.contains { webLoading($0) }
    }

    private static func settingsWindow(besides main: NSWindow) -> NSWindow? {
        NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.canBecomeKey && !($0 is NSPanel) }
    }

    private static func finish(_ dir: String) async {
        for (path, done) in writing where !(await done.value) { fail("\(path): its PNG couldn't be written") }
        print(failures == 0 ? "SNAPSHOT done \(dir)" : "SNAPSHOT FAIL \(failures) pages in \(dir)")
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        if failures > 0 { Prefs.forget(); exit(1) }
        NSApp.terminate(nil)
    }

    private static func appearance(_ mode: String) {
        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
    }

    /// Puts the window at the given size on the top right of the second screen when there is one, no taller than it.
    private static func resize(_ window: NSWindow, to size: CGSize) {
        let screen = (Store.testScreen ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let height = min(size.height, screen.height)
        window.setFrame(NSRect(x: screen.maxX - size.width, y: screen.maxY - height, width: size.width, height: height), display: true)
    }

    /// Captures one window as on screen, so glass and sidebars look right.
    /// In the background (the default) the window stays behind the user's and looks inactive; HQ_FOREGROUND=1 captures it as the key window.
    private static func capture(_ window: NSWindow, to path: String) async {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if Store.background {
            window.orderBack(nil)
        } else {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        writeLayout(window, path)
        await shoot(window, to: path)
    }

    /// Captures a sheet with its window, or the window's area of the screen to include Quick Open over it.
    /// In the background that area shows the user's windows, so it captures the panel or popover alone.
    private static func captureRegion(of window: NSWindow, to path: String) async {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if let sheet = window.attachedSheet, sheet.frame.width > window.frame.width + 0.5 || sheet.frame.height > window.frame.height + 0.5 {
            fail("\(path): the sheet (\(Int(sheet.frame.width)) × \(Int(sheet.frame.height))) is bigger than its window (\(Int(window.frame.width)) × \(Int(window.frame.height)))")
        }
        if let sheet = window.attachedSheet, let root = sheet.contentView { logSheet(sheet, root, path) }
        if Store.background {
            // A window's capture includes its sheet.
            let overlay = window.attachedSheet != nil ? nil : NSApp.windows
                .filter { $0 !== window && $0.isVisible && $0.frame.intersects(window.frame) }
                .max { $0.level.rawValue < $1.level.rawValue }
            writeLayout(window, path)
            await shoot(overlay ?? window, to: path)
            return
        }
        writeLayout(window, path)
        let top = NSScreen.screens.first?.frame.height ?? 0
        let frame = window.frame
        let rect = "\(Int(frame.minX)),\(Int(top - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))"
        try? FileManager.default.removeItem(atPath: path)
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-R", rect, path]
        try? shot.run()
        shot.waitUntilExit()
        if FileManager.default.fileExists(atPath: path) { print("SNAPSHOT \(path)") } else { fail("\(path): the capture failed") }
    }

    /// A sheet's text fields and scroll views where they are, and its keyboard: snap.sh prints them for a page drawn otherwise (T-1043).
    private static func logSheet(_ sheet: NSWindow, _ root: NSView, _ path: String) {
        func box(_ view: NSView) -> String {
            let frame = view.convert(view.bounds, to: nil)
            return "\(frame.minX.formatted()),\(frame.minY.formatted()) \(frame.width.formatted())×\(frame.height.formatted())"
        }
        let fields = views(NSTextField.self, in: root).filter(\.isEditable).map { "field \(box($0))" }
        let scrolls = views(NSScrollView.self, in: root).map { "scroll \(box($0)) at \($0.contentView.bounds.minY.formatted()) of \(($0.documentView?.frame.height ?? 0).formatted())" }
        let keys = sheet.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
        let parts = fields + scrolls
        print("SNAPSHOT SHEET \(path): \(parts.isEmpty ? "no field or scroll view" : parts.joined(separator: ", ")), keys \(keys)")
    }

    /// The grid's probes; zoomed sizes leave the 4 pt grid on purpose, so a zoomed file is checked for areas within areas only.
    private static func writeLayout(_ window: NSWindow, _ path: String) {
        let layout = path.replacingOccurrences(of: ".png", with: "-layout.json")
        GridProbes.shared.write(to: layout, window: window.contentView?.bounds.size ?? .zero, zoom: Zoom.factor)
    }

    /// PNGs still being encoded: the run waits for them before it quits.
    private static var writing: [(path: String, done: Task<Bool, Never>)] = []

    /// Grabs one window, its shadow left out, and encodes its PNG off the main thread while the next page gets ready.
    private static func shoot(_ window: NSWindow, to path: String) async {
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            if let image = await grab(window) {
                writing.append((path, Task.detached { encode(image, to: path) }))
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        print("SNAPSHOT \(path): the capture failed: \(whyNoCapture(window))")
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            fail("\(path): the capture failed")
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: the capture failed, sidebars and glass are blank)")
        }
    }

    /// The user's screen is locked, asleep or under its screen saver: a window capture fails, or shows its web pages blank,
    /// WebKit hiding them (T-1041).
    static var screenHidden: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
            || CGDisplayIsAsleep(CGMainDisplayID()) != 0
            // The test window's own display, often the second screen (T-1041).
            || NSApp.windows.contains { $0.isVisible && ($0.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsAsleep($0) != 0 } == true }
            || !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty
    }

    /// Keeps the display awake and its screen saver off while a test copy captures windows: a sleeping display gives a capture nothing.
    static func keepScreenAwake(_ reason: String) {
        var awake: IOPMAssertionID = 0
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &awake)
    }

    /// A web page shows in the window or its sheet.
    private static func showsWeb(_ window: NSWindow) -> Bool {
        [window.contentView, window.attachedSheet?.contentView].compactMap(\.self).contains { root in
            views(WKWebView.self, in: root).contains { !$0.isHiddenOrHasHiddenAncestor && !$0.bounds.isEmpty }
        }
    }

    /// What a failed capture saw of the window, for the log.
    static func whyNoCapture(_ window: NSWindow) -> String {
        let screen = window.screen.map { "\(Int($0.frame.width))×\(Int($0.frame.height))" } ?? "none"
        return "on the active Space \(window.isOnActiveSpace), visible \(window.isVisible), occluded \(!window.occlusionState.contains(.visible)), "
            + "screen \(screen), frame \(Int(window.frame.minX)),\(Int(window.frame.minY)) \(Int(window.frame.width))×\(Int(window.frame.height)), sheet \(window.attachedSheet != nil)"
    }

    /// The window and its sheet as the window server draws them, at the screen's pixel scale. In the background the
    /// window is ordered back first, which brings it to the active Space: on one screen the user may be on another.
    static func grab(_ window: NSWindow) async -> CGImage? {
        if Store.background { window.orderBack(nil) }
        guard let content = try? await SCShareableContent.currentProcess,
              let shared = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: shared)
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// One strip of a window (points from its top left), captured again and again as the window server draws it, a pixel a point.
    struct Strip {
        let filter: SCContentFilter
        let config: SCStreamConfiguration

        init?(_ window: NSWindow, _ strip: CGRect) async {
            if Store.background { window.orderBack(nil) }
            guard let content = try? await SCShareableContent.currentProcess,
                  let shared = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return nil }
            filter = SCContentFilter(desktopIndependentWindow: shared)
            config = SCStreamConfiguration()
            config.sourceRect = strip
            config.width = Int(strip.width)
            config.height = Int(strip.height)
            config.ignoreShadowsSingleWindow = true
            config.showsCursor = false
        }

        /// Its pixels now, those in `except` (strip points) blanked.
        func pixels(except: CGRect?) async -> Pixels? {
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
            return Pixels(image, except: except)
        }
    }

    /// A capture's pixels, to compare.
    struct Pixels {
        let bytes: [UInt8]
        let image: CGImage
        let width: Int

        init?(_ image: CGImage, except: CGRect?) {
            let (width, height) = (image.width, image.height)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer in
                CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    .map { $0.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height)); return true } ?? false
            }
            guard drawn else { return nil }
            if let blank = except?.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height)), !blank.isEmpty {
                for y in Int(blank.minY)..<Int(blank.maxY) { bytes.replaceSubrange((y * width + Int(blank.minX)) * 4..<(y * width + Int(blank.maxX)) * 4, with: repeatElement(0, count: Int(blank.width) * 4)) }
            }
            self.bytes = bytes
            self.image = image
            self.width = width
        }

        /// The box around the pixels whose color moved more than a rounding's worth, in pixels from the top left.
        func box(differingFrom other: Pixels) -> CGRect {
            guard other.bytes.count == bytes.count, width > 0 else { return .null }
            var box = CGRect.null
            for index in stride(from: 0, to: bytes.count, by: 4) where (0..<3).contains(where: { abs(Int(bytes[index + $0]) - Int(other.bytes[index + $0])) > 16 }) {
                box = box.union(CGRect(x: index / 4 % width, y: index / 4 / width, width: 1, height: 1))
            }
            return box
        }

        /// The pixels whose color moved more than a rounding's worth.
        func differing(_ other: Pixels) -> Int {
            guard other.bytes.count == bytes.count else { return bytes.count / 4 }
            guard other.bytes != bytes else { return 0 }
            return bytes.withUnsafeBufferPointer { mine in
                other.bytes.withUnsafeBufferPointer { theirs in
                    stride(from: 0, to: mine.count, by: 4).reduce(0) { count, index in
                        let moved = abs(Int(mine[index]) - Int(theirs[index])) > 16 || abs(Int(mine[index + 1]) - Int(theirs[index + 1])) > 16
                            || abs(Int(mine[index + 2]) - Int(theirs[index + 2])) > 16
                        return moved ? count + 1 : count
                    }
                }
            }
        }
    }

    nonisolated static func encode(_ image: CGImage, to path: String) -> Bool {
        guard let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { return false }
        print("SNAPSHOT \(path)")
        return true
    }
}
