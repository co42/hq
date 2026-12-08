import HQKit
import SwiftUI

/// One of a team's sessions under its top card, with its depth (1: a direct child) and its role.
struct TeamMember: Equatable, Identifiable {
    var session: SessionItem
    var depth: Int
    var role: RoleItem?
    var id: String { session.id }
}

/// What a session card shows (DESIGN.md §5): its session, and its team when it has one.
struct CardContent: Equatable {
    var session: SessionItem
    var role: RoleItem?
    /// Its sessions, depth first.
    var team: [TeamMember] = []
    /// Its team's rows show, inside the card.
    var open = false
    /// The selected session, when it is this card's or one of its rows'.
    var selected: String?
    /// The session a dragged item hovers: the card's own, or one of its rows'.
    var dropTarget: String?
    /// One of its sessions needs the user, who hasn't looked since.
    var blinking = false
    /// How many of its team's faces fit in its tray.
    var trayRoom = 6

    var everyone: [SessionItem] { [session] + team.map(\.session) }
}

/// A session on the grid (DESIGN.md §5): a raised card on one row: its face; its name over its role and its place; its
/// team's faces and their toggle; its state and how long it has lasted in one capsule. It glows while one of its sessions
/// needs the user (red when one failed), breathing until the user looks. Open, its team's rows join the card under a rule.
struct SessionCard: View {
    let content: CardContent
    let now: Date
    /// Where its tray and its state capsules sit in the card: the card's AppKit view takes their clicks.
    var placed: (Part, CGRect) -> Void = { _, _ in }
    @Environment(\.forcedPartState) private var forced
    @State private var hovering = false

    /// A part of the card its AppKit view takes clicks on: the team's tray, a session's state capsule.
    nonisolated enum Part: Hashable {
        case tray
        case state(String)
    }

    /// The card's coordinate space, for where its parts sit.
    nonisolated static let space = "session-card"
    /// Drawn alone, as it drags: no glow.
    private var alone = false

    /// The card alone, as it drags (DESIGN.md §5): its surface, hairline and content, no ring, tint or glow.
    static func dragged(_ content: CardContent, now: Date) -> SessionCard {
        var plain = content
        plain.selected = nil
        plain.dropTarget = nil
        plain.blinking = false
        plain.open = false
        var card = SessionCard(plain, now: now)
        card.alone = true
        return card
    }

    /// One of a team's rows on a small card of its own, as it drags.
    static func draggedRow(_ member: TeamMember, now: Date) -> some View {
        TeamRow(member: member, now: now, selected: false, dropTarget: false)
            .surface(radius: Radius.row)
    }

    init(_ content: CardContent, now: Date, placed: @escaping (Part, CGRect) -> Void = { _, _ in }) {
        self.content = content
        self.now = now
        self.placed = placed
    }

    /// In a tray at `frame` (the card's coordinates): each face shown and the toggle, where they sit.
    static func traySpots(_ content: CardContent, in frame: CGRect) -> (faces: [(id: String, rect: CGRect)], toggle: CGRect) {
        let side = Metric.faceTeam
        let y = frame.midY - side / 2
        let faces = content.open ? [] : trayFaces(content).shown.enumerated().map { index, member in
            (member.id, CGRect(x: frame.minX + CGFloat(index) * (side + Space.xs), y: y, width: side, height: side))
        }
        return (faces, CGRect(x: frame.maxX - Metric.teamToggle, y: frame.midY - Metric.teamToggle / 2, width: Metric.teamToggle, height: Metric.teamToggle))
    }

    /// A card with no team, as the gallery shows it.
    init(session: SessionItem, now: Date, selected: Bool = false, dropTarget: Bool = false, blinking: Bool = false) {
        self.init(CardContent(session: session, selected: selected ? session.id : nil, dropTarget: dropTarget ? session.id : nil,
                              blinking: blinking), now: now)
    }

    /// How many 26 pt faces fit in a team's tray on a card this wide, after chips of at least `Metric.teamName` on its second
    /// line: two and "+N" at least (T-901).
    static func trayRoom(_ width: CGFloat) -> Int {
        let fixed = Space.md * 2 + Metric.faceCard + Space.md + Metric.teamName + Space.sm + Metric.teamToggle
        return max(3, Int((width - fixed) / (Metric.faceTeam + Space.xs)))
    }

    /// An open card's height: its row, the rule, a row per session.
    static func openHeight(rows: Int) -> CGFloat {
        Metric.card + rowsTop + Metric.teamRow * CGFloat(rows) + Space.xs + Metric.lineGap
    }

    /// The first row's top, under the card's row.
    static var rowsTop: CGFloat { Space.xs }

    /// A row's face, in its row: in from the card by its depth.
    static func rowFace(depth: Int) -> CGRect {
        CGRect(x: Space.md + indent(depth), y: (Metric.teamRow - Metric.faceTeamRow) / 2, width: Metric.faceTeamRow, height: Metric.faceTeamRow)
    }

    /// How far a row sits in: a level each, deeper ones as the third.
    static func indent(_ depth: Int) -> CGFloat { Metric.teamIndent * CGFloat(min(max(depth, 1), 3) - 1) }

    /// The open card's row at a height, counted from its first: below zero above the rows, past the last below them.
    static func rowIndex(atY y: CGFloat) -> Int { Int(((y - Metric.card - rowsTop) / Metric.teamRow).rounded(.down)) }

    /// The open card's row `index`, on a card this wide.
    static func rowFrame(index: Int, width: CGFloat) -> CGRect {
        CGRect(x: Space.sm, y: Metric.card + rowsTop + CGFloat(index) * Metric.teamRow, width: width - Space.sm * 2, height: Metric.teamRow)
    }

    /// What a press on a card reaches (DESIGN.md §5, §18): its team's toggle, a state capsule, a face in its tray, or a
    /// session's row, on its face or not.
    enum Hit: Equatable, CustomStringConvertible {
        case toggle
        case state(String)
        case trayFace(String)
        case row(String, face: Bool)

        /// The session whose row it is, and whether on its face.
        var row: (id: String, face: Bool)? { if case .row(let id, let face) = self { (id, face) } else { nil } }

        var description: String {
            switch self {
            case .toggle: "team toggle"
            case .state(let id): "state capsule \(id.prefix(8))"
            case .trayFace(let id): "team face \(id.prefix(8))"
            case .row(let id, let face): "\(face ? "face" : "row") \(id.prefix(8))"
            }
        }
    }

    /// What's under a point of a card, as SwiftUI laid out its parts: on the grid the whole card is its session's row, open
    /// each of its team's sessions has one under it.
    static func hit(_ content: CardContent, parts: [Part: CGRect], at point: CGPoint, open: Bool, width: CGFloat) -> Hit? {
        let reach = -Metric.lineGap
        let spots = content.team.isEmpty ? nil : traySpots(content, in: parts[.tray] ?? .zero)
        if let spots, spots.toggle.insetBy(dx: reach, dy: reach).contains(point) { return .toggle }
        if let id = content.everyone.first(where: { parts[.state($0.id)]?.contains(point) == true })?.id { return .state(id) }
        if let face = spots?.faces.first(where: { $0.rect.contains(point) }) { return .trayFace(face.id) }
        return row(content, at: point, open: open, width: width).map { .row($0.id, face: $0.face) }
    }

    /// The session whose row is under a point of a card, and whether the point is on its face.
    static func row(_ content: CardContent, at point: CGPoint, open: Bool, width: CGFloat) -> (id: String, face: Bool)? {
        if !open || point.y < Metric.card { return (content.session.id, SessionGrid.CardView.face.contains(point)) }
        let index = rowIndex(atY: point.y)
        guard content.team.indices.contains(index) else { return nil }
        let member = content.team[index]
        let face = rowFace(depth: member.depth).offsetBy(dx: 0, dy: rowFrame(index: index, width: width).minY)
        return (member.id, face.insetBy(dx: -Metric.lineGap, dy: -Metric.lineGap).contains(point))
    }

    var session: SessionItem { content.session }
    private var closed: Bool { !session.isRunning }
    private var hovered: Bool { forced.map { $0 == .hover } ?? hovering }
    private var selected: Bool { content.selected == session.id }
    private var dropTarget: Bool { content.dropTarget == session.id }

    var body: some View {
        VStack(spacing: 0) {
            top
            if content.open { rows }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(glow: glow, breathing: content.blinking, lifted: content.open || (hovered && !dropTarget), tint: tint, wash: wash)
        .overlay {
            if selected || dropTarget {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Ink.accent, lineWidth: Metric.selectionRing)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .onHover { hovering = $0 }
        .animation(Motion.lift, value: hovered)
        .coordinateSpace(.named(Self.space))
    }

    // MARK: The card's row

    private var top: some View {
        HStack(spacing: Space.md) {
            SessionFace(session, size: Metric.faceCard, badged: false)
                .background {
                    // Richer marks (Settings › Appearance): the face sits a little above its card.
                    if Look.shared.richMarks {
                        RoundedRectangle(cornerRadius: Metric.faceCard * FaceArt.corner, style: .continuous)
                            .fill(Ink.card)
                            .shadow(color: Ink.shadowLit.color, radius: Metric.shadowNearRadius * 4, y: Metric.shadowNearY * 2)
                    }
                }
                .uiTestAnchor("card-face:\(session.id)")
            // Two lines at every width (T-901): the name, its state capsule; its chips, then its team's tray.
            VStack(alignment: .leading, spacing: Space.xs) {
                // The capsule's time goes before the name is cut (T-964).
                ViewThatFits(in: .horizontal) {
                    nameLine(whole: true)
                    nameLine(whole: false)
                }
                // The tray's height on every card, so names and states line up along a row.
                HStack(spacing: Space.sm) {
                    chips
                    Spacer(minLength: 0)
                    if !content.team.isEmpty { trayView.fixedSize() }
                }
                .frame(height: Metric.faceTeam)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.md)
        .frame(height: Metric.card)
        .help(help)
    }

    /// The name then its capsule: whole, both whole with the capsule's time; else the name cut, the capsule without it.
    private func nameLine(whole: Bool) -> some View {
        HStack(spacing: Space.sm) {
            Text(session.name)
                .kitType(.titleStrong)
                .fontWeight(closed ? .medium : nil)
                .foregroundStyle(closed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .truncationMode(.tail)
                .fixedSize(horizontal: whole, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .uiTestAnchor("card-name:\(session.id)")
            SessionStatePill(session: session, now: now, timed: whole, opens: !alone)
                .uiTestAnchor("card-state:\(session.id)")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { placed(.state(session.id), $0) }
        }
    }

    private var help: String {
        if closed && !content.team.isEmpty { return "\(session.name). Closed; it stays while its sessions run." }
        let name = session.waitReason.map { "\(session.name): \($0)" } ?? session.name
        return session.isRunning ? [name, session.modelHelp].compactMap(\.self).joined(separator: "\n") : name
    }

    /// Its role, `repo · branch` and what it runs on, shortening on a narrow card: the branch goes first, then the model,
    /// then the repository cuts in its middle (T-901).
    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            chipLine(place: session.place, model: true)
            chipLine(place: session.repo, model: true)
            chipLine(place: session.repo, model: false)
            chipLine(place: session.repo, model: false, cuts: true)
        }
    }

    private func chipLine(place: String, model: Bool, cuts: Bool = false) -> some View {
        HStack(spacing: Space.sm) {
            if let role = content.role { RoleChip(role: role).opacity(closed ? 0.6 : 1).fixedSize() }
            if cuts { FactChip(text: place, truncation: .middle) } else { FactChip(text: place).fixedSize() }
            if model { ModelChip(session: session).fixedSize() }
        }
    }

    // MARK: Glow

    /// One of its sessions needs the user: the card glows orange, red when one failed.
    private var glow: Color? {
        guard !dropTarget, !alone else { return nil }
        let running = content.everyone.filter(\.isRunning)
        if running.contains(where: { $0.status.state == .failed }) { return Ink.failedLight.color }
        return running.contains(where: \.waitsOnUser) ? Ink.needsYouLight.color : nil
    }

    /// One of its sessions works: a faint light of work in motion while state light is on.
    private var wash: Color? {
        guard !dropTarget, !alone else { return nil }
        return content.everyone.contains { $0.isRunning && [.working, .compacting].contains($0.status.state) } ? Ink.workingLight.color : nil
    }

    private var tint: Color? {
        if dropTarget { return Ink.dropFill.color }
        return selected ? Ink.sessionSelection.color : nil
    }
}

