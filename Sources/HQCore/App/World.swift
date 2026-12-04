import Foundation

/// What HQ reaches outside itself, chosen once at launch: `.live` in the user's HQ; a test copy's comes from HQTesting
/// (`LaunchHooks.world`), which records what HQ would have done and never does it.
struct World {
    /// Runs a terminal action and answers on the main actor.
    var terminal: @MainActor (TerminalAction, @escaping @MainActor (Result<TerminalOutcome, Ghostty.Failure>) -> Void) -> Void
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
        record: { _ in }
    )
}
