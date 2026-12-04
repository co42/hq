import AppKit
import HQKit

/// Polls GitHub for the user's pull requests and the items their tasks and sessions link (PLAN.md §5).
/// Read-only. The token comes from `gh auth token` and stays in memory. Test runs read the
/// fixture and never reach the network.
@MainActor
final class GitHubService {
    private weak var model: AppModel?
    private var token: String?
    private var timer: Task<Void, Never>?
    private var failures = 0
    /// When a poll last started: HQ back in front asks again only a minute later.
    private var lastAttempt: Date?
    /// GitHub's rate limit is nearly spent, or it said to wait: no poll before this. The Refresh button says so.
    private var limitedUntil: Date? {
        didSet { model?.githubLimitedUntil = limitedUntil }
    }
    /// What the last poll or change check saw of the searches: a change check that sees otherwise polls at once.
    private var changeSignature: String?
    private var checker: Task<Void, Never>?
    /// `/notifications`' ETag, as last read: a 304 to it costs no REST request.
    private var threadsTag: String?
    /// When each linked URL was last asked about: the ones past the limit take turns.
    private var asked: [String: Date] = [:]
    /// `gh auth token` failed this many times in a row: once can be a slow start, twice is signed out.
    private var tokenFailures = 0
    /// `gh` was looked for: polls before that would find it missing.
    private var searched = false
    private var polling = false {
        didSet { model?.githubPolling = polling }
    }
    private var observers: [NSObjectProtocol] = []
    /// Test runs and `HQ_GITHUB=fixtures`. A preview asks GitHub, read-only, with `HQ_GITHUB=live` (tools/preview.sh): its
    /// cache stays in its own store's folder.
    static var usesFixtures: Bool { !asksGitHub }

    static var asksGitHub: Bool {
        let mode = ProcessInfo.processInfo.environment["HQ_GITHUB"]
        return mode == "live" || (!Store.isOverridden && mode != "fixtures")
    }

    init(model: AppModel) {
        self.model = model
        // A perf run on copies of the user's data (tools/perf.sh): their last answer, never asked again.
        if ProcessInfo.processInfo.environment["HQ_GITHUB"] == "cache", Store.isOverridden { model.github = Self.loadCache(); return }
        if Self.usesFixtures { return }
        model.github = Self.loadCache()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollOnReturn() }
        })
        // The window back on screen after a while away: ask now (T-366).
        observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
            let sender = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, let window = self.model?.window, sender == ObjectIdentifier(window), self.onScreen else { return }
                self.pollOnReturn()
            }
        })
        Task { [weak self] in
            await self?.findGH()
            self?.poll()
        }
        checker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(GitHubPoll.changeCheck))
                guard let self else { return }
                await self.checkForChanges()
            }
        }
    }

    /// The fixture's poll, its dates moved to now (seed data and test runs).
    static func fixture(now: Date = .now) -> GitHubSnapshot? {
        guard var snapshot = try? GitHubQuery.parse([GitHubFixture.poll], linked: GitHubFixture.linked, now: now) else { return nil }
        let shift = now.timeIntervalSince(GitHubFixture.reference)
        snapshot.items = snapshot.items.map { item in
            var moved = item
            moved.updatedAt += shift
            moved.lastCommitAt = moved.lastCommitAt.map { $0 + shift }
            moved.myReviewAt = moved.myReviewAt.map { $0 + shift }
            moved.reviewRequestedAt = moved.reviewRequestedAt.map { $0 + shift }
            return moved
        }
        return snapshot
    }

    // MARK: Polling

    /// Polls now, then every two minutes while HQ's window is on screen, in front or beside another app, and every five
    /// otherwise; slower after errors (T-366: the user keeps HQ beside Ghostty).
    func poll() {
        guard !Self.usesFixtures, searched, !polling else { return }
        polling = true
        lastAttempt = .now
        timer?.cancel()
        Task {
            let again = await fetch()
            polling = false
            if again { pollSoon() } else { schedule() }
        }
    }

    /// HQ in front again, or back on screen: asks only when the last try is a minute old and nothing fails or limits it.
    private func pollOnReturn() {
        guard GitHubPoll.asksOnReturn(lastAttempt: lastAttempt, failures: failures, limitedUntil: limitedUntil, now: .now) else { return }
        poll()
    }

    /// The window shows, at least partly: the user may be looking at the PRs.
    private var onScreen: Bool {
        guard let window = model?.window else { return NSApp.isActive }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    /// In 5 s, unless GitHub fails or limits: then the back-off's retry stands.
    func pollSoon() {
        guard !Self.usesFixtures, failures == 0 || tokenFailures > 0, (limitedUntil ?? .distantPast) <= .now else { return }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.poll() }
        }
    }

    /// Between polls while HQ is on screen: its searches' PRs, when each changed and its checks' state (1 point), and
    /// whether `/notifications` changed (a 304 is free). Anything moved: a poll at once.
    private func checkForChanges() async {
        guard let token, onScreen, !polling, failures == 0, (limitedUntil ?? .distantPast) <= .now,
              let lastAttempt, Date.now.timeIntervalSince(lastAttempt) >= GitHubPoll.changeCheck else { return }
        async let threads = threadsMoved(token: token)
        guard let (data, until) = try? await Self.post(GitHubQuery.changeQuery, token: token) else { return }
        limitedUntil = until
        let signature = GitHubQuery.changeSignature([data])
        let moved = signature != nil && changeSignature != nil && signature != changeSignature
        let notified = await threads
        if let signature { changeSignature = signature }
        guard moved || notified, !polling else { return }
        NSLog("HQ: GitHub moved (%@): polling now", moved ? "pull requests" : "notifications")
        poll()
    }

    private func schedule() {
        let delay = GitHubPoll.delay(onScreen: onScreen, failures: failures, limitedUntil: limitedUntil, now: .now)
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.poll() }
        }
    }

    /// True: ask again in a few seconds.
    private func fetch() async -> Bool {
        guard let model else { return false }
        if token == nil { token = await Self.readToken(gh: model.setup.ghPath) }
        guard let token else {
            guard model.setup.ghPath != nil else {
                set(.githubMissing)
                failures += 1
                return false
            }
            // `gh` can fail for a moment as HQ starts: signed out only when it fails again a few seconds later.
            tokenFailures += 1
            if tokenFailures == 1 { return true }
            set(.githubSignedOut)
            failures += 1
            return false
        }
        tokenFailures = 0
        let links = model.githubLinks()
        let previous = model.github
        let known = Dictionary((previous?.items ?? []).map { ($0.url, $0.state) }, uniquingKeysWith: { first, _ in first })
        let start = Date.now
        let linked = GitHubQuery.pick(fresh: links.fresh, rest: links.rest, known: known, asked: asked, now: start)
        let left = Set(links.fresh + links.rest).subtracting(linked)
        do {
            // All or nothing: a missing answer would drop its PRs, or their review requests.
            let answers = try await withThrowingTaskGroup(of: (Data, Date?).self) { group in
                for query in GitHubQuery.queries(linked: linked) {
                    group.addTask { try await Self.post(query, token: token) }
                }
                var answers: [(Data, Date?)] = []
                for try await answer in group { answers.append(answer) }
                return answers
            }
            limitedUntil = answers.compactMap(\.1).max()
            if let limitedUntil { NSLog("HQ: GitHub's rate limit is nearly spent: next poll after %@", limitedUntil.formatted(.iso8601)) }
            // Read and compared off the main thread; the cache is written there too.
            let cache = Self.cacheURL
            let (snapshot, changed, signature, points) = try await Task.detached {
                let data = answers.map(\.0)
                var snapshot = try GitHubQuery.parse(data, linked: linked)
                snapshot.keep(left, from: previous)
                snapshot.threads = previous?.threads
                let changed = snapshot.viewer != previous?.viewer || snapshot.items != previous?.items
                if changed { Self.saveCache(snapshot, to: cache) }
                return (snapshot, changed, GitHubQuery.changeSignature(data), data.map(GitHubQuery.cost).reduce(0, +))
            }.value
            changeSignature = signature
            NSLog("HQ: GitHub poll: %d points, %d KB, %.1f s", points, answers.map(\.0.count).reduce(0, +) / 1024, Date.now.timeIntervalSince(start))
            failures = 0
            for url in linked { asked[url] = start }
            asked = asked.filter { left.contains($0.key) || linked.contains($0.key) }
            if changed { apply(snapshot) }
            // A poll that changed nothing leaves the page alone: only the Refresh button's tooltip says when.
            model.githubAnswered = snapshot.fetchedAt
            set(nil)
            await fetchFailing(snapshot, token: token)
            await fetchThreads(token: token)
        } catch PollError.signedOut {
            // A rotated token: ask gh once more next time.
            self.token = nil
            set(.githubSignedOut)
            failures += 1
        } catch {
            if case PollError.status(_, _, let until?) = error { limitedUntil = until }
            NSLog("HQ: GitHub poll failed: %@", String(describing: error))
            failures += 1
            if failures >= 3 { set(.githubFailing) }
        }
        return false
    }

    private enum PollError: Error, CustomStringConvertible {
        case signedOut
        /// Its status, what GitHub said unless it's an HTML error page, and until when it said to wait.
        case status(Int, String, Date?)

        var description: String {
            switch self {
            case .signedOut: "HTTP 401"
            case let .status(code, said, _): said.isEmpty ? "HTTP \(code)" : "HTTP \(code): \(said)"
            }
        }
    }

    /// One of the poll's GraphQL requests: its answer when GitHub says 200, and until when its rate limit says to wait.
    nonisolated private static func post(_ query: String, token: String) async throws -> (Data, Date?) {
        var request = URLRequest(url: URL(string: "https://api.github.com/graphql")!)
        request.httpMethod = "POST"
        request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("HQ (macOS)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query])
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        var headers: [String: String] = [:]
        for name in ["retry-after", "x-ratelimit-remaining", "x-ratelimit-reset"] { headers[name] = http?.value(forHTTPHeaderField: name) }
        let until = GitHubPoll.limitedUntil(status: status, headers: headers, now: .now)
        if status == 401 { throw PollError.signedOut }
        guard status == 200 else {
            let text = String(decoding: data.prefix(200), as: UTF8.self)
            throw PollError.status(status, text.hasPrefix("<") ? "" : text, until)
        }
        return (data, until)
    }

    /// The page shows it; what's new on each PR is counted from its read mark (T-893); a review newly asked has a banner.
    func apply(_ snapshot: GitHubSnapshot) {
        guard let model else { return }
        model.github = snapshot
        model.setup.githubAccount = snapshot.viewer
        // Until `/notifications` first answers, what's unread there isn't known: marks wait for it.
        if snapshot.threads != nil { model.seedReadMarks() }
        model.bannerNewReviews()
    }

    /// The failing checks of PRs that failed on a commit not read yet: one request, one point; nothing when none did.
    private func fetchFailing(_ snapshot: GitHubSnapshot, token: String) async {
        guard let model else { return }
        let urls = GitHubQuery.pickFailing(snapshot.items, known: model.githubFailing)
        let shown = Set(snapshot.items.map(\.url))
        var failing = model.githubFailing.filter { shown.contains($0.key) }
        if !urls.isEmpty {
            do {
                let (data, until) = try await Self.post(GitHubQuery.failingQuery(urls), token: token)
                if let until { limitedUntil = max(limitedUntil ?? until, until) }
                let read = GitHubQuery.parseFailing(data, urls: urls)
                failing.merge(read) { _, new in new }
                NSLog("HQ: GitHub failing checks: %d PRs, %d read, %d points", urls.count, read.count, GitHubQuery.cost(data))
            } catch {
                NSLog("HQ: GitHub failing checks failed for %d PRs: %@", urls.count, String(describing: error))
            }
        }
        if failing != model.githubFailing { model.githubFailing = failing }
    }

    /// GitHub's unread threads the user takes part in, within the lookback (T-893): one gone from the list was read on
    /// github.com; a mention or a reply on an issue keeps the comment that made it unread, which the PR query can't ask.
    private func fetchThreads(token: String) async {
        guard let model else { return }
        let floor = model.githubFloor()
        guard let url = threadsURL(floor: floor) else { return }
        let answer = await get(url, token: token, tag: threadsTag)
        guard answer.status == 200, let data = answer.data else { return }
        threadsTag = answer.tag
        let known = Dictionary((model.github?.threads ?? []).map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        var threads: [GitHubThreads.Thread] = []
        for var thread in GitHubThreads.parse(data) where thread.updatedAt > floor {
            if let old = known[thread.url], old.updatedAt == thread.updatedAt {
                thread.latest = old.latest
            } else if thread.asksTheUser, thread.url.contains("/issues/"), let link = thread.latestComment.flatMap(URL.init(string:)),
                      let body = await get(link, token: token), let said = GitHubThreads.comment(body) {
                thread.latest = .init(kind: .commented, author: said.author, bot: said.bot, at: thread.updatedAt, text: said.text, url: said.url)
            }
            threads.append(thread)
        }
        model.noteThreads(threads)
        if let snapshot = model.github {
            let cache = Self.cacheURL
            Task.detached { Self.saveCache(snapshot, to: cache) }
        }
    }

    /// The threads the user takes part in, updated since `floor`.
    private func threadsURL(floor: Date) -> URL? {
        var components = URLComponents(string: "https://api.github.com/notifications")
        components?.queryItems = [.init(name: "participating", value: "true"), .init(name: "since", value: floor.formatted(.iso8601))]
        return components?.url
    }

    /// Whether `/notifications` changed since the last poll read it: asked with its ETag, a 304 costs nothing. The
    /// poll reads it, so the ETag stays the poll's.
    private func threadsMoved(token: String) async -> Bool {
        guard let threadsTag, let model, let url = threadsURL(floor: model.githubFloor()) else { return false }
        return await get(url, token: token, tag: threadsTag).status == 200
    }

    private func get(_ url: URL, token: String) async -> Data? {
        let answer = await get(url, token: token, tag: nil)
        return answer.status == 200 ? answer.data : nil
    }

    /// A REST GET; with `tag`, GitHub answers 304 when nothing changed.
    private func get(_ url: URL, token: String, tag: String?) async -> (status: Int, data: Data?, tag: String?) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("HQ (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        if let tag { request.setValue(tag, forHTTPHeaderField: "If-None-Match") }
        request.timeoutInterval = 20
        guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { return (0, nil, nil) }
        return (http.statusCode, data, http.value(forHTTPHeaderField: "ETag"))
    }

    private func set(_ problem: Problem?) {
        guard let model else { return }
        let github: [Problem] = [.githubSignedOut, .githubMissing, .githubFailing]
        if let problem {
            // Ghostty and the plugin come first; a GitHub problem never hides them.
            if model.problem == nil || github.contains(model.problem!) { model.problem = problem }
        } else if let current = model.problem, github.contains(current) {
            model.problem = nil
        }
    }

    // MARK: gh

    /// Finds `gh` with the login shell's PATH, once.
    private func findGH() async {
        let path = await Task.detached { () -> String? in
            for candidate in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"] where FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
            let found = Self.run("/bin/zsh", ["-lc", "command -v gh"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
            return found.hasPrefix("/") ? found : nil
        }.value
        model?.setup.ghPath = path
        searched = true
    }

    nonisolated private static func readToken(gh: String?) async -> String? {
        guard let gh else { return nil }
        return await Task.detached {
            let result = run(gh, ["auth", "token"])
            let token = result.out.trimmingCharacters(in: .whitespacesAndNewlines)
            guard token.isEmpty || token.contains(" ") else { return token }
            NSLog("HQ: gh auth token failed: %@", result.error.trimmingCharacters(in: .whitespacesAndNewlines))
            return nil
        }.value
    }

    /// The tool's output when it succeeds, and what it said on stderr.
    nonisolated private static func run(_ tool: String, _ arguments: [String]) -> (out: String, error: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        let errors = Pipe()
        process.standardOutput = pipe
        process.standardError = errors
        do { try process.run() } catch { return ("", error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let said = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : "", String(decoding: said, as: UTF8.self))
    }

    // MARK: Cache

    private static var cacheURL: URL { Store.directory.appending(path: "github.json") }

    private static func loadCache() -> GitHubSnapshot? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil } // io: ok HQ's own cache, once at launch
        return try? JSONDecoder().decode(GitHubSnapshot.self, from: data)
    }

    nonisolated private static func saveCache(_ snapshot: GitHubSnapshot, to url: URL) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

extension AppModel {
    /// Every PR or issue linked, each once, newest first: `fresh` from the modal, open tasks, live sessions and GitHub's
    /// unread mentions and replies, `rest` from done tasks and closed sessions.
    func githubLinks() -> (fresh: [String], rest: [String]) {
        let newest = tasks.sorted { $0.modified > $1.modified }
        let open = newest.filter { $0.status != .done }.flatMap(\.links).map(\.absoluteString)
        let done = newest.filter { $0.status == .done }.flatMap(\.links).map(\.absoluteString)
        let live = sessions.filter(\.onGrid).flatMap(\.links)
        let closed = sessions.filter { !$0.onGrid }.sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }.flatMap(\.links)
        let threads = (github?.threads ?? []).filter(\.asksTheUser).sorted { $0.updatedAt > $1.updatedAt }.map(\.url)
        var seen = Set<String>()
        let fresh = (modalGitHubURLs + open + live + threads).filter { GitHubLinks.isItem($0) && seen.insert($0).inserted }
        let rest = (done + closed).filter { GitHubLinks.isItem($0) && seen.insert($0).inserted }
        return (fresh, rest)
    }

    /// A session printed a PR URL: ask GitHub soon.
    func pollGitHubSoon() {
        githubAsks += 1
        gitHubService?.pollSoon()
    }

    /// Refresh in the PR section: ask GitHub now.
    func refreshGitHub() { gitHubService?.poll() }

    /// Link to Task… / Link to Session… in a PR's modal.
    func link(pullRequest url: String, session id: String) {
        guard var item = session(id), !item.links.contains(url) else { return }
        item.links.append(url)
        put(item)
        registerUndo("Link to Session") { model in
            guard var item = model.session(id) else { return }
            item.links.removeAll { $0 == url }
            model.put(item)
        }
    }

    /// `hq session unlink`: the PR off the session's links.
    func unlink(pullRequest url: String, session id: String) {
        guard var item = session(id), item.links.contains(url) else { return }
        item.links.removeAll { $0 == url }
        put(item)
    }
}

extension AppModel {
    /// The PRs and issues open in the modal or under it: the poll keeps asking for them.
    var modalGitHubURLs: [String] {
        ([modal].compactMap(\.self) + modalStack).compactMap { if case .github(let url) = $0 { url } else { nil } }
    }
}

extension AppModel {
    /// A PR's checks and review in lines, the same on its chip, its pill and its checks glyph (T-945):
    /// "Checks failed: 3 of 12", each failing job, then "Approved by noor". An issue, its state.
    func prDetails(_ item: GitHubItem) -> String {
        guard item.kind == .pullRequest else { return reviewText(item) }
        return ChecksGlyph.help(item, failing: failingChecks(item)) + "\n" + reviewHelp(item)
    }
}
