import AppKit
import SwiftUI
import HQFiles
import HQKit
import ServiceManagement

/// What HQ reaches outside itself, chosen once at launch: `.live` in the user's HQ; a test copy's comes from HQTesting
/// (`LaunchHooks.world`), which records what HQ would have done and never does it.
struct World {
    /// Runs a terminal action and answers on the main actor.
    var terminal: @MainActor (TerminalAction, @escaping @MainActor (Result<TerminalOutcome, Ghostty.Failure>) -> Void) -> Void
    /// Ghostty is the app in front.
    var ghosttyInFront: @MainActor () -> Bool
    /// The tty of the terminal focused in Ghostty's front window, answered on the main actor.
    var focusedTTY: @MainActor (@escaping @MainActor (String?) -> Void) -> Void
    /// An alert, on `window` as a sheet when there is one; `answer` gets whether its first button was chosen, and never
    /// comes for an alert nobody answers.
    var ask: @MainActor (Question, NSWindow?, @escaping @MainActor (Bool) -> Void) -> Void
    /// A macOS banner with its sound; the line says it in notices.log.
    var post: @MainActor (AppModel.Banner, String) -> Void
    /// A banner HQ leaves out, and why: nothing to do in the user's HQ.
    var leftOut: @MainActor (AppModel.Banner, String) -> Void
    var claude: ClaudeCode
    /// HQ quits, and opens again once this process is gone.
    var restart: @MainActor () -> Void
    /// A link handed to the app it belongs to.
    var open: @MainActor (URL) -> Void
    /// Files shown selected in the Finder.
    var reveal: @MainActor ([URL]) -> Void
    /// A file moved to the Trash; where it went.
    var trash: @MainActor (URL) throws -> URL?
    /// Where HQ's window opens, and where it's kept as the user moves it.
    var windowPlace: (restore: @MainActor (NSWindow) -> Void, save: @MainActor (NSWindow) -> Void)
    /// Sets HQ to open at login when given on or off, then says what macOS has.
    var loginItem: @MainActor (Bool?) -> LoginItem
    /// Runs the plugin installer at this path and waits: Setup › Install.
    var installPlugin: @MainActor (String) async -> Shell.Result
    /// HQ lives on the user's Mac: its menu bar icon, its setup checked, banner clicks, the terminal in front, the prompts
    /// the last HQ handed over and its launches in launch.log. A test copy's world does none of it.
    var watchesMac: Bool
    /// A test copy in the background: it never activates nor orders a window front, its windows let clicks through as they
    /// appear and show no tooltips over other apps.
    var staysBehind: Bool
    /// How long Reopen All waits for a session to run before the ones under it open, in its window.
    var reopenWait: Duration
    /// The clipboard.
    var pasteboard: NSPasteboard
    /// Slack's user token, kept in the Keychain; nil or empty removes it.
    var slackToken: (load: @MainActor () -> String?, save: @MainActor (String?) -> Void)
    /// Where Slack's messages and account come from.
    var slack: SlackSource
    /// Where the PRs and issues come from.
    var github: GitHubSource
    /// A PR's or an artifact's page shown in place of the web's; nil asks the web.
    var githubPage: ((GitHubItem) -> String)?
    var artifactPage: ((ArtifactItem) -> String)?

    enum GitHubSource {
        /// Polled.
        case live
        /// The last answer the store's folder keeps, never asked again.
        case cache
        /// None asked: what the store has.
        case none
    }

    enum SlackSource {
        /// Slack's web API with the token, its answers kept in the store's folder.
        case live
        /// This account once a token is set, and these messages, at once; nothing kept.
        case fixed(account: SlackAccount, messages: [String: SlackMessage])
    }

    /// Claude Code on this Mac: its records of the sessions it runs, and its processes.
    struct ClaudeCode {
        /// The session Claude's record says `pid` runs, read now.
        var session: @MainActor (Int32, @escaping @MainActor (String?) -> Void) -> Void
        /// The same, from the records `ClaudeRecords.prepare` read for the `hq` command running.
        var prepared: @MainActor (Int32) -> String?
        /// The installed version, and the one each session's pid runs, by session.
        var versions: @MainActor ([(SessionItem.ID, Int32)], @escaping @MainActor (String?, [String: String]) -> Void) -> Void
        /// A `claude` process runs on the terminal `tty`.
        var runsOn: @MainActor (String) async -> Bool
        /// The pid still runs Claude.
        var runs: @MainActor (Int32) -> Bool
        /// A background session's handle, from `claude agents`.
        var backgroundHandle: @MainActor (SessionItem.ID, Int32?, @escaping @MainActor (String?) -> Void) -> Void
        /// Its own model and effort, from its settings, read off the main thread.
        var defaults: @MainActor (@escaping @MainActor (String?, String?) -> Void) -> Void

        static let live = ClaudeCode(
            session: { pid, answer in
                let directory = TurnWatch.directory
                Task {
                    answer(await Task.detached(priority: .userInitiated) {
                        ClaudeSessionFile.sessionID(directory.appending(path: "\(pid).json").path)
                    }.value)
                }
            },
            prepared: { ClaudeRecords.session(of: $0) },
            versions: { pids, answer in
                Task {
                    let (installed, running) = await Task.detached { () -> (String?, [String: String]) in
                        (ClaudeVersion.installed(),
                         Dictionary(pids.compactMap { id, pid in ClaudeVersion.running(pid).map { (id, $0) } }, uniquingKeysWith: { first, _ in first }))
                    }.value
                    answer(installed, running)
                }
            },
            runsOn: { tty in await Task.detached { AppModel.claudeRuns(on: tty) }.value },
            runs: { ClaudeProcess.isRunningClaude($0) },
            backgroundHandle: { id, pid, answer in
                Task { answer(await Task.detached { AppModel.backgroundHandle(of: id, pid: pid) }.value) }
            },
            defaults: { answer in
                Task {
                    let read = await Task.detached { ClaudeModel.defaults(settings: ClaudeModel.settingsPath) }.value
                    answer(read.model, read.effort)
                }
            }
        )
    }

    static let live = World(
        terminal: { action, answer in
            Task {
                let result = await Task.detached { () -> Result<TerminalOutcome, Ghostty.Failure> in
                    do throws(Ghostty.Failure) { return .success(try action.run()) } catch { return .failure(error) }
                }.value
                answer(result)
            }
        },
        ghosttyInFront: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Ghostty.bundleID },
        focusedTTY: { answer in
            Task { answer(await Task.detached { try? Ghostty.focusedTTY() }.value) }
        },
        ask: { question, window, answer in
            let alert = question.alert
            let finish = { (response: NSApplication.ModalResponse) in answer(response == .alertFirstButtonReturn) }
            if let window = window.map({ $0.attachedSheet ?? $0 }) {
                alert.beginSheetModal(for: window, completionHandler: finish)
            } else {
                finish(alert.runModal())
            }
        },
        post: { banner, line in AppModel.notify(banner, line: line) },
        leftOut: { _, _ in },
        claude: .live,
        restart: { AppModel.relaunch() },
        open: { NSWorkspace.shared.open($0) },
        reveal: { NSWorkspace.shared.activateFileViewerSelecting($0) },
        trash: { url in
            var result: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &result)
            return result as URL?
        },
        windowPlace: (restore: { _ = WindowFrame.restore($0) }, save: { WindowFrame.save($0) }),
        loginItem: { on in
            var refused: String?
            do {
                if on == true, SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
                if on == false, SMAppService.mainApp.status != .notRegistered { try SMAppService.mainApp.unregister() }
            } catch {
                refused = error.localizedDescription
            }
            return LoginItem(SMAppService.mainApp.status, refused: refused)
        },
        installPlugin: { script in
            let home = URL.homeDirectory.path
            let path = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            return await Task.detached { Shell.run("/bin/zsh", [script], environment: ["PATH": path]) }.value
        },
        watchesMac: true,
        staysBehind: false,
        reopenWait: .seconds(10),
        pasteboard: .general,
        slackToken: (load: SlackToken.load, save: SlackToken.save),
        slack: .live,
        github: .live,
        githubPage: nil,
        artifactPage: nil
    )
}

/// HQ at login, as macOS has it: on, off, waiting for the user's yes in System Settings, or refused and why.
enum LoginItem: Equatable {
    case on, off, needsApproval
    case refused(String)

    init(_ status: SMAppService.Status, refused: String? = nil) {
        switch status {
        case .enabled: self = .on
        case .requiresApproval: self = .needsApproval
        default: self = refused.map(LoginItem.refused) ?? .off
        }
    }

    /// The switch shows on while macOS has it or waits for the user's yes.
    var isOn: Bool { self == .on || self == .needsApproval }

    /// What Settings › General says under the switch.
    var note: String? {
        switch self {
        case .needsApproval: "macOS waits for your yes in Login Items."
        case .refused(let why): "macOS refused: \(why)"
        case .on, .off: nil
        }
    }
}

/// What HQ asks the user in an alert.
struct Question {
    var title: String
    var detail: String
    /// The first is the default; one only tells.
    var buttons = ["OK"]
    /// The question in a few words: what a test copy records.
    var line: String
}

extension Question {
    /// Its alert, set as every HQ window is (`HQWindow`): it never holds Quit back.
    @MainActor var alert: NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        for button in buttons { alert.addButton(withTitle: button) }
        HQWindow.apply(alert.window)
        return alert
    }
}

extension AppModel {
    /// An alert on HQ's window; `then` gets whether its first button was chosen.
    func ask(_ question: Question, then: @escaping @MainActor (Bool) -> Void = { _ in }) {
        world.ask(question, window, then)
    }
}

extension World {
    /// The world chosen at launch, for code with no model at hand.
    static var current: World { LaunchHooks.world }

    /// SwiftUI's links: a task key or a note HQ opens itself, a web address goes to its app through the world.
    static let links = OpenURLAction { url in
        if let model = AppDelegate.shared?.model, model.openMarkdownLink(url) { return .handled }
        current.open(url)
        return .handled
    }
}
