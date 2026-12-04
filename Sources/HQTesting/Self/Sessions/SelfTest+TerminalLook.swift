import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Terminal look

    /// Looking at a session's terminal reads its done session and its pings; a question waits.
    static func terminalLookChecks(_ model: AppModel) {
        // The terminal the user looks at: its done session is read; one that waits for an answer stays.
        var done = SessionItem(id: "look-done", live: SessionLive(status: SessionStatus(state: .done, unread: true, since: .now)), cwd: "/tmp", repo: "", branch: "",
                               origin: nil, started: .now, order: 900)
        done.tty = "/dev/ttys901"
        var asks = SessionItem(id: "look-asks", live: SessionLive(status: SessionStatus(state: .waiting(.question), unread: true, since: .now)), cwd: "/tmp", repo: "", branch: "",
                               origin: nil, started: .now, order: 901)
        asks.tty = "/dev/ttys902"
        model.put(done)
        model.put(asks)
        check("a card blinks while its session asks; one done unread doesn't", !model.blinks(done) && model.blinks(asks))
        model.lookedAt(tty: "/dev/ttys902")
        model.lookedAt(tty: "/dev/ttys901")
        check("looking at a done session's terminal reads it; a question waits", model.session("look-done")?.status.unread == false
              && model.session("look-asks")?.status.needsYou == true)
        check("and neither blinks", model.session("look-asks").map(model.blinks) == false && model.session("look-done").map(model.blinks) == false)
        // A ping is read once its session's terminal is focused, its face gone from who waits; another's stays (T-697).
        var pinging = SessionItem(id: "look-ping", live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: "/tmp", repo: "", branch: "",
                                  origin: nil, started: .now, order: 902)
        pinging.tty = "/dev/ttys903"
        var neighbor = pinging
        neighbor.id = "look-other"
        neighbor.tty = "/dev/ttys904"
        model.put(pinging)
        model.put(neighbor)
        let ping = model.ping("Canary green, merge?", source: pinging.id)
        let otherPing = model.ping("Need a look", source: neighbor.id)
        model.lookedAt(tty: "/dev/ttys901")
        check("a session's unread ping makes its terminal worth watching", model.terminalLookMatters
              && model.waitingItems.contains { $0.session?.id == pinging.id })
        model.lookedAt(tty: "/dev/ttys903")
        check("focusing a session's terminal reads its pings, and its face leaves who waits",
              model.notices.first { $0.id == ping.id }?.readAt != nil && !model.waitingItems.contains { $0.session?.id == pinging.id })
        check("another session's ping stays", model.notices.first { $0.id == otherPing.id }?.readAt == nil
              && model.waitingItems.contains { $0.session?.id == neighbor.id })
        model.notices.removeAll { $0.id == ping.id || $0.id == otherPing.id }
        model.sessions.removeAll { $0.id.hasPrefix("look-") }
    }
}
