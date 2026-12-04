import Foundation

/// How PRs and issues attach to sessions and tasks.
public enum GitHubLinks {
    /// Pull request and issue URLs in text, such as `gh pr create`'s output.
    public static func urls(in text: String) -> [String] {
        var seen = Set<String>()
        return text.matches(of: pattern).map { String($0.0) }.filter { seen.insert($0).inserted }
    }

    /// True for a GitHub pull request or issue URL.
    public static func isItem(_ url: String) -> Bool {
        url.wholeMatch(of: pattern) != nil
    }

    /// A PR's own address from one as copied (`/files`, `/commits`, a `?` or `#` tail): nil for an issue or anything else.
    public static func pullRequestURL(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).prefixMatch(of: pullRequestPattern).map { String($0.0) }
    }

    /// A PR whose head branch and repository are the session's.
    public static func matches(_ item: GitHubItem, branch: String, origin: String?) -> Bool {
        guard item.kind == .pullRequest, let head = item.headBranch, !branch.isEmpty, head == branch,
              let origin, !origin.isEmpty else { return false }
        return item.repo.caseInsensitiveCompare(origin) == .orderedSame
    }

    nonisolated(unsafe) private static let pullRequestPattern = /https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/pull\/\d+(?=[\/?#]|$)/
    nonisolated(unsafe) private static let pattern = /https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/(?:pull|issues)\/\d+/
}
