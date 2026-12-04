import Foundation
@testable import HQKit
import HQKitTestSupport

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

/// A folder of temporary files for one test, removed when its body returns.
struct Scratch {
    let folder: URL

    static func with<T>(_ body: (Scratch) throws -> T) throws -> T {
        let scratch = Scratch(folder: FileManager.default.temporaryDirectory.appending(path: "hq-test-\(UUID().uuidString)"))
        try FileManager.default.createDirectory(at: scratch.folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch.folder) }
        return try body(scratch)
    }

    /// A new file holding `text`: its path.
    func file(_ text: String, ext: String = "txt") throws -> String {
        try write(text, to: "\(UUID().uuidString).\(ext)").path
    }

    /// Writes `text` at `path` in the folder, making the folders on the way.
    @discardableResult
    func write(_ text: String, to path: String) throws -> URL {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
