import Foundation
@testable import HQKit

/// The user's calendar, in Paris.
let paris: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
}()

extension GitHubFixture {
    /// The fixture poll, read as the app reads it.
    static func snapshot() throws -> GitHubSnapshot {
        try GitHubQuery.parse([poll], linked: linked, now: reference)
    }
}

extension GitHubItem {
    /// A pull request with only what a test sets.
    static func pr(_ number: Int, repo: String = "a/b", state: State = .open, head: String? = nil, base: String? = nil,
                   checks: Checks = .none, at: Date = .now) -> GitHubItem {
        GitHubItem(url: "https://github.com/\(repo)/pull/\(number)", kind: .pullRequest, number: number, repo: repo, title: "PR \(number)",
                   author: "alex", state: state, updatedAt: at, headBranch: head, baseBranch: base, checks: checks)
    }
}

/// A pull request node as GitHub answers it: `extra` over its address, number, title, author and repository.
func prNode(_ number: Int, repo: String = "a/b", author: String = "alex", extra: [String: Any] = [:]) -> [String: Any] {
    let node: [String: Any] = ["__typename": "PullRequest", "url": "https://github.com/\(repo)/pull/\(number)", "number": number,
                               "title": "PR \(number)", "author": ["login": author], "repository": ["nameWithOwner": repo]]
    return node.merging(extra) { _, new in new }
}

/// A GraphQL answer to a poll: `data` as GitHub wraps it.
func answer(_ data: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["data": data])
}
