import AppKit
import HQKit
import UniformTypeIdentifiers
import UserNotifications

extension AppModel {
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
        if Store.isOverridden { world.record("no banner \(title): its terminal has the focus") }
    }

    /// Why the user doesn't look at the terminal on `tty`, for notices.log.
    func notLooking(_ tty: String?) -> String {
        if tty == nil { return "no terminal known" }
        if !(setup.ghosttyAllowed) { return "no access to Ghostty" }
        return world.ghosttyInFront() ? "another terminal has the focus" : "Ghostty isn't in front"
    }

    /// How long a session waits before its banner: an answer within it needs none.
    static var bannerDelay: TimeInterval = 2

    /// The terminal on `tty` really has the focus: Ghostty is the app in front, and it's the focused terminal of its front
    /// window's selected tab. Merely on screen isn't enough.
    func looksAtTerminal(_ tty: String?) async -> Bool {
        guard let tty, setup.ghosttyAllowed, world.ghosttyInFront() else { return false }
        return await withCheckedContinuation { done in world.focusedTTY { done.resume(returning: $0) } } == tty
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
            return world.record("banner \(banner.title): \(banner.body) → \(banner.opens)")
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
