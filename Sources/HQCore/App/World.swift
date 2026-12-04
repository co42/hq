import AppKit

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
            let alert = NSAlert()
            alert.messageText = question.title
            alert.informativeText = question.detail
            for button in question.buttons { alert.addButton(withTitle: button) }
            let finish = { (response: NSApplication.ModalResponse) in answer(response == .alertFirstButtonReturn) }
            if let window = window.map({ $0.attachedSheet ?? $0 }) {
                alert.beginSheetModal(for: window, completionHandler: finish)
            } else {
                finish(alert.runModal())
            }
        },
        post: { banner, line in AppModel.notify(banner, line: line) },
        leftOut: { _, _ in }
    )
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

extension AppModel {
    /// An alert on HQ's window; `then` gets whether its first button was chosen.
    func ask(_ question: Question, then: @escaping @MainActor (Bool) -> Void = { _ in }) {
        world.ask(question, window, then)
    }
}
