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
    /// A line a test copy records for what HQ would have shown the user, and nothing in the user's HQ.
    var record: @MainActor (String) -> Void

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
        record: { _ in }
    )
}
