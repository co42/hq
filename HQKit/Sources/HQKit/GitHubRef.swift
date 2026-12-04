import Foundation

/// A pull request or an issue, read from any of the addresses GitHub gives it.
public struct GitHubRef: Sendable, Hashable {
    public var owner: String
    public var repo: String
    public var number: Int
    public var kind: GitHubItem.Kind

    public init(owner: String, repo: String, number: Int, kind: GitHubItem.Kind) {
        self.owner = owner
        self.repo = repo
        self.number = number
        self.kind = kind
    }

    /// `https://github.com/acme/registry/pull/418`, with or without a tail (`/files`, a `?` or `#`).
    public init?(url text: String) {
        guard let match = text.prefixMatch(of: Self.link), let number = Int(match.output.4),
              text[match.range.upperBound...].first.map({ "/?#".contains($0) }) ?? true else { return nil }
        self.init(owner: String(match.output.1), repo: String(match.output.2), number: number,
                  kind: match.output.3 == "pull" ? .pullRequest : .issue)
    }

    /// `https://api.github.com/repos/acme/registry/pulls/418`.
    public init?(api: String) {
        guard api.hasPrefix(Self.api) else { return nil }
        let parts = api.dropFirst(Self.api.count).split(separator: "/")
        guard parts.count == 4, ["pulls", "issues"].contains(parts[2]), let number = Int(parts[3]) else { return nil }
        self.init(owner: String(parts[0]), repo: String(parts[1]), number: number, kind: parts[2] == "pulls" ? .pullRequest : .issue)
    }

    /// Its page, without a tail.
    public var url: String { "https://github.com/\(owner)/\(repo)/\(kind == .pullRequest ? "pull" : "issues")/\(number)" }

    /// `acme/registry#418`.
    public var key: String { "\(owner)/\(repo)#\(number)" }

    /// `owner/name` from a repository's address as git or a person writes it: `git@github.com:acme/registry.git`,
    /// `https://github.com/acme/registry`, `github.com/acme/registry`, `acme/registry`; nil without both parts.
    public static func repository(_ text: String) -> String? {
        var name = Substring(text.trimmingCharacters(in: .whitespaces))
        if let host = name.range(of: "github.com") { name = name[host.upperBound...].drop { $0 == ":" || $0 == "/" } }
        if name.hasSuffix(".git") { name = name.dropLast(4) }
        let parts = name.split(separator: "/").prefix(2)
        return parts.count == 2 ? parts.joined(separator: "/") : nil
    }

    private static let api = "https://api.github.com/repos/"
    nonisolated(unsafe) static let link = /https:\/\/github\.com\/([\w.-]+)\/([\w.-]+)\/(pull|issues)\/(\d+)/
}

/// How PRs and issues attach to sessions and tasks.
public enum GitHubLinks {
    /// Pull request and issue URLs in text, such as `gh pr create`'s output.
    public static func urls(in text: String) -> [String] {
        var seen = Set<String>()
        return text.matches(of: GitHubRef.link).map { String($0.0) }.filter { seen.insert($0).inserted }
    }

    /// True for a GitHub pull request or issue URL.
    public static func isItem(_ url: String) -> Bool {
        GitHubRef(url: url)?.url == url
    }

    /// A PR's own address from one as copied (`/files`, `/commits`, a `?` or `#` tail): nil for an issue or anything else.
    public static func pullRequestURL(_ text: String) -> String? {
        GitHubRef(url: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.kind == .pullRequest ? $0.url : nil }
    }

    /// A PR whose head branch and repository are the session's.
    public static func matches(_ item: GitHubItem, branch: String, origin: String?) -> Bool {
        guard item.kind == .pullRequest, let head = item.headBranch, !branch.isEmpty, head == branch,
              let origin, !origin.isEmpty else { return false }
        return item.repo.caseInsensitiveCompare(origin) == .orderedSame
    }
}
