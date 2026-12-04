import Foundation

/// A pull request or an issue, as HQ shows it.
public struct GitHubItem: Sendable, Hashable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable { case pullRequest, issue }
    public enum State: String, Sendable, Codable { case open, draft, merged, closed }
    public enum Review: String, Sendable, Codable { case approved, changesRequested, required, none }
    public enum Checks: String, Sendable, Codable { case passed, failed, running, none }

    /// A review or a comment someone left.
    public struct Activity: Sendable, Hashable, Codable {
        public enum Kind: String, Sendable, Codable { case approved, changesRequested, reviewed, commented }
        public var kind: Kind
        public var author: String
        public var bot: Bool
        public var at: Date
        /// Its first line, if it says something.
        public var text: String?
        /// Its page: the PR's, at the review or comment (T-328).
        public var url: String?

        public init(kind: Kind, author: String, bot: Bool = false, at: Date, text: String? = nil, url: String? = nil) {
            self.kind = kind
            self.author = author
            self.bot = bot
            self.at = at
            self.text = text
            self.url = url
        }

        /// A body's first line; nil when it says nothing.
        static func firstLine(_ body: Any?) -> String? {
            let line = (body as? String)?.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) }
            return line?.isEmpty == false ? line : nil
        }

        /// A bot, by its account's type or its login.
        static func isBot(_ login: String, type: Any?) -> Bool {
            type as? String == "Bot" || login.hasSuffix("[bot]")
        }
    }

    /// How many of its checks passed, failed and still run, every one counted.
    public struct CheckCount: Sendable, Hashable, Codable {
        public var passed = 0
        public var failed = 0
        public var running = 0

        public var total: Int { passed + failed + running }

        /// Failed over running over passed.
        public var state: Checks { failed > 0 ? .failed : running > 0 ? .running : passed > 0 ? .passed : .none }

        mutating func add(_ checks: Checks, _ n: Int) {
            switch checks {
            case .passed: passed += n
            case .failed: failed += n
            case .running: running += n
            case .none: break
            }
        }

        public init(passed: Int = 0, failed: Int = 0, running: Int = 0) {
            self.passed = passed
            self.failed = failed
            self.running = running
        }
    }

    public struct Check: Sendable, Hashable, Codable {
        /// Its job, or a status's context.
        public var name: String
        public var checks: Checks
        public var detail: String?
        /// Its CI, as GitHub names it: the workflow, else the app that ran it, or for a status the app that set it.
        public var workflow: String?

        public init(name: String, checks: Checks, detail: String? = nil, workflow: String? = nil) {
            self.name = name
            self.checks = checks
            self.detail = detail
            self.workflow = workflow
        }
    }

    public var url: String
    public var kind: Kind
    public var number: Int
    /// `owner/name`.
    public var repo: String
    public var title: String
    public var author: String
    public var state: State
    public var updatedAt: Date
    public var headBranch: String?
    /// The branch it merges into: another PR's head when it's stacked on that one.
    public var baseBranch: String?
    public var review: Review
    /// Who approved, or who asked for changes, for "Approved by noor".
    public var reviewers: [String]
    public var checks: Checks
    public var lastCommitAt: Date?
    /// Its last commit: what its checks ran on.
    public var headOid: String?
    /// The user's latest review on it.
    public var myReviewAt: Date?
    /// What the user's latest review said: approved, changes requested, or none (a comment).
    public var myReview: Review = .none
    /// When GitHub last asked the user, or a team of theirs, to review it.
    public var reviewRequestedAt: Date?
    /// GitHub asks the user to review it.
    public var reviewRequested: Bool
    public var mine: Bool
    public var body: String?
    /// All its checks by state, the review checks left out; nil from a cache written before HQ counted them.
    public var checkCount: CheckCount?
    /// Its latest reviews and comments, newest last: what its row counts as new (T-893).
    public var activity: [Activity] = []

    public var id: String { url }

    /// Someone else's PR the user reviewed: GitHub drops their review request once they submit a review.
    public var reviewedByMe: Bool { myReviewAt != nil && !mine }

    /// Approved, by its reviews or by the user: their review is done.
    public var approved: Bool { review == .approved || myReview == .approved }

    /// When its review was asked of the user, else when they reviewed it, else its last update.
    public var reviewAskedAt: Date { reviewRequestedAt ?? myReviewAt ?? updatedAt }

    /// "registry #418".
    public var reference: String { "\(repo.split(separator: "/").last.map(String.init) ?? repo) #\(number)" }

    public init(url: String, kind: Kind, number: Int, repo: String, title: String, author: String, state: State,
                updatedAt: Date, headBranch: String? = nil, baseBranch: String? = nil, review: Review = .none, reviewers: [String] = [],
                checks: Checks = .none, lastCommitAt: Date? = nil, myReviewAt: Date? = nil,
                reviewRequested: Bool = false, mine: Bool = false, body: String? = nil) {
        self.url = url
        self.kind = kind
        self.number = number
        self.repo = repo
        self.title = title
        self.author = author
        self.state = state
        self.updatedAt = updatedAt
        self.headBranch = headBranch
        self.baseBranch = baseBranch
        self.review = review
        self.reviewers = reviewers
        self.checks = checks
        self.lastCommitAt = lastCommitAt
        self.myReviewAt = myReviewAt
        self.reviewRequested = reviewRequested
        self.mine = mine
        self.body = body
    }

    /// Waits for the user's review: requested, open, and not reviewed since the last commit or the last time their review
    /// was asked.
    public var waitsForReview: Bool {
        guard reviewRequested, state == .open || state == .draft else { return false }
        let since = max(lastCommitAt ?? .distantPast, reviewRequestedAt ?? .distantPast)
        if let mine = myReviewAt, mine >= since { return false }
        return true
    }
}

extension GitHubItem {
    /// A list's PRs with each stack together (DESIGN.md §6): a stack is the PRs of one repository whose base branch is
    /// another's head, its base (merges first) on top, then each PR stacked on it, depth first. A stack sits where its
    /// first PR in `items` sat; a PR on no other is a stack of one.
    public static func stacks(_ items: [GitHubItem]) -> [[GitHubItem]] {
        struct Branch: Hashable { let repo: String, name: String }
        var byHead: [Branch: Int] = [:]
        for (index, item) in items.enumerated() {
            if let head = item.headBranch, byHead[Branch(repo: item.repo, name: head)] == nil { byHead[Branch(repo: item.repo, name: head)] = index }
        }
        func parent(_ index: Int) -> Int? {
            let item = items[index]
            guard let base = item.baseBranch, let found = byHead[Branch(repo: item.repo, name: base)], found != index else { return nil }
            return found
        }
        var children: [Int: [Int]] = [:]
        var roots: [Int] = []
        for index in items.indices {
            if let up = parent(index) { children[up, default: []].append(index) } else { roots.append(index) }
        }
        var placed = Set<Int>()
        func walk(_ index: Int) -> [Int] {
            guard placed.insert(index).inserted else { return [] }
            let below = (children[index] ?? []).sorted { items[$0].number < items[$1].number }
            return [index] + below.flatMap(walk)
        }
        var groups = roots.map(walk)
        // A loop of bases has no root: each of its PRs stands alone.
        groups += items.indices.filter { !placed.contains($0) }.map { [$0] }
        return groups.sorted { $0.min()! < $1.min()! }.map { $0.map { items[$0] } }
    }

    /// The PR of `stack` this one is stacked on, for "on #80".
    public func stacked(in stack: [GitHubItem]) -> GitHubItem? {
        guard let base = baseBranch else { return nil }
        return stack.first { $0.url != url && $0.repo == repo && $0.headBranch == base }
    }
}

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
