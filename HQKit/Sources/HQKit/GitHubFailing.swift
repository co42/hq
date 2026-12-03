import Foundation

/// A PR's failing checks on one commit, each with its CI and job (T-870).
public struct FailingChecks: Sendable, Hashable, Codable {
    /// The commit they failed on: a new one asks again.
    public var oid: String
    public var checks: [GitHubItem.Check]

    public init(oid: String, checks: [GitHubItem.Check]) {
        self.oid = oid
        self.checks = checks
    }
}

extension GitHubQuery {
    /// PRs asked per failing-checks request, each poll: one point.
    public static let failingPerRequest = 20

    /// The PRs whose failing checks to ask: failed on a commit not read yet, open and draft ones first (the rows show
    /// them), at most `failingPerRequest`.
    public static func pickFailing(_ items: [GitHubItem], known: [String: FailingChecks]) -> [String] {
        let unread = items.filter { item in
            guard item.checks == .failed, let oid = item.headOid else { return false }
            return known[item.url]?.oid != oid
        }
        let ended: Set<GitHubItem.State> = [.merged, .closed]
        return Array((unread.filter { !ended.contains($0.state) } + unread.filter { ended.contains($0.state) }).map(\.url).prefix(failingPerRequest))
    }

    /// Each PR's last commit's first 100 checks, with their CI: GitHub can't filter them by state.
    public static func failingQuery(_ urls: [String]) -> String {
        let fields = urls.prefix(failingPerRequest).enumerated().map { index, url in
            "  f\(index): resource(url: \(quoted(url))) { __typename ... on PullRequest { url commits(last: 1) { nodes { commit { oid "
                + "statusCheckRollup { contexts(first: 100) { nodes { __typename "
                + "... on CheckRun { name conclusion status checkSuite { app { name } workflowRun { workflow { name } } } } "
                + "... on StatusContext { context state creator { login } } } } } } } } } }"
        }.joined(separator: "\n")
        return "query {\n  rateLimit { cost }\n\(fields)\n}"
    }

    /// What `failingQuery` answered, by PR: its commit and the checks that failed on it, review checks left out.
    public static func parseFailing(_ data: Data, urls: [String]) -> [String: FailingChecks] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["data"] as? [String: Any] else { return [:] }
        var found: [String: FailingChecks] = [:]
        for index in urls.prefix(failingPerRequest).indices {
            guard let node = body["f\(index)"] as? [String: Any], let url = node["url"] as? String,
                  let commit = (((node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]])?.first?["commit"]) as? [String: Any],
                  let oid = commit["oid"] as? String else { continue }
            let contexts = (((commit["statusCheckRollup"] as? [String: Any])?["contexts"] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
            found[url] = FailingChecks(oid: oid, checks: contexts.compactMap(check).filter { $0.checks == .failed })
        }
        return found
    }

    /// A check run or a status, read: its state, its CI when asked; nil for a review check.
    static func check(_ context: [String: Any]) -> GitHubItem.Check? {
        let found: GitHubItem.Check
        if let name = context["name"] as? String {
            let status = (context["status"] as? String ?? "").uppercased()
            let conclusion = (context["conclusion"] as? String ?? "").uppercased()
            let value: GitHubItem.Checks = status != "COMPLETED" ? .running
                : ["SUCCESS", "NEUTRAL", "SKIPPED"].contains(conclusion) ? .passed : .failed
            let suite = context["checkSuite"] as? [String: Any]
            let workflow = ((suite?["workflowRun"] as? [String: Any])?["workflow"] as? [String: Any])?["name"] as? String
            found = GitHubItem.Check(name: name, checks: value, workflow: workflow ?? (suite?["app"] as? [String: Any])?["name"] as? String)
        } else if let name = context["context"] as? String {
            let creator = (context["creator"] as? [String: Any])?["login"] as? String
            found = GitHubItem.Check(name: name, checks: checks(context["state"] as? String), workflow: creator.map(app))
        } else {
            return nil
        }
        return reviewChecks.contains(found.name) ? nil : found
    }

    /// A status's setter as its app is called: `vercel[bot]` is Vercel's.
    static func app(_ login: String) -> String {
        login.hasSuffix("[bot]") ? String(login.dropLast(5)).capitalized : login
    }
}
