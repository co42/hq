import AppKit
import HQKit

extension SelfTest {
    /// Reminder times, a Blocked task's subtasks, which linked PRs a poll asks about, front matter that keeps a newline.
    static func githubFixChecks(_ model: AppModel) async {
        remindChecks()
        heldChecks(model)
        linkOrderChecks(model)
        frontMatterChecks(model)
        unfetchedTitleChecks(model)
        failingCheckNames(model)
        reviewStatusLeftOut(model)
        await mermaidChecks()
    }

    /// require-moon-landing-review, failing until someone reviews, stands for the review: not a failed check (T-944).
    private static func reviewStatusLeftOut(_ model: AppModel) {
        let answer = Data(#"""
        {"data": {"viewer": {"login": "alex"}, "mine": {"nodes": [
          {"__typename": "PullRequest", "url": "https://github.com/acme/moon-landing/pull/21450", "number": 21450,
           "title": "Gate reviews", "isDraft": false, "state": "OPEN", "merged": false, "updatedAt": "2026-11-04T15:00:00Z",
           "author": {"login": "alex"}, "repository": {"nameWithOwner": "acme/moon-landing"}, "reviewDecision": "REVIEW_REQUIRED",
           "commits": {"nodes": [{"commit": {"oid": "c0ffee", "status": {"review1": {"state": "FAILURE"}},
             "statusCheckRollup": {"state": "FAILURE", "contexts": {
               "checkRunCountsByState": [{"state": "SUCCESS", "count": 2}], "statusContextCountsByState": [{"state": "FAILURE", "count": 1}],
               "nodes": [{"__typename": "CheckRun", "name": "ci / test", "conclusion": "SUCCESS", "status": "COMPLETED"},
                         {"__typename": "CheckRun", "name": "ci / lint", "conclusion": "SUCCESS", "status": "COMPLETED"},
                         {"__typename": "StatusContext", "context": "require-moon-landing-review", "state": "FAILURE",
                          "creator": {"login": "github-actions[bot]"}}]}}}}]}}]}}}
        """#.utf8)
        guard let item = (try? GitHubQuery.parse([answer], linked: []))?.items.first else { return check("the moon-landing PR parses", false) }
        check("a PR whose only failing check is require-moon-landing-review: its checks passed, not in Fix, no ✗ on its chip",
              item.checks == .passed && model.prGroup(item) != .fix && PRMark.mark(item, waits: false)?.icon != .checkFailed
              && ChecksGlyph.help(item, failing: nil) == "Checks passed: 2",
              "\(item.checks), \(model.prGroup(item)), \(ChecksGlyph.help(item, failing: nil))")
    }

    /// A failed PR's glyph names each failing check's CI and job, on the commit they failed on (T-870).
    private static func failingCheckNames(_ model: AppModel) {
        let failing = model.githubFailing
        defer { model.githubFailing = failing }
        model.githubFailing = GitHubQuery.parseFailing(GitHubFixture.failing, urls: GitHubFixture.failingLinked)
        guard var item = GitHubService.fixture()?.items.first(where: { $0.number == 520 }) else { return check("#520 in the fixture", false) }
        let help = ChecksGlyph.help(item, failing: model.failingChecks(item))
        check("a failed glyph's tooltip counts them and names each one's CI and job",
              help == "Checks failed: 3 of 12\nCI · test (ubuntu-latest)\nBenchmarks · bench / chunk-bridge\nVercel · deploy/preview", help)
        // T-945: the chip's, the pill's and the checks glyph's tooltip: the checks, then the review.
        check("a PR's details give its checks, each failing job, then its review", model.prDetails(item) == help + "\nReview required", model.prDetails(item))
        if let issue = GitHubService.fixture()?.items.first(where: { $0.kind == .issue }) {
            check("an issue's details, its state alone", model.prDetails(issue) == model.reviewText(issue), model.prDetails(issue))
        }
        item.headOid = "a-newer-commit"
        check("a new commit's checks wait for their own names", model.failingChecks(item) == nil && ChecksGlyph.help(item, failing: nil) == "Checks failed: 3 of 12")
    }

    /// A GitHub link HQ hasn't fetched reads owner/repo#n, never its whole address (T-449).
    private static func unfetchedTitleChecks(_ model: AppModel) {
        let issue = ModalRoute.github("https://github.com/acme/unfetched/issues/9002")
        let files = ModalRoute.github("https://github.com/acme/unfetched/pull/418/files")
        check("an unfetched GitHub link reads owner/repo#n (T-449)", model.title(of: issue) == "acme/unfetched#9002"
              && model.title(of: files) == "acme/unfetched#418", "\(model.title(of: issue)) · \(model.title(of: files))")
        check("and its short title is its number", model.shortTitle(of: files) == "#418", model.shortTitle(of: files))
    }

    /// A Blocked reason with a line break stays on its key's line and reads back whole.
    private static func frontMatterChecks(_ model: AppModel) {
        guard let task = model.addTask(status: .todo, title: "Two-line reason") else { return check("a task to block", false) }
        let reason = "Waiting on X\nsee Slack"
        // As a note edited by hand may hold it: HQ and hq fold a break to a space (T-780).
        model.changeTask(task.id, "Block") { task in
            task.blocked = true
            task.blockedReason = reason
        }
        model.flushNoteWrites()
        let path = model.task(task.id)?.path ?? ""
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let read = Vault.task(at: URL(fileURLWithPath: path), modified: .now)
        check("a reason with a line break is written on one line, and reads back as it was",
              text.contains(#"blocked_reason: "Waiting on X\nsee Slack""#) && read?.blockedReason == reason
                && FrontMatter(text).lines.allSatisfy { $0.contains(":") || $0.hasPrefix(" ") }, text)
        model.deleteTasks([task.id])
    }

    /// A diagram that failed is tried again; one that takes too long doesn't hold the next; a lost web process is replaced.
    private static func mermaidChecks() async {
        let renderer = MermaidRenderer.shared
        let stamp = UUID().uuidString.prefix(8)
        func diagram(_ name: String) -> String { "graph TD\n  A\(stamp)\(name) --> B" }
        guard case .image = await renderer.render(diagram("first"), dark: false) else { return check("a diagram draws", false) }
        // A failure is shown a while, then tried again.
        let broken = "graph TD\n  A\(stamp) -->"
        let failed = await renderer.render(broken, dark: false)
        let lasts = MermaidRenderer.failureLasts
        MermaidRenderer.failureLasts = 0.2
        try? await Task.sleep(for: .milliseconds(300))
        let forgotten = renderer.cached(broken, dark: false) == nil
        MermaidRenderer.failureLasts = lasts
        check("a diagram that failed is tried again later, not failed for good", { if case .failed = failed { forgotten } else { false } }())
        // One that takes too long fails, and the next one draws on a new page.
        let timeout = MermaidRenderer.timeout
        MermaidRenderer.timeout = .milliseconds(1)
        let slow = await renderer.render(diagram("slow"), dark: false)
        MermaidRenderer.timeout = timeout
        let pages = renderer.pages
        let after = await renderer.render(diagram("after"), dark: false)
        check("a diagram that takes too long fails, and the next one still draws, on a new page",
              { if case .failed = slow, case .image = after { renderer.pages == pages + 1 } else { false } }(), "\(slow), \(after)")
        // The page's web process ends: the next diagram makes a new page.
        guard let process = renderer.webProcess else { return check("the Mermaid page's web process is known", false) }
        kill(process, SIGKILL)
        await expect("WebKit tells the renderer its web process ended", renderer.webProcess != process, within: 5)
        let revived = await renderer.render(diagram("revived"), dark: false)
        check("after its web process ends, diagrams draw again", { if case .image = revived { true } else { false } }(), "\(revived)")
    }

    /// `hq remind --at` reads every word or refuses, and says the time it read.
    private static func remindChecks() {
        let calendar = Calendar.current
        let expected = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now))
            .flatMap { calendar.date(bySettingHour: 15, minute: 0, second: 0, of: $0) }
        let reminded = agent("remind", ["text": "Look at the canary again", "at": "tomorrow at 15:00"])
        let due = (reminded["due"] as? String).flatMap { try? Date($0, strategy: .iso8601) }
        let when = expected.map(ReminderTime.full) ?? "-"
        check("hq remind --at \"tomorrow at 15:00\" is tomorrow at 15:00, and its reply says so",
              due == expected && reminded["when"] as? String == when && AgentCLI.human(reminded).contains("due \(when)"), "\(reminded)")
        if let id = reminded["id"] as? String { agent("reminder delete", ["id": id]) }
        let refused = agent("remind", ["text": "Look at the canary again", "at": "tomorrow at 15:00 maybe"])
        let message = (refused["error"] as? JSONObject)?["message"] as? String ?? ""
        check("a word hq remind doesn't read is refused, and named", message.contains("\"maybe\""), "\(refused)")
        if let id = refused["id"] as? String { agent("notification delete", ["id": id]) }
    }

    /// A Blocked task holds what's under it: its subtasks aren't ready, and say what holds them.
    private static func heldChecks(_ model: AppModel) {
        guard let parent = model.addTask(status: .todo, title: "Waits on a decision"),
              let sub = model.addSubtask(to: parent.id, title: "Its first part") else { return check("a task and a subtask to hold", false) }
        model.block(parent.id, reason: "Waiting on infra")
        let shown = agent("task show", ["task": parent.key])
        let line = (shown["subtasks"] as? [JSONObject])?.first { $0["id"] as? String == sub.key }
        check("a Blocked task's subtask isn't ready: held by it, counted blocked",
              model.taskFlow.state(sub.id) == .held && (shown["ready"] as? [String]) == [] && line?["flow"] as? String == "held by \(parent.key)"
                && model.taskFlow.tally(of: parent.id).blocked == 1, "\(shown)")
        model.unblock(parent.id)
        check("unblocked, the subtask is ready again", model.taskFlow.state(sub.id) == .ready
              && (agent("task show", ["task": parent.key])["ready"] as? [String]) == [sub.key])
        model.deleteTasks([sub.id, parent.id])
    }

    /// The poll asks first about the links that need a fresh state, then the done tasks' ones, newest first.
    private static func linkOrderChecks(_ model: AppModel) {
        let urls = (1...3).map { "https://github.com/acme/selftest/pull/\($0)" }
        guard let older = model.addTask(status: .todo, title: "Shipped first"), let newer = model.addTask(status: .todo, title: "Shipped next"),
              let open = model.addTask(status: .todo, title: "Still open") else { return check("tasks to link", false) }
        model.link(task: older.id, url: URL(string: urls[0])!)
        model.setStatus(older.id, .done)
        model.link(task: newer.id, url: URL(string: urls[1])!)
        model.setStatus(newer.id, .done)
        model.link(task: open.id, url: URL(string: urls[2])!)
        let links = model.githubLinks()
        let rest = links.rest.filter(urls.contains)
        check("a poll asks about an open task's PR first, then done tasks' newest first",
              links.fresh.contains(urls[2]) && rest == [urls[1], urls[0]], "fresh \(links.fresh), rest \(links.rest)")
        model.deleteTasks([older.id, newer.id, open.id])
    }
}
