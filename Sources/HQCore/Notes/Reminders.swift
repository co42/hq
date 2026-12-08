import AppKit
import UserNotifications
import Foundation
import HQKit

/// The toolbar's Reminders (DESIGN.md §11, T-893): what's due, then what comes later; a mark on what each links.
extension AppModel {
    /// Open reminders whose time came, the oldest first.
    var dueReminders: [Notice] {
        shownNotices.filter { isOpenReminder($0) && isDue($0) }.sorted { ($0.dueAt ?? $0.at, $0.at) < ($1.dueAt ?? $1.at, $1.at) }
    }

    /// Open reminders still to come, the soonest first; a PR's snooze isn't one (2026-12-08, Co): its PR says it.
    var upcomingReminders: [Notice] {
        shownNotices.filter { isOpenReminder($0) && !isDue($0) && !isSnooze($0) }.sorted { ($0.dueAt ?? $0.at) < ($1.dueAt ?? $1.at) }
    }

    /// "2 due, 3 later": the button's tooltip.
    var remindersSummary: String {
        let open = shownNotices.filter { isOpenReminder($0) && (isDue($0) || !isSnooze($0)) }
        let due = open.count(where: isDue), later = open.count - due
        guard due + later > 0 else { return "No reminders" }
        return [due > 0 ? "\(due) due" : nil, later > 0 ? "\(later) later" : nil].compactMap(\.self).joined(separator: ", ")
    }

    private func isOpenReminder(_ notice: Notice) -> Bool { notice.kind == .reminder && notice.readAt == nil }

    /// A reminder that links a PR snoozes it until it's due.
    private func isSnooze(_ notice: Notice) -> Bool { notice.links.contains { $0.hasPrefix("github:") } }

    /// Its time came; one without a time is due at once.
    private func isDue(_ notice: Notice) -> Bool { (notice.dueAt ?? .distantPast) <= now }

    /// ⌘J, a reminder's mark, its face in who waits or its banner: the popover, on that reminder.
    func showReminders(on id: UUID? = nil) {
        showWindow()
        if !Store.background { NSApp.activate() }
        closeModal()
        reminderShown = id
        remindersShown = true
    }

    /// A due reminder's banner has Done and In 1 Hour, as Reminders' banners do.
    nonisolated static var reminderCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: "reminder", actions: [
            UNNotificationAction(identifier: "done", title: "Done"),
            UNNotificationAction(identifier: "hour", title: "In 1 Hour"),
        ], intentIdentifiers: [])
    }

    /// Done or In 1 Hour on a reminder's banner: done, or back in an hour. False for a click on the banner itself.
    @discardableResult
    func actOnBanner(_ action: String, opens: String?) -> Bool {
        guard ["done", "hour"].contains(action), let opens, opens.hasPrefix("notice:"),
              let id = UUID(uuidString: String(opens.dropFirst(7))), notices.contains(where: { $0.id == id }) else { return false }
        if action == "done" { setDone(id, true) } else { snooze(id, until: Date.now.addingTimeInterval(3600)) }
        AppLog.write("reminder \(action == "done" ? "done" : "put off an hour") from its banner: \(id.uuidString.prefix(8))", to: "notices.log")
        return true
    }

    /// Add Reminder in the popover's field: at its time, linking nothing, in the one project shown (T-916).
    func addReminder(_ text: String, at due: Date) {
        let what = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty else { return }
        let row = remind(what, at: due, project: shownProject)
        reminderShown = row.id
    }
}

extension AppModel {
    /// "just now", "11m ago", "2h ago": when something happened, as the PR rows say it.
    static func ago(_ date: Date, now: Date) -> String {
        now.timeIntervalSince(date) < 60 ? "just now" : "\(Elapsed.short(from: date, to: now)) ago"
    }

    /// The sky over a modal: warm while the session it shows waits on the user.
    func mood(of route: ModalRoute?) -> SkyMood {
        if case .session(let id) = route, session(id)?.waitsOnUser == true { return .needsYou }
        return .calm
    }
}
