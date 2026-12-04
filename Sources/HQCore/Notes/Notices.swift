import AppKit
import HQKit
import UniformTypeIdentifiers
import UserNotifications

extension AppModel {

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

    /// A session pings the user (`hq ping`, T-893): its unread ping takes the new words in, else a new one; a banner.
    @discardableResult
    func ping(_ text: String, source: String?, links: [String] = []) -> Notice {
        let row = noticeStore.ping(text, source: source, links: links, now: .now)
        banner(row)
        return row
    }

    /// A reminder: away until `due`, then due, with a banner. Every one alike (T-921): stored important, as a ping.
    @discardableResult
    func remind(_ text: String, at due: Date, source: String? = nil, links: [String] = [], project: String? = nil) -> Notice {
        let row = Notice(kind: .reminder, source: source, text: text, links: links, at: .now, dueAt: due, project: project)
        notices.append(row)
        registerUndo("Add Reminder") { $0.notices.removeAll { $0.id == row.id } }
        scheduleDue()
        for case .slack(let url) in links.compactMap(ModalRoute.init(key:)) { resolveSlack(url) }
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
        if done, before.kind == .session {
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
        var store = noticeStore
        let fired = store.fireDue(now: .now)
        if !fired.isEmpty {
            noticeStore = store
            for row in fired { banner(row) }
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
        // No file: nothing yet. A file that doesn't decode, whole or a row of it, goes aside before HQ saves over it.
        if let data = try? Data(contentsOf: url) { // io: ok HQ's own file, once at launch
            let store = try? Self.noticeDecoder.decode(NoticeStore.self, from: data)
            if store == nil || store?.dropped ?? 0 > 0 {
                if let aside = Store.moveAside(url) { movedAside.append(aside.path) }
                problem = .movedAside
            }
            if let store { noticeStore = store }
        }
        // Read pings and done reminders go after two weeks.
        let cutoff = Date.now.addingTimeInterval(-14 * 86_400)
        noticeStore.notices.removeAll { ($0.readAt ?? .distantFuture) < cutoff }
        // Review keys outlast the longest lookback, so raising it never repeats a banner.
        let keep = Date.now.addingTimeInterval(-Double(Self.lookbackChoices.max() ?? 30) * 86_400)
        noticeStore.githubEvents = noticeStore.githubEvents.filter { $0.value > keep }
        fireDue()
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

}
