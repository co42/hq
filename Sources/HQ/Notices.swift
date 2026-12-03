import AppKit
import HQKit
import UniformTypeIdentifiers
import UserNotifications

/// A session's ping or a reminder (DESIGN.md §5, §11; T-893): what waits on the user until they look, or comes back at its time.
nonisolated struct Notice: Codable, Hashable, Identifiable, Sendable {
    enum Level: String, Codable, Sendable { case important, update }
    /// `github`: a row of v19's notification center, read once to show on its PR (T-893).
    enum Kind: String, Codable, Sendable { case session, github, reminder }

    var id = UUID()
    var kind: Kind
    var level: Level
    /// A ping's session; a reminder: the session that set it, if one did.
    var source: String?
    var text: String
    /// Pings of its session it took the place of, counting itself.
    var count = 1
    /// Selection keys of what it links: `task:12`, `file:<id>`, `artifact:<url>`, `github:<url>`, `session:<id>`.
    var links: [String] = []
    var at: Date
    /// Read (a ping), done (a reminder).
    var readAt: Date?
    /// A reminder's time, until it comes.
    var dueAt: Date?
    /// The texts this ping had before newer ones of its session replaced them, newest first (T-511).
    var replaced: [String]?
    /// A reminder's own project, when what it links has none: the one the Projects filter showed alone as it was made (T-916).
    var project: String?
}

/// What the toolbar, the section bar, the sky and the menu bar count, as one value (`AppModel.counts`).
struct PageCounts: Equatable {
    /// Who waits (T-893).
    var needs = 0
    /// Reminders due: the Reminders button, orange while one is.
    var due = 0
    var breathes = false
    /// The menu bar mark blinks: a session asks and the user hasn't looked (T-925).
    var blinks = false
    var summary = "No reminders"
    var waiting: [WaitingItem] = []
    /// Pull Requests on the section bar: what the inbox has for the user to review, fix or merge (T-963).
    var prs = 0

    init() {}

    init(_ model: AppModel) {
        waiting = model.waitingItems
        needs = waiting.count
        due = model.dueReminders.count
        breathes = model.waitsBreathe
        blinks = model.menuBarBlinks
        summary = model.remindersSummary
        prs = model.prToDo
    }

    var mood: SkyMood { needs > 0 ? .needsYou : .calm }

    /// What waits on the user in a section, on the section bar (T-963): Sessions the faces in who waits, Pull Requests its
    /// Review, Fix and Merge groups; nothing in Tasks or Files.
    func waits(in section: PageSection) -> Int {
        switch section {
        case .sessions: needs
        case .pullRequests: prs
        case .tasks, .files: 0
        }
    }
}

/// One face in the toolbar's who waits (DESIGN.md §3): a session that waits or pinged.
struct WaitingItem: Identifiable, Equatable {
    /// Nil for a ping whose session HQ doesn't know, which shows its tile.
    var session: SessionItem?
    /// Its badge: the session's wait, or a ping.
    var glyph: SessionGlyphKind
    var at: Date
    var pings: [Notice] = []

    var id: String { session.map { "session:\($0.id)" } ?? pings.first.map { "notice:\($0.id.uuidString)" } ?? "" }

    var name: String { session?.name ?? "Claude" }

    /// What it asks: the session's reason while it waits, else the latest ping's text.
    var what: String {
        if let session, session.isRunning, session.status.needsYou { return session.reason ?? session.status.title }
        return pings.first.map { MarkdownLine.plain($0.text) } ?? ""
    }

    /// Its tooltip: who, what, and what a click does.
    var help: String {
        let click = session?.isRunning == true ? "Click to focus its terminal" : session != nil ? "Click to see its window" : "Click to see it in your reminders"
        return "\(name): \(what)\n\(click)"
    }

    /// The same when it shows the same: its session's face, name, state and reason, whatever else of it changed (T-891).
    static func == (a: WaitingItem, b: WaitingItem) -> Bool {
        a.glyph == b.glyph && a.at == b.at && a.pings == b.pings && a.session?.reason == b.session?.reason
            && a.session.map(SessionFace.Shown.init) == b.session.map(SessionFace.Shown.init)
    }
}

/// What `reminders.json` keeps: reminders and pings (T-893).
nonisolated struct NoticeStore: Codable, Sendable {
    var notices: [Notice] = []
    /// When the user last looked at what waits: who waits and the menu bar's mark breathe for what came after.
    var waitsSeenAt: Date = .distantPast
    /// Review requests that had their banner, by key, for a month: none repeats.
    var githubEvents: [String: Date] = [:]
    /// v19's review requests put Later, by PR URL: reminders on their PR once read (T-893).
    var reviewsLater: [String: Date]?
    /// Rows the last read couldn't decode: the file then goes aside before HQ saves over it.
    var dropped = 0

    enum CodingKeys: String, CodingKey { case notices, waitsSeenAt = "bellSeenAt", githubEvents, reviewsLater }
}

extension NoticeStore {
    /// Every key may be missing, and a row that doesn't decode costs that row only: a field added later, or a new
    /// case an older build doesn't know, never empties the reminders.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if var rows = try? c.nestedUnkeyedContainer(forKey: .notices) {
            while !rows.isAtEnd {
                if let row = try? rows.decode(Notice.self) {
                    notices.append(row)
                } else {
                    _ = try? rows.decode(Skipped.self)
                    dropped += 1
                }
            }
        }
        waitsSeenAt = (try? c.decodeIfPresent(Date.self, forKey: .waitsSeenAt)) ?? .distantPast
        githubEvents = (try? c.decodeIfPresent([String: Date].self, forKey: .githubEvents)) ?? [:]
        reviewsLater = try? c.decodeIfPresent([String: Date].self, forKey: .reviewsLater)
    }

    /// Reads past one row.
    private struct Skipped: Decodable { nonisolated init(from decoder: Decoder) {} }
}

extension Notice {
    /// Only what a row can't do without is required: its kind, level, text and time.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        kind = try c.decode(Kind.self, forKey: .kind)
        level = try c.decode(Level.self, forKey: .level)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        text = try c.decode(String.self, forKey: .text)
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 1
        links = (try? c.decodeIfPresent([String].self, forKey: .links)) ?? []
        at = try c.decode(Date.self, forKey: .at)
        readAt = try? c.decodeIfPresent(Date.self, forKey: .readAt)
        dueAt = try? c.decodeIfPresent(Date.self, forKey: .dueAt)
        replaced = try? c.decodeIfPresent([String].self, forKey: .replaced)
        project = try? c.decodeIfPresent(String.self, forKey: .project)
    }
}

extension ModalRoute {
    /// A notice's link: every route's selection key, tasks and sessions included.
    init?(noticeKey key: String) {
        if key.hasPrefix("task:"), let id = Int(key.dropFirst(5)) { self = .task(id) }
        else if key.hasPrefix("session:") { self = .session(String(key.dropFirst(8))) }
        else { self.init(selectionKey: key) }
    }
}

extension AppModel {
    // MARK: Who waits

    /// Sessions that wait on the user, for as long as they wait.
    var blockedSessions: [SessionItem] {
        shownSessions.filter { $0.isRunning && $0.status.needsYou }
    }

    /// Not read nor done, and its time came.
    private func unread(_ notice: Notice) -> Bool {
        notice.readAt == nil && (notice.dueAt.map { $0 <= now } ?? true)
    }

    /// Who waits, as the toolbar shows it (T-893): the Dock badge and the menu bar's count.
    var waitingCount: Int { waitingItems.count }

    /// PRs that wait for the user's review, neither dismissed nor reminded for later: the Review group's orange ones (T-319).
    var waitingReviews: [GitHubItem] {
        reviewRequests.filter { waitsForReview($0) && !dismissed($0) }
    }

    /// Who waits and the menu bar's mark breathe until the user looks after the latest of them: HQ comes to the front,
    /// or a face is clicked. Reminders stay out (T-919).
    var waitsBreathe: Bool {
        let latest = (blockedSessions.map(\.status.since) + shownNotices.filter { $0.kind == .session && $0.level == .important && unread($0) }.map(\.at)).max()
        return latest.map { $0 > noticeStore.waitsSeenAt } ?? false
    }

    /// The menu bar mark blinks while a session asks (a question, a permission, a plan), until it's answered or the user
    /// looks: HQ comes to the front, or they see its card or its terminal (T-925).
    var menuBarBlinks: Bool {
        blockedSessions.contains { session in
            guard case .waiting = session.status.state else { return false }
            return session.status.since > noticeStore.waitsSeenAt && blinks(session)
        }
    }

    /// The user looked: what waits holds still.
    func lookedAtWaits() {
        guard waitsBreathe else { return }
        noticeStore.waitsSeenAt = .now
    }

    /// Who waits on the user, for the toolbar (DESIGN.md §3, T-655): the sessions that wait and the unread pings, newest
    /// first; one item per session, its wait over its pings. Reviews and reminders stay out: their own buttons count them (T-919).
    var waitingItems: [WaitingItem] {
        var items = blockedSessions.map { WaitingItem(session: $0, glyph: SessionGlyphKind($0.status), at: $0.status.since) }
        for notice in shownNotices.filter({ $0.kind == .session && $0.level == .important && unread($0) }).sorted(by: { $0.at > $1.at }) {
            let session = notice.kind == .session ? self.session(notice.source) : nil
            if let session, let index = items.firstIndex(where: { $0.session?.id == session.id }) {
                items[index].pings.append(notice)
                items[index].at = max(items[index].at, notice.at)
            } else {
                items.append(WaitingItem(session: session, glyph: .ping, at: notice.at, pings: [notice]))
            }
        }
        return items.sorted { $0.at > $1.at }
    }

    /// A session's pings the user hasn't read.
    func unreadPings(of id: SessionItem.ID) -> [Notice] {
        notices.filter { $0.kind == .session && $0.source == id && $0.level == .important && unread($0) }
    }

    /// Each session's ping (DESIGN.md §5, T-893): its latest unread one, on the session, which its card, faces and window show.
    func applyPings() {
        var latest: [String: Notice] = [:]
        for notice in noticeStore.notices where notice.kind == .session && notice.level == .important && unread(notice) {
            if let id = notice.source, (latest[id]?.at ?? .distantPast) <= notice.at { latest[id] = notice }
        }
        guard !latest.isEmpty || sessions.contains(where: { $0.ping != nil }) else { return }
        for index in sessions.indices {
            let ping = latest[sessions[index].id].map { SessionPing(id: $0.id, text: $0.text, at: $0.at, links: $0.links) }
            if sessions[index].ping != ping { sessions[index].ping = ping }
        }
    }

    /// The user answered the session, or it asked them to forget it (`hq ping --clear`): its pings are read.
    func readPings(of id: SessionItem.ID, by: String) {
        for ping in unreadPings(of: id) { markRead(ping.id, by: by) }
    }

    /// A face in who waits clicked: a running session's terminal, its pings read; a closed one's window, its ping on top;
    /// a reminder, the Reminders popover on it.
    func focusWaiting(_ item: WaitingItem) {
        lookedAtWaits()
        if let session = item.session, session.isRunning {
            for ping in item.pings { markRead(ping.id, by: "a click on its face") }
            open(session.id)
        } else if let session = item.session {
            open(.session(session.id))
        }
    }

    // MARK: Reminders on rows

    /// The open reminder that links an item, the one due first: its mark on the item's row (T-311).
    func reminder(for route: ModalRoute) -> Notice? {
        _ = noticeStore.notices.count
        if reminderMarks == nil {
            var marks: [String: [Notice]] = [:]
            for notice in notices where notice.kind == .reminder && notice.readAt == nil {
                for key in notice.links { marks[key, default: []].append(notice) }
            }
            reminderMarks = marks.mapValues { $0.sorted { ($0.dueAt ?? .distantPast) < ($1.dueAt ?? .distantPast) } }
        }
        return reminderMarks?[route.selectionKey]?.first
    }

    /// A reminder's mark: due (it came back), and what its tooltip says, by the wall clock: a row follows its firing, not the tick.
    func reminderMark(_ notice: Notice) -> (due: Bool, help: String) {
        let now = Date.now
        let due = notice.dueAt.map { $0 <= now } ?? true
        let when = due ? "due" : ReminderTime.describe(notice.dueAt ?? now, now: now)
        return (due, "Reminder, \(when): \(MarkdownLine.plain(notice.text)). Click to see it in your reminders")
    }

    /// A reminder's mark clicked: the Reminders popover, on that reminder (T-893).
    func showReminder(_ notice: Notice) {
        showReminders(on: notice.id)
    }

    // MARK: Banner clicks

    /// Where each banner click went, for the self-test.
    static var bannerOpened: [String] = []

    /// A banner clicked (T-690, T-893): a session's terminal for a session that waits or pinged (HQ stays behind, its
    /// pings read); a review's PR window; a reminder, the Reminders popover on it; a closed session's ping, its window.
    /// window.log says how long each step took (T-683).
    func openFromBanner(clicked: Double, opens: String? = nil) {
        let reached = CACurrentMediaTime()
        let ms = { (seconds: Double) in Int(seconds * 1000) }
        let notice = opens.flatMap { $0.hasPrefix("notice:") ? UUID(uuidString: String($0.dropFirst(7))) : nil }.flatMap { id in notices.first { $0.id == id } }
        let sessionID = opens.flatMap { $0.hasPrefix("session:") ? String($0.dropFirst(8)) : nil } ?? (notice?.kind == .session ? notice?.source : nil)
        if let sessionID, let item = session(sessionID), item.isRunning {
            if let notice { markRead(notice.id, by: "a click on its banner") }
            if openAnswer(sessionID) {
                Self.bannerOpened.append("answer \(sessionID)")
                return AppLog.write("banner click: on the main thread after \(ms(reached - clicked)) ms, \(item.name)'s answer form", to: "window.log")
            }
            open(sessionID)
            Self.bannerOpened.append("terminal \(sessionID)")
            return AppLog.write("banner click: on the main thread after \(ms(reached - clicked)) ms, focusing \(item.name)'s terminal", to: "window.log")
        }
        if !Store.background { NSApp.activate() }
        let activated = CACurrentMediaTime()
        let what: String
        if let opens, opens.hasPrefix("review:") {
            let url = String(opens.dropFirst(7))
            open(.github(url))
            what = "its PR"
            Self.bannerOpened.append("review \(url)")
        } else if let notice, notice.kind == .reminder {
            showReminders(on: notice.id)
            what = "the reminders"
            Self.bannerOpened.append("reminders \(notice.id.uuidString)")
        } else if let sessionID, session(sessionID) != nil {
            open(.session(sessionID))
            what = "its window"
            Self.bannerOpened.append("window \(sessionID)")
        } else {
            what = "HQ"
            Self.bannerOpened.append("HQ \(opens ?? "-")")
        }
        AppLog.write("banner click: on the main thread after \(ms(reached - clicked)) ms, activated in \(ms(activated - reached)) ms, \(what)", to: "window.log")
    }

    // MARK: Adding

    /// New Reminder… (⌃⌘R, +, the menu bar and Dock menus): its own small sheet, over what's open.
    func beginReminder() {
        guard modal != .newReminder else { return }
        reminderAbout = nil
        open(.newReminder, push: modal != nil)
    }

    /// Remind Me… on a task, a PR, a file or an artifact (T-343): New Reminder with the item linked, its title the
    /// reminder's words until the user types theirs.
    func beginReminder(about route: ModalRoute) {
        guard modal != .newReminder else { return }
        reminderAbout = route
        open(.newReminder, push: modal != nil)
    }

    /// How many replaced texts a ping keeps.
    static let replacedKept = 9

    /// A session pings the user (`hq ping`, T-893): its unread ping takes the new words in, else a new one; a banner.
    @discardableResult
    func ping(_ text: String, source: String?, links: [String] = []) -> Notice {
        if source != nil, let index = notices.firstIndex(where: { $0.kind == .session && $0.source == source && $0.level == .important && unread($0) && $0.dueAt == nil }) {
            var row = notices[index]
            if row.text != text { row.replaced = Array(([row.text] + (row.replaced ?? [])).prefix(Self.replacedKept)) }
            row.text = text
            row.count += 1
            row.links = links + row.links.filter { !links.contains($0) }
            row.at = .now
            notices[index] = row
            banner(row)
            return row
        }
        let row = Notice(kind: .session, level: .important, source: source, text: text, links: links, at: .now)
        notices.append(row)
        banner(row)
        return row
    }

    /// A reminder: away until `due`, then due, with a banner. Every one alike (T-921): stored important, as a ping.
    @discardableResult
    func remind(_ text: String, at due: Date, source: String? = nil, links: [String] = [], project: String? = nil) -> Notice {
        let row = Notice(kind: .reminder, level: .important, source: source, text: text, links: links, at: .now, dueAt: due, project: project)
        notices.append(row)
        registerUndo("Add Reminder") { $0.notices.removeAll { $0.id == row.id } }
        scheduleDue()
        for case .slack(let url) in links.compactMap(ModalRoute.init(noticeKey:)) { resolveSlack(url) }
        return row
    }

    /// What a session's ping links when it names nothing: its open tasks, and what it made or opened since its last one.
    func defaultLinks(forSession id: String) -> [String] {
        let since = notices.filter { $0.kind == .session && $0.source == id }.map(\.at).max() ?? .distantPast
        let tasks = tasks(of: id).filter { $0.status != .done }.map { ModalRoute.task($0.id).selectionKey }
        let files = files.filter { $0.sessions.contains(id) && $0.modified > since }.sorted { $0.modified > $1.modified }
            .map { ModalRoute.file($0.id).selectionKey }
        let pages = artifacts.filter { $0.session == id && $0.published > since }.sorted { $0.published > $1.published }
            .map { ModalRoute.artifact($0.id).selectionKey }
        let prs = pullRequests(ofSession: id).filter { $0.state == .open || $0.state == .draft }.map { ModalRoute.github($0.url).selectionKey }
        var seen = Set<String>()
        return (tasks + files + pages + prs).filter { seen.insert($0).inserted }
    }

    // MARK: Acting on them

    /// `by`: what read it, in notices.log for a ping.
    func markRead(_ id: Notice.ID, by: String) { setDone(id, true, by: by) }

    /// Read or not, done or not. The Reminders popover's selection goes on to the next row.
    func setDone(_ id: Notice.ID, _ done: Bool, by: String = "the reminders") {
        guard let index = notices.firstIndex(where: { $0.id == id }), (notices[index].readAt != nil) != done else { return }
        let before = notices[index]
        if done, before.level == .important, before.kind == .session {
            AppLog.write("ping read by \(by): \(noticeLogName(before))", to: "notices.log")
        }
        notices[index].readAt = done ? .now : nil
        // Dealt with before its time: it doesn't come back.
        if done { notices[index].dueAt = nil }
        let name = before.kind == .reminder ? (done ? "Complete Reminder" : "Uncomplete Reminder") : (done ? "Mark Read" : "Mark Unread")
        registerUndo(name) { model in
            if let index = model.notices.firstIndex(where: { $0.id == id }) { model.notices[index] = before }
        }
        scheduleDue()
    }

    /// When on a reminder: away until `date`, then due again.
    func snooze(_ id: Notice.ID, until date: Date) {
        guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
        let before = notices[index]
        notices[index].dueAt = date
        notices[index].readAt = nil
        registerUndo("Later") { model in
            if let index = model.notices.firstIndex(where: { $0.id == id }) { model.notices[index] = before }
        }
        scheduleDue()
    }

    /// A reminder's words and time. No time, or one that has passed: it's due now.
    func editReminder(_ id: Notice.ID, text: String, due: Date?) {
        guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
        let before = notices[index]
        notices[index].text = text
        notices[index].readAt = nil
        if let due, due > .now {
            notices[index].dueAt = due
        } else if notices[index].dueAt != nil {
            notices[index].dueAt = nil
            notices[index].at = .now
        }
        registerUndo("Edit Reminder") { model in
            if let index = model.notices.firstIndex(where: { $0.id == id }) { model.notices[index] = before }
        }
        scheduleDue()
    }

    func removeNotice(_ id: Notice.ID) {
        guard let row = notices.first(where: { $0.id == id }) else { return }
        notices.removeAll { $0.id == id }
        registerUndo("Remove") { $0.notices.append(row) }
    }

    // MARK: Due reminders

    /// Reminders whose time came: due, each with a banner (T-921). Then waits for the next.
    func fireDue() {
        let now = Date.now
        var next = notices
        var fired: [Notice] = []
        for index in next.indices {
            guard let due = next[index].dueAt, due <= now else { continue }
            next[index].dueAt = nil
            next[index].at = due
            next[index].readAt = nil
            fired.append(next[index])
        }
        if !fired.isEmpty {
            notices = next
            for row in fired where row.kind == .reminder || row.level == .important { banner(row) }
        }
        scheduleDue()
    }

    func scheduleDue() {
        dueTimer?.cancel()
        guard let next = notices.compactMap(\.dueAt).min() else { return }
        dueTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 0.5)))
            guard !Task.isCancelled else { return }
            self?.fireDue()
        }
    }

    // MARK: Store

    static let noticesFile = "reminders.json"

    func loadNotices() {
        let url = Store.directory.appending(path: Self.noticesFile)
        let old = Store.directory.appending(path: "notifications.json")
        // No file: nothing yet. A file that doesn't decode, whole or a row of it, goes aside before HQ saves over it.
        if let data = try? Data(contentsOf: url) { // io: ok HQ's own file, once at launch
            let store = try? Self.noticeDecoder.decode(NoticeStore.self, from: data)
            if store == nil || store?.dropped ?? 0 > 0 {
                if let aside = Store.moveAside(url) { movedAside.append(aside.path) }
                problem = .movedAside
            }
            if let store { noticeStore = store }
        } else if let data = try? Data(contentsOf: old), let store = try? Self.noticeDecoder.decode(NoticeStore.self, from: data) { // io: ok once, from v19
            noticeStore = migrated(store)
            try? FileManager.default.moveItem(at: old, to: Store.directory.appending(path: "notifications-v19.json")) // io: ok once, at launch
            saveNoticesSoon()
        }
        // Read pings and done reminders go after two weeks.
        let cutoff = Date.now.addingTimeInterval(-14 * 86_400)
        noticeStore.notices.removeAll { ($0.readAt ?? .distantFuture) < cutoff || $0.kind == .github }
        // Review keys outlast the longest lookback, so raising it never repeats a banner.
        let keep = Date.now.addingTimeInterval(-Double(Self.lookbackChoices.max() ?? 30) * 86_400)
        noticeStore.githubEvents = noticeStore.githubEvents.filter { $0.value > keep }
        fireDue()
    }

    /// v19's notification center, once (T-893): its reminders stay; a session's unread ping of the last day stays its ping;
    /// a review put Later becomes a reminder on its PR; an unread GitHub row shows on its PR, as new since just before it;
    /// the rest goes. notices.log says how many of each.
    func migrated(_ old: NoticeStore) -> NoticeStore {
        var store = NoticeStore()
        store.waitsSeenAt = old.waitsSeenAt
        store.githubEvents = old.githubEvents.filter { $0.key.contains("|review|") }
        let day = Date.now.addingTimeInterval(-86_400)
        var marks: [String: Date] = [:]
        for row in old.notices {
            switch row.kind {
            case .reminder where row.readAt == nil: store.notices.append(row)
            case .session where row.level == .important && row.readAt == nil && row.at > day: store.notices.append(row)
            case .github where row.readAt == nil: if let url = row.source { marks[url] = min(marks[url] ?? row.at, row.at) }
            default: break
            }
        }
        for (url, at) in marks where seen[Self.readKey(url)] == nil { seen[Self.readKey(url)] = at.addingTimeInterval(-1) }
        for (url, until) in old.reviewsLater ?? [:] where until > .now {
            let reference = GitHubThreads.reference(url) ?? url
            store.notices.append(Notice(kind: .reminder, level: .update, text: "Review \(reference)", links: [ModalRoute.github(url).selectionKey],
                                        at: .now, dueAt: until))
        }
        let reminders = store.notices.filter { $0.kind == .reminder }.count, pings = store.notices.count - reminders
        AppLog.write("migrated v19's notifications: \(reminders) reminders, \(pings) pings, \(marks.count) PRs with new comments, "
                     + "\(old.notices.count - reminders - pings) rows dropped", to: "notices.log")
        return store
    }

    func saveNoticesSoon() {
        guard noticeSave == nil else { return }
        noticeSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self else { return }
            self.noticeSave = nil
            self.saveNoticesNow()
        }
    }

    /// Writes `reminders.json` now: a second after a change, and at quit.
    func saveNoticesNow() {
        noticeSave?.cancel()
        noticeSave = nil
        let url = Store.directory.appending(path: Self.noticesFile)
        do {
            try Self.noticeEncoder.encode(noticeStore).write(to: url, options: .atomic)
        } catch {
            AppLog.write("couldn't save the reminders: \(error.localizedDescription)", to: "store.log")
        }
    }

    nonisolated static let noticeEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    nonisolated static let noticeDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    // MARK: Banners

    /// A macOS banner with its sound for what needs the user (DESIGN.md §11, T-657), HQ in front or not; a session's
    /// ping none while its terminal has the focus. Never in a test run: those keep it in `ghosttyLog`.
    func banner(_ row: Notice) {
        guard !projectFilter.isFiltering || projectFilter.shows(projectLookup.notice(row)) else {
            return AppLog.write("banner skipped: \(noticeLogName(row)): its project is hidden", to: "notices.log")
        }
        let banner = noticeBanner(row)
        guard row.kind == .session, let tty = session(row.source)?.tty else {
            return postBanner(banner, why: row.kind == .session ? "no terminal known" : nil)
        }
        Task { [weak self] in
            guard let self else { return }
            if await self.looksAtTerminal(tty) { return self.noBanner(banner.title, opens: banner.opens) }
            self.postBanner(banner, why: self.notLooking(tty))
        }
    }

    /// What a macOS banner says and shows (T-911): its title who or what it's about, its picture on its right.
    struct Banner: Equatable {
        var id: String
        var title: String
        var body: String
        /// What a click on it opens, "session:<id>", "review:<url>" or "notice:<id>" (T-690).
        var opens: String
        var picture: BannerPicture?
        /// A reminder's: its Done and In 1 Hour.
        var reminder = false
    }

    /// A ping's banner: its session's name and face; a reminder's: Reminder and its tile.
    func noticeBanner(_ row: Notice) -> Banner {
        let opens = "notice:\(row.id.uuidString)", body = MarkdownLine.plain(row.text)
        switch row.kind {
        case .session:
            let item = session(row.source)
            return Banner(id: row.id.uuidString, title: item?.name ?? "A session", body: body, opens: opens, picture: item.map(sessionPicture))
        case .github:
            let item = githubItem(row.source)
            return Banner(id: row.id.uuidString, title: item?.title ?? row.source.flatMap(GitHubThreads.reference) ?? "GitHub", body: body,
                          opens: opens, picture: item.map(BannerPicture.review))
        case .reminder:
            return Banner(id: row.id.uuidString, title: "Reminder", body: body, opens: opens,
                          picture: .reminder, reminder: true)
        }
    }

    /// A session's banner: its name over `body`, its face.
    func sessionBanner(_ item: SessionItem, id: String, body: String) -> Banner {
        Banner(id: id, title: item.name, body: body, opens: "session:\(item.id)", picture: sessionPicture(item))
    }

    /// A review newly asked of the user: the PR's title over "hq#12 waits for your review", its tile.
    func reviewBanner(_ item: GitHubItem) -> Banner {
        Banner(id: "review|\(item.url)", title: item.title, body: "\(item.reference) waits for your review", opens: "review:\(item.url)",
               picture: .review(item))
    }

    private func sessionPicture(_ item: SessionItem) -> BannerPicture { .face(item.face, ended: !item.isRunning) }

    /// A notification as notices.log names it: its kind, source and first words.
    func noticeLogName(_ row: Notice) -> String {
        let from = row.kind == .session ? session(row.source)?.name ?? row.source ?? "?" : row.source ?? "-"
        return "\(row.kind) \(from) \(row.id.uuidString.prefix(8)): \(LineCut.line(MarkdownLine.plain(row.text), width: 80))"
    }

    /// A session started to wait on the user: a banner, unless its terminal has the focus.
    func sessionBlocked(_ id: String) {
        guard let item = session(id), item.isRunning, item.status.needsYou else { return }
        let since = item.status.since
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.bannerDelay))
            guard let self, let item = self.session(id), item.status.needsYou, item.status.since == since else { return }
            let banner = self.sessionBanner(item, id: "\(id)-\(since.timeIntervalSince1970)", body: item.reason ?? item.status.title)
            guard self.shows(item) else { return AppLog.write("banner skipped: \(item.name): its project is hidden", to: "notices.log") }
            if await self.looksAtTerminal(item.tty) { return self.noBanner(banner.title, opens: banner.opens) }
            self.postBanner(banner, why: self.notLooking(item.tty))
        }
    }

    /// A banner left out: its terminal has the focus. A test run keeps it in `ghosttyLog`.
    private func noBanner(_ title: String, opens: String) {
        AppLog.write("banner skipped: \(title) → \(opens): its terminal has the focus", to: "notices.log")
        if Store.isOverridden { ghosttyLog.append("no banner \(title): its terminal has the focus") }
    }

    /// Why the user doesn't look at the terminal on `tty`, for notices.log.
    func notLooking(_ tty: String?) -> String {
        if tty == nil { return "no terminal known" }
        if !(setup.ghosttyAllowed || Ghostty.faked) { return "no access to Ghostty" }
        return Ghostty.inFront ? "another terminal has the focus" : "Ghostty isn't in front"
    }

    /// How long a session waits before its banner: an answer within it needs none.
    static var bannerDelay: TimeInterval = 2

    /// The terminal on `tty` really has the focus: Ghostty is the app in front, and it's the focused terminal of its front
    /// window's selected tab. Merely on screen isn't enough.
    func looksAtTerminal(_ tty: String?) async -> Bool {
        guard let tty, setup.ghosttyAllowed || Ghostty.faked, Ghostty.inFront else { return false }
        return await Task.detached { try? Ghostty.focusedTTY() }.value == tty
    }

    /// The banners a test run posted, for the self-test.
    static var bannersPosted: [Banner] = []

    /// `why`: why it shows, in notices.log. Its picture goes as an attachment: macOS puts an app's icon on a banner's left,
    /// and only a communication notification, which HQ's signing can't have, puts a sender's picture there (T-911).
    func postBanner(_ banner: Banner, why: String? = nil) {
        let line = "\(banner.title) → \(banner.opens)\(why.map { ": \($0)" } ?? "")"
        if Store.isOverridden {
            Self.bannersPosted.append(banner)
            AppLog.write("banner shown: \(line)", to: "notices.log")
            return ghosttyLog.append("banner \(banner.title): \(banner.body) → \(banner.opens)")
        }
        let center = UNUserNotificationCenter.current()
        let png = banner.picture?.png()
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true else {
                return AppLog.write("banner skipped: \(line); HQ may not post notifications", to: "notices.log")
            }
            let content = UNMutableNotificationContent()
            content.title = banner.title
            content.body = banner.body
            content.sound = .default
            content.userInfo = ["opens": banner.opens]
            if banner.reminder {
                center.setNotificationCategories([AppModel.reminderCategory])
                content.categoryIdentifier = AppModel.reminderCategory.identifier
            }
            if let png, let attachment = await Self.attachment(png) { content.attachments = [attachment] }
            do {
                try await center.add(UNNotificationRequest(identifier: banner.id, content: content, trigger: nil))
                AppLog.write("banner shown: \(line)", to: "notices.log")
            } catch {
                AppLog.write("banner skipped: \(line); macOS refused it: \(error.localizedDescription)", to: "notices.log")
            }
        }
    }

    /// A banner's picture as an attachment: written to a file of its own off the main thread, which macOS then moves into its store.
    static func attachment(_ png: Data) async -> UNNotificationAttachment? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HQ-banner-\(UUID().uuidString).png")
        do {
            try await Task.detached(priority: .userInitiated) { try png.write(to: url) }.value
            return try UNNotificationAttachment(identifier: "picture", url: url, options: [UNNotificationAttachmentOptionsTypeHintKey: UTType.png.identifier])
        } catch {
            AppLog.write("banner picture left out: \(error.localizedDescription)", to: "notices.log")
            return nil
        }
    }
}

/// A click on a banner opens its item (T-690). HQ in front shows it too, with its sound (T-657).
final class BannerDelegate: NSObject, UNUserNotificationCenterDelegate {
    weak var model: AppModel?

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        Self.presentation
    }

    /// How a banner shows while HQ is in front: as when it isn't.
    nonisolated static let presentation: UNNotificationPresentationOptions = [.banner, .sound, .list]

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let clicked = CACurrentMediaTime()
        let opens = response.notification.request.content.userInfo["opens"] as? String
        let action = response.actionIdentifier
        await MainActor.run {
            if model?.actOnBanner(action, opens: opens) != true { model?.openFromBanner(clicked: clicked, opens: opens) }
        }
    }
}
