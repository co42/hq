import AppKit
import WebKit

/// A page whose web process ends (T-1026): it draws again on its own; a second end within a minute shows its failure with
/// Try Again, which draws it again. An artifact's window and a PR's, each.
extension UITest {
    static func webProcessEnds(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        guard let artifact = model.artifacts.first else { return await check("an artifact to open", false) }
        model.open(.artifact(artifact.id))
        await endsTwice(model, ui, kind: "an artifact's page")
        model.closeModal()
        await ui.settle(0.3)
        guard let pr = (model.github?.items ?? []).first(where: { $0.kind == .pullRequest }) else { return await check("a PR to open", false) }
        model.open(.github(pr.url))
        await endsTwice(model, ui, kind: "a PR's page")
        model.closeModal()
        await ui.settle(0.3)
    }

    private static func endsTwice(_ model: AppModel, _ ui: Driver, kind: String) async {
        func web() -> WKWebView? { model.pageFind?.web?.web }
        await ui.until(5) { web().map { !$0.isLoading && $0.url != nil } == true }
        guard let page = web() else { return await check("\(kind): a web page", false) }
        let first = process(of: page)
        AppLog.expected += ["web process ended: loads again", "web process ended: shows its failure"]
        kill(first, SIGKILL)
        let again = await drawn(ui, page, after: first)
        await check("\(kind): its web process ended, it draws again on its own", again && ui.anchor("page-try-again") == nil,
                    "process \(first) → \(process(of: page)), loading \(page.isLoading)")
        let second = process(of: page)
        kill(second, SIGKILL)
        await ui.until(5) { ui.anchor("page-try-again") != nil }
        await check("\(kind): ended again within a minute, it shows its failure with Try Again, not a loop", ui.anchor("page-try-again") != nil,
                    "process \(second) → \(process(of: page))")
        await ui.click(ui.anchor("page-try-again"), inSheet: true)
        let back = await drawn(ui, page, after: second)
        await check("\(kind): Try Again draws it again", back && ui.anchor("page-try-again") == nil,
                    "process \(second) → \(process(of: page)), loading \(page.isLoading)")
    }

    /// The page's web content process.
    private static func process(of web: WKWebView) -> pid_t {
        (web.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value ?? 0
    }

    /// A new process holds the page, loaded, with its body there.
    private static func drawn(_ ui: Driver, _ web: WKWebView, after old: pid_t) async -> Bool {
        func loaded() -> Bool { process(of: web) > 0 && process(of: web) != old && !web.isLoading }
        await ui.until(5) { loaded() }
        guard loaded() else { return false }
        let script = "return document.readyState === 'complete' && document.body.childElementCount > 0"
        return (try? await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)) as? Bool == true
    }
}
