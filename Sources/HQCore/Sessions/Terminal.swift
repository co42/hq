import AppKit
import HQFiles
import HQKit

/// What HQ does in a session's terminal. Every Ghostty call a session makes is one of these, through `AppModel.perform`.
enum TerminalAction: Sendable, Equatable {
    /// Its input emptied (Control-C), then `text` and Return: /clear, /rename, /model, /effort, a role's line.
    case type(String, tty: String)
    /// A start that didn't report: the shell's line emptied, its command typed once more.
    case typeAgain(String, tty: String)
    /// Its Claude quit for a restart: `command` typed once its shell is back at its prompt.
    case typeAtPrompt(String, tty: String)
    /// Restart Session's /exit, its input emptied first.
    case restart(tty: String)
    /// Close Session: /exit, Escape first while it works; a background session is stopped (`claude stop`).
    case exit(session: SessionItem.ID, pid: Int32?, tty: String?, interrupting: Bool, background: String?)
    /// A key without Return: the answer to Claude's question about its background work.
    case press(Ghostty.Key, tty: String)
    /// The terminal a closed session ran in, once its shell is back at the prompt.
    case close(tty: String)
    /// Its terminal forward, or the tab titled with its name that shows a background session.
    case focus(session: SessionItem.ID, name: String, pid: Int32?, tty: String, background: String?)
    /// A new tab in `directory` running `command`, in the window of the terminal on `beside` when there is one.
    case newTab(directory: String, command: String, beside: String?, behind: Bool)

    /// The action in words: clicks.log's line, and what a test copy records.
    var line: String {
        switch self {
        case .type(let text, let tty): "clear the input, then type \(text) in \(tty)"
        case .typeAgain(let text, let tty): "type again \(text) in \(tty)"
        case .typeAtPrompt(let command, let tty): "type \(command) in \(tty)"
        case .restart(let tty): "restart: clear the input, then type /exit in \(tty)"
        case .exit(_, _, let tty, let interrupting, let background):
            background.map { "claude stop \($0)" } ?? "\(interrupting ? "escape, then " : "")clear the input, then type /exit in \(tty ?? "no terminal")"
        case .press(let key, let tty): "press \(key.name) in \(tty)"
        case .close(let tty): "close \(tty)"
        case .focus(_, let name, _, let tty, let background): background == nil ? "focus \(tty)" : "focus the tab titled \(name)"
        case .newTab(let directory, let command, let beside, let behind):
            "new tab \(beside.map { "in the window of \($0), " } ?? "")in \(directory): \(command)\(behind ? " (behind)" : "")"
        }
    }

    /// Runs it in Ghostty, and `claude` for a background session: off the main thread.
    nonisolated func run() throws(Ghostty.Failure) -> TerminalOutcome {
        switch self {
        case .type(let text, let tty), .typeAgain(let text, let tty):
            return .done(try Ghostty.type(text, tty: tty, clearing: true))
        case .typeAtPrompt(let command, let tty):
            Thread.sleep(forTimeInterval: 0.5)
            _ = Ghostty.waitForPrompt(on: tty, within: Ghostty.promptWait)
            return .done(try Ghostty.type(command, tty: tty))
        case .restart(let tty):
            return .done(try Ghostty.type("/exit", tty: tty, clearing: true))
        case .exit(let id, let pid, let tty, let interrupting, let background):
            if background == nil, let tty, try Ghostty.type("/exit", tty: tty, interrupting: interrupting, clearing: true) { return .closed(.exited) }
            guard let handle = background ?? AppModel.backgroundHandle(of: id, pid: pid) else { return .closed(.unreachable) }
            return .closed(AppModel.claude(pid, ["stop", handle]) == nil ? .unreachable : .stopped(handle))
        case .press(let key, let tty):
            return .done(try Ghostty.press(key, tty: tty))
        case .close(let tty):
            Thread.sleep(forTimeInterval: 0.3)
            return .done(try Ghostty.close(tty: tty))
        case .focus(let id, let name, let pid, let tty, let background):
            if background == nil, try Ghostty.focus(tty: tty) { return .reached(.terminal) }
            guard let handle = background ?? AppModel.backgroundHandle(of: id, pid: pid) else { return .reached(.nowhere) }
            if let shown = BackgroundSession.terminal(showing: name, among: try Ghostty.terminals(), runsClaude: ClaudeProcess.runsClaude(tty:)),
               try Ghostty.focus(tty: shown) {
                return .reached(.shown(handle: handle, tty: shown))
            }
            return .reached(.background(handle: handle))
        case .newTab(let directory, let command, let beside, let behind):
            return .opened(try Ghostty.newTab(in: directory, typing: AppModel.typing(command, in: directory), beside: beside, behind: behind))
        }
    }
}

/// What a terminal action came to.
enum TerminalOutcome: Sendable, Equatable {
    /// Typed, pressed or closed; false when no Ghostty terminal has that tty.
    case done(Bool)
    /// A new tab: its tty, nil when Ghostty gave none.
    case opened(Ghostty.Opened?)
    case reached(AppModel.Reached)
    case closed(AppModel.Closed)
}

extension Ghostty.Key {
    var name: String {
        switch self {
        case .text(let text): text
        case .escape: "escape"
        }
    }
}

extension AppModel {
    /// Runs a terminal action through the world: clicks.log says what it came to, a failure shows the Ghostty banner and
    /// gives `then` nil.
    func perform(_ action: TerminalAction, of item: SessionItem? = nil, then: @escaping (TerminalOutcome?) -> Void = { _ in }) {
        world.terminal(action) { [weak self] result in
            let who = item.map { "\($0.id.prefix(8)) \($0.name): " } ?? ""
            AppLog.write("\(who)\(action.line): \(result)", to: "clicks.log")
            guard let self else { return }
            ghostty { _ = try result.get() }
            then(try? result.get())
        }
    }

    /// Records a Ghostty call's outcome: a missing Automation grant or an unreachable Ghostty shows the banner.
    func ghostty(_ call: () throws -> Void) {
        do {
            try call()
            if problem == .ghosttyAccess || problem == .ghosttyUnreachable { problem = nil }
            setup.ghosttyAllowed = true
        } catch Ghostty.Failure.notPermitted {
            setup.ghosttyAllowed = false
            problem = .ghosttyAccess
        } catch {
            problem = .ghosttyUnreachable
            AppLog.write("Ghostty: \(error)", to: "sessions.log")
        }
    }
}
