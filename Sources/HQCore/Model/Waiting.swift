import AppKit
import HQKit
import UniformTypeIdentifiers
import UserNotifications

extension AppModel {
    // MARK: Who waits

    /// Sessions that wait on the user, for as long as they wait.
    var blockedSessions: [SessionItem] {
        shownSessions.filter { $0.isRunning && $0.status.needsYou }
    }

    /// Not read nor done, and its time came, by the page's clock.
    func unread(_ notice: Notice) -> Bool { notice.unread(now: now) }

    /// A session's ping the user hasn't read.
    func isUnreadPing(_ notice: Notice) -> Bool { notice.isUnreadPing(now: now) }

    /// Who waits, as the toolbar shows it (T-893): the Dock badge and the menu bar's count.
    var waitingCount: Int { waitingItems.count }

    /// PRs that wait for the user's review, neither dismissed nor reminded for later: the Review group's orange ones (T-319).
    var waitingReviews: [GitHubItem] {
        reviewRequests.filter { waitsForReview($0) && !dismissed($0) }
    }

    /// Who waits and the menu bar's mark breathe until the user looks after the latest of them: HQ comes to the front,
    /// or a face is clicked. Reminders stay out (T-919).
    var waitsBreathe: Bool {
        let latest = (blockedSessions.map(\.status.since) + shownNotices.filter(isUnreadPing).map(\.at)).max()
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
        for notice in shownNotices.filter(isUnreadPing).sorted(by: { $0.at > $1.at }) {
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
        notices.filter { $0.source == id && isUnreadPing($0) }
    }

    /// Each session's ping (DESIGN.md §5, T-893): its latest unread one, on the session, which its card, faces and window show.
    func applyPings() {
        var latest: [String: Notice] = [:]
        for notice in noticeStore.notices where isUnreadPing(notice) {
            if let id = notice.source, (latest[id]?.at ?? .distantPast) <= notice.at { latest[id] = notice }
        }
        // Read on a local copy, written once it's gone: a write while it holds the array would copy every session.
        let changes: [(index: Int, ping: SessionPing?)] = {
            let all = sessions
            guard !latest.isEmpty || all.indices.contains(where: { all[$0].ping != nil }) else { return [] }
            return all.indices.compactMap { index in
                let ping = latest[all[index].id].map { SessionPing(id: $0.id, text: $0.text, at: $0.at, links: $0.links) }
                return all[index].ping == ping ? nil : (index, ping)
            }
        }()
        for change in changes { sessions[change.index].ping = change.ping }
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

extension AppModel {
    /// The sky's mood: warm while something needs the user, calm otherwise.
    var skyMood: SkyMood { mood }
}
