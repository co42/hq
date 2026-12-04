import AppKit
import HQKit
import SwiftUI
import WebKit

/// A page of a site HQ keeps its own sign-in for, apart from the browser's (T-1077): a pull request's or an issue's on
/// github.com, an artifact's on claude.ai. The sign-in stays in the view, whatever host it goes through; a link the user
/// clicks to another site opens in the browser. Test runs keep nothing and never reach the network.
struct SignedInWebView: NSViewRepresentable {
    let site: WebSite
    let url: URL
    /// A stand-in page for test runs and snapshots.
    var standIn: String?
    @Binding var state: WebLoad
    /// Bumped by Reload.
    var reloads = 0
    /// Find in this page (T-876).
    var find: WebFind?
    /// A form sent from the page (a review submitted, a comment): HQ asks GitHub again soon (T-366).
    var onSubmit: () -> Void = {}
    /// The page's own title, from the page: an artifact's.
    var onTitle: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.store(site)
        // As Safari: Google refuses sign-in in a web view it doesn't know.
        configuration.applicationNameForUserAgent = Self.safariName
        find?.prepare(configuration)
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.underPageBackgroundColor = Ink.editor.ns
        // No white flash in dark mode before the page paints.
        web.setValue(false, forKey: "drawsBackground")
        find?.web = web
        context.coordinator.observe(web)
        context.coordinator.load(web)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let coordinator = context.coordinator
        let reload = reloads != coordinator.parent.reloads
        coordinator.parent = self
        find?.web = web
        if reload { coordinator.load(web) }
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        web.stopLoading()
    }

    /// One store per site, so one sign-in lasts.
    @MainActor static func store(_ site: WebSite) -> WKWebsiteDataStore {
        if let store = stores[site] { return store }
        let store = Store.isOverridden ? WKWebsiteDataStore.nonPersistent() : WKWebsiteDataStore(forIdentifier: site.store)
        stores[site] = store
        return store
    }

    @MainActor private static var stores: [WebSite: WKWebsiteDataStore] = [:]

    /// "Version/26.0 Safari/605.1.15", from the installed Safari.
    static let safariName: String = {
        let version = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "26.0"
        return "Version/\(version) Safari/605.1.15"
    }()

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: SignedInWebView
        /// The site asked to sign in: until its page shows, every page on the way stays here.
        private var signingIn = false
        private var observations: [NSKeyValueObservation] = []
        private var ends = WebProcessEnds()

        init(_ parent: SignedInWebView) {
            self.parent = parent
        }

        private var site: WebSite { parent.site }

        /// Sites route in the page: the URL and title change without a navigation. WebKit reports both on the main thread.
        func observe(_ web: WKWebView) {
            observations = [
                web.observe(\.url) { [weak self] web, _ in MainActor.assumeIsolated { self?.changed(web) } },
                web.observe(\.title) { [weak self] web, _ in MainActor.assumeIsolated { self?.changed(web) } },
            ]
        }

        private func changed(_ web: WKWebView) {
            guard parent.standIn == nil, let url = web.url else { return }
            if !signingIn, let title = site.title(url, title: web.title) {
                log("title \(url.path()) “\(web.title ?? "")”")
                parent.onTitle(title)
            }
            let step = site.step(url, title: web.title, page: parent.url, signingIn: signingIn)
            if signingIn || step == .signIn { log("\(step) \(url.host() ?? "") \(url.path()) “\(web.title ?? "")”") }
            switch step {
            case .signIn:
                signingIn = true
                set(.signIn)
            case .shown:
                signingIn = false
                set(.shown)
            case .reload:
                load(web)
            case .none:
                break
            }
        }

        private func set(_ state: WebLoad) {
            if parent.state != state { parent.state = state }
        }

        private func log(_ line: String) {
            AppLog.write(line, to: site.log)
        }

        func load(_ web: WKWebView) {
            signingIn = false
            // Called while SwiftUI updates the view: the state changes right after.
            DispatchQueue.main.async { self.parent.state = .loading }
            if let html = parent.standIn {
                web.loadHTMLString(html, baseURL: nil)
            } else {
                web.load(URLRequest(url: parent.url))
            }
        }

        /// A link the user clicks from the site to another opens in the browser. Redirects, forms and a sign-in's pages stay.
        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .formSubmitted || action.request.httpMethod == "POST" { parent.onSubmit() }
            guard !signingIn, action.navigationType == .linkActivated, action.targetFrame?.isMainFrame ?? true,
                  let url = action.request.url, !site.stays(url), url.scheme?.hasPrefix("http") == true,
                  let current = web.url, site.stays(current) else { return decisionHandler(.allow) }
            World.current.open(url)
            decisionHandler(.cancel)
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            parent.find?.changed()
            // Through the identity provider's pages, the bar keeps saying what's going on.
            if parent.standIn == nil, let url = web.url, signingIn || site.isSignIn(url, title: web.title) {
                set(.signIn)
            } else {
                set(.shown)
            }
        }

        func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            fail(error)
        }

        func webView(_ web: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            fail(error)
        }

        private func fail(_ error: any Error) {
            let error = error as NSError
            if signingIn { log("error \(error.code) \(error.localizedDescription)") }
            // A navigation replaced by the next one, or a link sent to the browser, isn't a failure.
            guard error.code != NSURLErrorCancelled, error.code != 102 else { return }
            set(.failed(error.localizedDescription))
        }

        /// WebKit ended the page's process: it loads again once on its own (T-1026).
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
            ends.ended(web, load: { load(web) }, fail: { set(.failed($0)) })
        }

        /// Links that open a new window: the site's pages and a sign-in's load here, others open in the browser.
        func webView(_ web: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = action.request.url else { return nil }
            if signingIn || site.stays(url) {
                web.load(action.request)
            } else {
                World.current.open(url)
            }
            return nil
        }
    }
}

/// Where a signed-in page is.
enum WebLoad: Equatable {
    case loading
    case shown
    /// The site shows its sign-in.
    case signIn
    case failed(String)
}

/// A page whose web process ended (memory pressure, a crash) loads again once on its own; a second end within a minute
/// shows its failure, with Try Again, instead of loading in a loop (T-1026).
struct WebProcessEnds {
    static let failure = "The page quit unexpectedly twice in a minute."
    private var last: Date?

    /// One more end of `web`'s process: it loads again, `load` when it has no page to reload, or `fail` says why.
    mutating func ended(_ web: WKWebView, load: () -> Void, fail: (String) -> Void) {
        let now = Date.now
        defer { last = now }
        let again = last.map { now.timeIntervalSince($0) > 60 } ?? true
        AppLog.write("\(web.url?.host() ?? "a page")'s web process ended: \(again ? "loads again" : "shows its failure")", to: "web.log")
        guard again else { return fail(Self.failure) }
        if let url = web.url, url.scheme?.hasPrefix("http") == true { web.reload() } else { load() }
    }
}
