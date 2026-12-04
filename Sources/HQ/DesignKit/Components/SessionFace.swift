import AppKit
import HQKit
import SwiftUI

// MARK: SwiftUI

/// A session's face, with its badge, tooltip and VoiceOver label. A click shows its session's menu.
struct SessionFace: View {
    /// Set once by the app: what a double-click on a session's face does.
    static var doubleClick: ((String) -> Void)?
    /// Set once by the app: a click on a session's face, with the view it landed on.
    static var click: ((String, NSView?) -> Void)?

    let spec: FaceSpec
    /// The session it shows, when it shows one.
    var session: String?
    var size: CGFloat = Metric.faceCard
    var badge: FaceArt.Badge?
    var ended = false
    /// The session works: its head sways, unless Reduce Motion is on.
    var working = false
    /// "registry: retry budget, asks".
    var label: String?
    /// A team's small face: its state as a glyph badge (working, needs the user, failed, done and unread; idle none).
    var state: SessionGlyphKind?
    /// In a team's tray: the card takes its click, and the tray's tooltip names it.
    var inTray = false
    /// A plate under the pointer when a click acts on it; off where what holds it draws its own.
    var plated = true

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
        label = "\(session.name), \(session.stateWords.lowercased())"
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

    init(spec: FaceSpec, size: CGFloat, badge: FaceArt.Badge? = nil, ended: Bool = false, label: String? = nil) {
        self.spec = spec
        self.size = size
        self.badge = badge
        self.ended = ended
        self.label = label
    }

    var body: some View {
        FaceImage(spec: spec, ended: ended, working: working)
        .frame(width: size, height: size)
        .modifier(FacePlate(side: size, shown: plated && session != nil && Self.click != nil))
        .overlay(alignment: .bottomTrailing) {
            if let badge {
                let side = FaceArt.badgeSide(size)
                Circle()
                    .fill(badge == .failed ? Ink.failed : Ink.needsYou)
                    .frame(width: side, height: side)
                    .padding(Metric.badgeRing)
                    .background(Ink.content, in: Circle())
                    .alignmentGuide(.trailing) { $0[.trailing] - Metric.badgeRing - 1 }
                    .alignmentGuide(.bottom) { $0[.bottom] - Metric.badgeRing - 1 }
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let state {
                // The glyph on a disc of the card's color, ringed so it cuts into the face.
                SessionGlyph(kind: state)
                    .scaleEffect(Metric.teamBadge / Metric.glyphSlot)
                    .frame(width: Metric.teamBadge, height: Metric.teamBadge)
                    .padding(Metric.badgeRing * 0.75)
                    .background(Ink.card, in: Circle())
                    .alignmentGuide(.trailing) { $0[.trailing] - Metric.badgeRing - 1 }
                    .alignmentGuide(.bottom) { $0[.bottom] - Metric.badgeRing - 1 }
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if !inTray, let session, Self.click != nil {
                ClickTarget { Self.click?(session, $0) }
            }
        }
        // A team's faces leave the tooltip to their tray, which names them all.
        .modifier(FaceHelp(text: inTray ? nil : session == nil ? label ?? "" : "\(label ?? "Session"): click for its menu"))
        .accessibilityElement()
        .accessibilityLabel(label ?? "Session")
        .modifier(FaceActions(session: inTray ? nil : session))
    }

}

/// The face itself, on Core Animation layers.
private struct FaceImage: NSViewRepresentable {
    let spec: FaceSpec
    let ended: Bool
    let working: Bool

    func makeNSView(context: Context) -> FaceView { FaceView() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FaceView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }

    func updateNSView(_ view: FaceView, context: Context) { view.show(spec, ended: ended, working: working) }
}

/// A click AppKit handles on the press: it acts at once, where SwiftUI would wait out a row's double-click.
/// The action gets the view clicked, to show a menu under it.
struct ClickTarget: NSViewRepresentable {
    let action: (NSView) -> Void

    func makeNSView(context: Context) -> Target { Target() }

    func updateNSView(_ view: Target, context: Context) { view.action = action }

    final class Target: NSView {
        var action: ((NSView) -> Void)?

        nonisolated override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { action?(self) }
    }
}

/// A face a click acts on: its plate under the pointer.
private struct FacePlate: ViewModifier {
    let side: CGFloat
    let shown: Bool

    func body(content: Content) -> some View {
        if shown { content.facePlate(side) } else { content }
    }
}

/// A face's tooltip, or none where its container's says it.
private struct FaceHelp: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text { content.help(text) } else { content }
    }
}

/// VoiceOver presses a session's face as a click does (its menu), or focuses its session.
private struct FaceActions: ViewModifier {
    let session: String?

    func body(content: Content) -> some View {
        if let session, SessionFace.click != nil {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { SessionFace.click?(session, nil) }
                .accessibilityAction(named: "Focus") { SessionFace.doubleClick?(session) }
        } else {
            content
        }
    }
}

/// A face's slot when no session is on it: a dashed square.
struct EmptyFaceSlot: View {
    var size: CGFloat = Metric.faceRow

    var body: some View {
        RoundedRectangle(cornerRadius: size * FaceArt.corner, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            .foregroundStyle(.tertiary)
            .frame(width: size, height: size)
            .help("No session on it")
            .accessibilityElement()
            .accessibilityLabel("No session")
    }
}

// MARK: AppKit

/// A task no session works on, in its face slot: a plain tile with a silhouette, quieter than any face (2026-11-10).
final class NoSessionFace: NSView {
    nonisolated override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let side = min(bounds.width, bounds.height)
        let tile = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        Ink.labelFillNS.setFill()
        NSBezierPath(roundedRect: tile, xRadius: side * FaceArt.corner, yRadius: side * FaceArt.corner).fill()
        guard let image = KitIcon.noSession.nsImage(box: side * 0.6) else { return }
        let size = image.size
        image.tinted(Ink.quietMarkNS).draw(in: NSRect(x: tile.midX - size.width / 2, y: tile.midY - size.height / 2, width: size.width, height: size.height),
                                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

extension SessionItem {
    /// Its face's badge, on every face that shows one: failed, or waiting on the user (it asks, or pinged them).
    var faceBadge: FaceArt.Badge? { waitsOnUser ? (isRunning && status.state == .failed ? .failed : .needsYou) : nil }
    /// Its face's VoiceOver label: "registry: retry budget, asks", "…, ended", with ", new" while unread.
    var faceLabel: String { "\(name), \(isRunning ? status.title.lowercased() : "ended")" + (status.isNew ? ", new" : "") }
}
