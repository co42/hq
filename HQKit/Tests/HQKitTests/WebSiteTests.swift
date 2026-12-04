import Foundation
import Testing
@testable import HQKit

struct WebSiteTests {
    let pr = URL(string: "https://github.com/acme/registry/pull/418")!
    let artifact = URL(string: "https://claude.ai/artifact/5d0c2e7a-1f43-4b8e-9a61-3c2d7e8f9a10")!

    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test func eachSiteKeepsItsOwnPagesAndItsSignIns() {
        #expect(WebSite.github.stays(pr))
        #expect(WebSite.github.stays(url("https://gist.github.com/acme/1")))
        #expect(WebSite.github.stays(url("https://raw.githubusercontent.com/acme/registry/main/README.md")))
        #expect(!WebSite.github.stays(url("https://example.com/docs")))
        #expect(!WebSite.github.stays(artifact))
        #expect(WebSite.claude.stays(artifact))
        #expect(WebSite.claude.stays(url("https://accounts.google.com/o/oauth2/auth")))
        #expect(WebSite.claude.stays(url("https://appleid.apple.com/auth/authorize")))
        #expect(!WebSite.claude.stays(pr))
        #expect(WebSite.github.store != WebSite.claude.store)
    }

    @Test func gitHubAsksToSignInOrForSingleSignOn() {
        for path in ["/login", "/session", "/sessions/two-factor", "/orgs/acme/sso"] {
            #expect(WebSite.github.isSignIn(url("https://github.com\(path)"), title: nil), "\(path)")
        }
        #expect(!WebSite.github.isSignIn(pr, title: "Sign in"))
        #expect(!WebSite.github.isSignIn(url("https://sso.example.com/login"), title: nil))
    }

    @Test func claudeAsksToSignInOnItsPagesOrByTheArtifactsTitle() {
        #expect(WebSite.claude.isSignIn(url("https://claude.ai/login"), title: nil))
        #expect(WebSite.claude.isSignIn(url("https://claude.ai/magic-link"), title: nil))
        #expect(WebSite.claude.isSignIn(artifact, title: "Sign in – Claude"))
        #expect(!WebSite.claude.isSignIn(artifact, title: "Retry budget"))
        #expect(!WebSite.claude.isSignIn(url("https://accounts.google.com/login"), title: "Sign in"))
    }

    @Test func gitHubShowsAnyOfItsPagesPastTheSignIn() {
        #expect(WebSite.github.step(url("https://github.com/login"), title: nil, page: pr, signingIn: false) == .signIn)
        #expect(WebSite.github.step(pr, title: nil, page: pr, signingIn: true) == .shown)
        #expect(WebSite.github.step(url("https://github.com/acme/registry"), title: nil, page: pr, signingIn: false) == .shown)
        #expect(WebSite.github.step(url("https://sso.example.com/saml"), title: nil, page: pr, signingIn: true) == .none)
    }

    @Test func claudeGoesBackToTheArtifactOnlyFromItsHomePages() {
        #expect(WebSite.claude.step(artifact, title: "Sign in – Claude", page: artifact, signingIn: false) == .signIn)
        #expect(WebSite.claude.step(artifact, title: "Retry budget", page: artifact, signingIn: false) == .none)
        #expect(WebSite.claude.step(artifact, title: "Retry budget", page: artifact, signingIn: true) == .shown)
        for home in ["https://claude.ai", "https://claude.ai/", "https://claude.ai/new", "https://claude.ai/recents"] {
            #expect(WebSite.claude.step(url(home), title: "Claude", page: artifact, signingIn: true) == .reload, "\(home)")
        }
        #expect(WebSite.claude.step(url("https://claude.ai/new"), title: "Claude", page: artifact, signingIn: false) == .none)
        // The identity provider's callback on claude.ai must finish to set the session.
        #expect(WebSite.claude.step(url("https://claude.ai/api/auth/callback"), title: nil, page: artifact, signingIn: true) == .none)
        #expect(WebSite.claude.step(url("https://accounts.google.com/o/oauth2"), title: nil, page: artifact, signingIn: true) == .none)
    }

    @Test func anArtifactsTitleLosesClaudesName() {
        for title in ["Retry budget | Claude", "Retry budget - Claude", "Retry budget – Claude", "Retry budget — Claude", " Retry budget "] {
            #expect(WebSite.claude.title(artifact, title: title) == "Retry budget", "\(title)")
        }
        for title in ["Claude", "Sign in – Claude", "", nil] {
            #expect(WebSite.claude.title(artifact, title: title) == nil, "\(title ?? "nil")")
        }
        #expect(WebSite.claude.title(url("https://claude.ai/new"), title: "Retry budget | Claude") == nil)
        #expect(WebSite.github.title(pr, title: "Retry budget by acme · Pull Request #418") == nil)
    }
}
