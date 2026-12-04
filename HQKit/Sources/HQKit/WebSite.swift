import Foundation

/// A site whose pages HQ shows with a sign-in of its own (T-1077): which pages stay in HQ, which ask to sign in, and what a
/// page change means while one loads or the user signs in.
public enum WebSite: Sendable {
    /// Pull requests and issues on github.com.
    case github
    /// Artifacts on claude.ai.
    case claude

    /// What a page change means.
    public enum Step: Equatable, Sendable {
        case signIn, shown
        /// Signed in, but the site lost the way back: load the page again.
        case reload
        case none
    }

    /// Its cookie store, apart from the browser's: one sign-in lasts.
    public var store: UUID {
        switch self {
        case .github: UUID(uuidString: "0C4E8D7A-58B1-4F0E-A6D2-91B7E3C5A4F8")!
        case .claude: UUID(uuidString: "6F1B3C2A-1D7E-4B1C-9C55-2E1A7B0C4D21")!
        }
    }

    /// The log its sign-in steps go to, host and path only, to see where one stops.
    public var log: String {
        switch self {
        case .github: "github-sign-in.log"
        case .claude: "claude-sign-in.log"
        }
    }

    /// The site's pages, and for claude.ai the pages its sign-in goes through: a link to one loads in HQ.
    public func stays(_ url: URL) -> Bool {
        guard let host = url.host() else { return false }
        switch self {
        case .github:
            return host == "github.com" || host.hasSuffix(".github.com") || host.hasSuffix(".githubusercontent.com")
        case .claude:
            return ["claude.ai", "accounts.google.com", "appleid.apple.com"].contains(host) || host.hasSuffix(".claude.ai")
        }
    }

    /// The site asks the user to sign in: GitHub's sign-in or an organization's single sign-on; claude.ai's sign-in, which
    /// signed out an artifact's own address shows as "Sign in to view this page", titled "Sign in – Claude".
    public func isSignIn(_ url: URL, title: String?) -> Bool {
        let path = url.path()
        switch self {
        case .github:
            guard url.host() == "github.com" else { return false }
            return path.hasPrefix("/login") || path.hasPrefix("/session") || path.hasPrefix("/sessions") || path.contains("/sso")
        case .claude:
            guard url.host() == "claude.ai" else { return false }
            return path.hasPrefix("/login") || path.hasPrefix("/magic-link") || (title ?? "").hasPrefix("Sign in")
        }
    }

    /// What a page change means. GitHub moves between its pages without a navigation: any page of its own past the sign-in
    /// shows. On claude.ai only its home pages send the user back to the artifact: any other page on the way may be the
    /// identity provider's callback, which must finish to set the session.
    public func step(_ url: URL, title: String?, page: URL, signingIn: Bool) -> Step {
        if isSignIn(url, title: title) { return .signIn }
        switch self {
        case .github:
            return url.host() == "github.com" ? .shown : .none
        case .claude:
            guard signingIn, url.host() == page.host() else { return .none }
            if url.path() == page.path() { return .shown }
            return Self.isClaudeHome(url) ? .reload : .none
        }
    }

    /// The page's own title, the one HQ lists it by: an artifact's, without claude.ai's name; nil elsewhere.
    public func title(_ url: URL, title: String?) -> String? {
        guard self == .claude, url.path().contains("/artifact") else { return nil }
        return Self.artifactTitle(title)
    }

    /// An artifact page's title without claude.ai's name; nil for claude.ai's own pages ("Claude", sign-in).
    static func artifactTitle(_ title: String?) -> String? {
        var text = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" | Claude", " - Claude", " – Claude", " — Claude"] where text.hasSuffix(suffix) { text.removeLast(suffix.count) }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text != "Claude", !text.hasPrefix("Sign in") else { return nil }
        return text
    }

    static func isClaudeHome(_ url: URL) -> Bool {
        url.host() == "claude.ai" && ["", "/", "/new", "/recents"].contains(url.path())
    }
}
