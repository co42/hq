import AppKit

/// A waiting session's window answers it (T-965): a real click on an option, then on Deny, presses their key at its
/// dialog once, and the buttons go.
extension UITest {
    static func answerButtons(_ model: AppModel, _ ui: Driver) async {
        let asks = "250a8563-5c74-4592-a463-b41398dc5b55", permission = "5eed0000-0000-4000-8000-00000000000b"
        guard let askTTY = model.session(asks)?.tty, let permissionTTY = model.session(permission)?.tty else {
            return await check("the seed's waiting sessions", false)
        }
        model.open(.session(asks))
        await ui.click(await ui.steadyAnchor("answer-2"), inSheet: true)
        await check("a click on a question's second option presses 2 in its terminal", model.ghosttyLog.last == "press 2 in \(askTTY)",
                    model.ghosttyLog.last ?? "-")
        await check("its options are text again: a second click can't type", ui.anchor("answer-1") == nil && ui.anchor("answer-2") == nil)

        model.open(.session(permission))
        await ui.click(await ui.steadyAnchor("answer-deny"), inSheet: true)
        await check("Deny presses Escape in its terminal", model.ghosttyLog.last == "press escape in \(permissionTTY)", model.ghosttyLog.last ?? "-")
    }
}
