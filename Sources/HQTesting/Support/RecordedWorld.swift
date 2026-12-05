import AppKit
import HQKit
import Synchronization
@testable import HQCore

/// A test copy's outside world: what HQ would have done, recorded in `log` and answered at once, never done.
enum RecordedWorld {
    /// Each terminal action's line, alert and banner, in order.
    static var log: [String] = []
    /// Every terminal action fails, as an unreachable Ghostty.
    static var fails = false
    /// The tty a new tab gets, nil by default.
    static var newTabTTY: String?
    /// HQ at login, as this copy's macOS would have it; `loginAnswer`, what it says to a switch turned on.
    static var loginItem = LoginItem.off
    static var loginAnswer = LoginItem.on

    static let world = World(
        terminal: answer,
        ghosttyInFront: { Ghostty.fake.withLock { $0.front } },
        focusedTTY: { answer in answer(Ghostty.fake.withLock { fake in
            fake.asked += 1
            return fake.focused
        }) },
        ask: { question, _, answer in
            log.append(question.line)
            // A confirmation of what the check asked for goes ahead; any other alert stays unanswered.
            if question.line.hasPrefix("confirm ") { answer(true) }
        },
        post: { banner, line in
            banners.append(banner)
            AppLog.write("banner shown: \(line)", to: "notices.log")
            log.append("banner \(banner.title): \(banner.body) → \(banner.opens)")
        },
        leftOut: { banner, why in log.append("no banner \(banner.title): \(why)") },
        claude: World.ClaudeCode(
            session: { pid, answer in answer(claudeSessions[pid]) },
            prepared: { claudeSessions[$0] },
            versions: { _, answer in answer(claudeInstalled, [:]) },
            runsOn: { _ in claudeRunsOnTTY },
            runs: { claudeRuns($0) },
            backgroundHandle: { _, _, _ in },
            defaults: { answer in answer("opus", "high") }
        ),
        restart: { restarts += 1 },
        open: { opened.append($0.absoluteString) },
        reveal: { opened += $0.map { "reveal \($0.path)" } },
        // A path in refuseTrashOnce is refused for permission once, as macOS does for a note HQ didn't write.
        trash: { url in
            if AppModel.refuseTrashOnce.remove(url.path) != nil { throw CocoaError(.fileWriteNoPermission) }
            return try World.live.trash(url)
        },
        windowPlace: (restore: { Store.moveToTestScreen($0) }, save: { _ in }),
        loginItem: { on in
            if let on { loginItem = on ? loginAnswer : .off }
            return loginItem
        },
        installPlugin: { script in
            log.append("install plugin \((script as NSString).lastPathComponent)")
            return Shell.Result(status: 0, output: Data(), errors: Data())
        },
        watchesMac: false,
        staysBehind: Store.background,
        reopenWait: .milliseconds(300),
        pasteboard: NSPasteboard(name: NSPasteboard.Name("io.github.co42.hq.test.\(getpid())")),
        slackToken: (load: { slackToken }, save: { slackToken = $0 }),
        slack: .fixed(account: SlackService.fixtureAccount, messages: SlackService.fixtures),
        // HQ_GITHUB=cache: a perf run on copies of the user's data shows their last answer; HQ_GITHUB=live asks GitHub.
        github: github,
        // HQ_WEB=1 lets the pages reach github.com and claude.ai.
        githubPage: githubPage,
        artifactPage: artifactPage
    )

    private static let environment = ProcessInfo.processInfo.environment
    private static let web = environment["HQ_WEB"] == "1"
    private static let githubPage: ((GitHubItem) -> String)? = web ? nil : { SeedData.githubPage($0) }
    private static let artifactPage: ((ArtifactItem) -> String)? = web ? nil : { SeedData.artifactPage($0) }
    private static var github: World.GitHubSource {
        switch environment["HQ_GITHUB"] {
        case "live": .live
        case "cache": .cache
        default: .none
        }
    }

    /// How many times HQ would have restarted.
    static var restarts = 0
    /// The links HQ would have opened in their apps, and the files it would have shown in the Finder.
    static var opened: [String] = []
    static var slackToken: String?

    /// The test copy's clipboard holds `text`, as a copy elsewhere leaves it; nil empties it.
    static func clipboard(_ text: String?) {
        world.pasteboard.clearContents()
        if let text { world.pasteboard.setString(text, forType: .string) }
    }

    /// Claude's records: the session each pid runs.
    static var claudeSessions: [Int32: String] = [:]
    /// The installed Claude Code.
    static var claudeInstalled: String?
    /// A `claude` process runs on a new tab's terminal.
    static var claudeRunsOnTTY = false
    /// Whether a pid still runs Claude: none does.
    static var claudeRuns: (Int32) -> Bool = { _ in false }

    /// The banners posted, in order.
    static var banners: [AppModel.Banner] = []

    private static func answer(_ action: TerminalAction, _ done: @MainActor (Result<TerminalOutcome, Ghostty.Failure>) -> Void) {
        log.append(action.line)
        done(fails ? .failure(.timedOut) : .success(outcome(action)))
    }

    /// What the terminal answers: typed, a session's own terminal reached, a tab that shows a background session.
    private static func outcome(_ action: TerminalAction) -> TerminalOutcome {
        switch action {
        case .newTab: .opened(newTabTTY.map { Ghostty.Opened(tty: $0, waited: 0, atPrompt: true) })
        case .exit(_, _, _, _, let background): .closed(background.map(AppModel.Closed.stopped) ?? .exited)
        case .focus(_, _, _, let tty, let background): .reached(background.map { .shown(handle: $0, tty: tty) } ?? .terminal)
        default: .done(true)
        }
    }
}

extension AppModel {
    /// Paths whose next move to the Trash is refused.
    static var refuseTrashOnce: Set<String> = []

    /// What HQ would have done outside: `RecordedWorld.log`.
    var ghosttyLog: [String] {
        get { RecordedWorld.log }
        set { RecordedWorld.log = newValue }
    }

    var ghosttyFails: Bool {
        get { RecordedWorld.fails }
        set { RecordedWorld.fails = newValue }
    }

    static var bannersPosted: [Banner] {
        get { RecordedWorld.banners }
        set { RecordedWorld.banners = newValue }
    }
}

extension Ghostty {
    /// What the test copy's Ghostty says: in front or not, the tty it says is focused, and how often it was asked.
    struct Fake: Sendable {
        var front = false
        var focused: String?
        var asked = 0
    }

    static let fake = Mutex(Fake())
}
