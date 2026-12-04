import AppKit
import HQKit
import SwiftUI

extension SessionFace {
    /// `badged`: false where something else already says it needs the user (its own glowing card), or where it doesn't
    /// matter (the maker of a file): orange stays for what waits on the user (2026-11-11).
    init(_ session: SessionItem, size: CGFloat = Metric.faceCard, badged: Bool = true, plated: Bool = true) {
        self.plated = plated
        spec = session.face
        self.size = size
        badge = badged ? session.faceBadge : nil
        ended = !session.isRunning
        working = session.isWorking
        label = session.faceLabel
        self.session = session.id
    }

    /// What a face and its label show of a session: a row that shows it is drawn again when this changes, not at each of its
    /// tool calls (T-891).
    struct Shown: Equatable {
        var face: FaceSpec
        var name: String
        var status: String
        var running: Bool
        var working: Bool
        var badge: FaceArt.Badge?
        var new: Bool

        init(_ session: SessionItem) {
            face = session.face
            name = session.name
            status = session.status.title
            running = session.isRunning
            working = session.isWorking
            badge = session.faceBadge
            new = session.status.isNew
        }
    }

    /// A team's face on its card (DESIGN.md §10): its state as a glyph badge; its card takes the click.
    init(team session: SessionItem, size: CGFloat = Metric.faceTeam) {
        self.init(session, size: size, badged: false)
        let kind = SessionGlyphKind(session.status)
        state = [.idle, .ended].contains(kind) ? nil : kind
        inTray = true
    }

    /// A face in the toolbar's who waits (DESIGN.md §3): what it waits for as a glyph badge; its button takes the click
    /// and says it.
    init(waiting session: SessionItem, glyph: SessionGlyphKind?, size: CGFloat = Metric.faceWaiting) {
        self.init(session, size: size, badged: false)
        state = glyph
        inTray = true
        plated = false
    }
}

extension SessionItem {
    /// Its face's badge, on every face that shows one: failed, or waiting on the user (it asks, or pinged them).
    var faceBadge: FaceArt.Badge? { waitsOnUser ? (isRunning && status.state == .failed ? .failed : .needsYou) : nil }
    /// Its face's tooltip: "registry: retry budget, asks", "…, ended", with ", new" while unread.
    var faceLabel: String { "\(name), \(isRunning ? status.title.lowercased() : "ended")" + (status.isNew ? ", new" : "") }
}
