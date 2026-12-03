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

    private var session: SessionItem { content.session }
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.spoken(content))
        .accessibilityAddTraits(.isButton)
    }

    /// "registry: ready for more customers, idle, 5 sessions, 1 asks a question".
    static func spoken(_ content: CardContent) -> String {
        let session = content.session
        var parts = [session.name, (session.waitReason ?? session.stateWords).lowercased()]
        guard !content.team.isEmpty else { return parts.joined(separator: ", ") + (session.status.isNew ? ", new" : "") }
        parts.append("\(content.team.count) session\(content.team.count == 1 ? "" : "s")")
        let asking = content.team.map(\.session).filter(\.waitsOnUser)
        for words in Set(asking.map(\.stateWords)).sorted() {
            let count = asking.filter { $0.stateWords == words }.count
            parts.append("\(count) " + (count == 1 ? words.lowercased() : plural(words)))
        }
        return parts.joined(separator: ", ")
    }

    private static func plural(_ words: String) -> String {
        switch words {
        case "Asks a question": "ask a question"
        case "Wants permission": "want permission"
        case "Plan ready": "have a plan ready"
        default: words.lowercased()
        }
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
                            .shadow(color: Ink.shadowLit, radius: Metric.shadowNearRadius * 4, y: Metric.shadowNearY * 2)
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

    // MARK: The team's tray

    private var trayView: some View {
        HStack(spacing: Space.xs) {
            if content.open {
                Text("\(content.team.count) session\(content.team.count == 1 ? "" : "s")")
                    .kitType(.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            } else {
                let faces = Self.trayFaces(content)
                HStack(spacing: Space.xs) {
                    ForEach(faces.shown) { member in
                        SessionFace(team: member.session)
                            .uiTestAnchor("tray-face:\(member.session.id)")
                    }
                    if faces.more > 0 {
                        Text("+\(faces.more)")
                            .kitType(.meta)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Space.xs + 2)
                            .frame(minWidth: Metric.faceTeam, minHeight: Metric.chipHeight + Space.xs)
                            .background(Ink.chipFill, in: Capsule())
                    }
                }
                .help(trayTip)
            }
            TeamToggle(id: session.id, open: content.open, count: content.team.count)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { placed(.tray, $0) }
    }

    /// The faces that fit, in their order; one that needs the user is never behind "+N".
    static func trayFaces(_ content: CardContent) -> (shown: [TeamMember], more: Int) {
        let team = content.team
        let room = max(content.trayRoom, 2)
        guard team.count > room else { return (team, 0) }
        var keep = Set(team.filter { $0.session.waitsOnUser }.prefix(room - 1).map(\.id))
        for member in team where keep.count < room - 1 { keep.insert(member.id) }
        let shown = team.filter { keep.contains($0.id) }
        return (shown, team.count - shown.count)
    }

    /// Every session of the team, with its role and state.
    private var trayTip: String {
        content.team.map { member in
            "\(member.session.name)\(member.role.map { " · \($0.name)" } ?? ""): \(member.session.stateWords)"
        }.joined(separator: "\n")
    }

    // MARK: The team's rows

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(content.team) { member in
                TeamRow(member: member, now: now, selected: content.selected == member.id, dropTarget: content.dropTarget == member.id) {
                    placed(.state(member.id), $0)
                }
            }
        }
        .padding(.top, Self.rowsTop)
        .padding(.bottom, Space.xs + Metric.lineGap)
        .overlay(alignment: .top) {
            Rectangle().fill(Ink.rowRule).frame(height: 1).padding(.horizontal, Space.xs + 2)
        }
        .padding(.horizontal, Space.xs + 2)
    }

    // MARK: Glow

    /// One of its sessions needs the user: the card glows orange, red when one failed.
    private var glow: Color? {
        guard !dropTarget, !alone else { return nil }
        let running = content.everyone.filter(\.isRunning)
        if running.contains(where: { $0.status.state == .failed }) { return Ink.failed }
        return running.contains(where: \.waitsOnUser) ? Ink.needsYou : nil
    }

    /// One of its sessions works: a faint light of work in motion while state light is on.
    private var wash: Color? {
        guard !dropTarget, !alone else { return nil }
        return content.everyone.contains { $0.isRunning && [.working, .compacting].contains($0.status.state) } ? Ink.motion.mark : nil
    }

    private var tint: Color? {
        if dropTarget { return Ink.dropFill }
        return selected ? Ink.cardSelection : nil
    }
}

/// A team's toggle (DESIGN.md §5): › at rest, ⌄ with an accent tint while its rows show. Its card takes the click.
private struct TeamToggle: View {
    let id: String
    let open: Bool
    let count: Int
    @State private var hovering = false

    var body: some View {
        KitIcon.disclosure.image(Metric.iconMark)
            .rotationEffect(.degrees(open ? 90 : 0))
            .foregroundStyle(open ? AnyShapeStyle(Ink.accentText) : hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .frame(width: Metric.teamToggle, height: Metric.teamToggle)
            .hoverPlate(.circle)
            .background(open ? AnyShapeStyle(Ink.accentTint.fill) : AnyShapeStyle(Ink.chipFill), in: Circle())
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(Motion.lift, value: open)
            .help("\(open ? "Hide" : "Show") its \(count) session\(count == 1 ? "" : "s") (⌘\(open ? "↑" : "↓"))")
            .uiTestAnchor("team-toggle:\(id)")
    }
}

/// One of an open team's sessions (DESIGN.md §5): its face, name, role, place, time and state; deeper levels in, with an elbow.
private struct TeamRow: View {
    let member: TeamMember
    let now: Date
    let selected: Bool
    let dropTarget: Bool
    /// Where its state capsule sits in the card.
    var placed: (CGRect) -> Void = { _ in }
    @State private var hovering = false

    private var session: SessionItem { member.session }

    var body: some View {
        HStack(spacing: Space.sm) {
            SessionFace(session, size: Metric.faceTeamRow, badged: false)
            // The name comes first: on a narrow card the chips shorten as the card's do, down to none (T-901), then the
            // capsule's time goes (T-964), then the name is cut.
            ViewThatFits(in: .horizontal) {
                line(place: session.place, model: true)
                line(place: session.repo, model: true)
                line(place: session.repo, model: false)
                line(place: nil, model: false)
                line(place: nil, model: false, role: false)
                line(place: nil, model: false, role: false, timed: false)
            }
        }
        .padding(.leading, SessionCard.indent(member.depth))
        .padding(.horizontal, Space.xs + 2)
        .frame(height: Metric.teamRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
            if selected || dropTarget {
                shape.fill(dropTarget ? Ink.dropFill : Ink.cardSelection).overlay(shape.strokeBorder(Ink.accent, lineWidth: Metric.badgeRing * 0.75))
            } else if hovering {
                shape.fill(Ink.hoverFill)
            }
        }
        .overlay(alignment: .topLeading) { if member.depth > 1 { Elbow(depth: member.depth) } }
        .onHover { hovering = $0 }
        .help(session.waitReason.map { "\(session.name): \($0)" } ?? session.name)
    }

    /// Its name whole, the chips asked for and its timed capsule; untimed, the name cut and no chips.
    private func line(place: String?, model: Bool, role: Bool = true, timed: Bool = true) -> some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text(session.name)
                    .kitType(.title)
                    .fontWeight(.medium)
                    .foregroundStyle(session.isRunning ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .fixedSize(horizontal: timed, vertical: false)
                if role, let chip = member.role { RoleChip(role: chip).fixedSize() }
                if let place { FactChip(text: place).fixedSize() }
                if model { ModelChip(session: session).fixedSize() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SessionStatePill(session: session, now: now, timed: timed, opens: true)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SessionCard.space)) } action: { placed($0) }
        }
    }
}

/// The line from a row's parent down and into it.
private struct Elbow: View {
    let depth: Int

    var body: some View {
        let x = Space.xs + 2 + SessionCard.indent(depth - 1) + Metric.faceTeamRow / 2 - 1
        let middle = Metric.teamRow / 2
        let turn = Space.xs + 2
        Path { path in
            path.move(to: CGPoint(x: x, y: -Space.xs))
            path.addLine(to: CGPoint(x: x, y: middle - turn))
            path.addQuadCurve(to: CGPoint(x: x + turn, y: middle), control: CGPoint(x: x, y: middle))
            path.addLine(to: CGPoint(x: x + Metric.faceTeamRow / 2 - 1, y: middle))
        }
        .stroke(Ink.boxFrame, style: StrokeStyle(lineWidth: Metric.badgeRing * 0.75, lineCap: .round))
        .allowsHitTesting(false)
    }
}

/// A session's state and how long it has lasted, in one capsule (T-964): its glyph, then "Asks · 11m"; orange (red when
/// failed) and semibold when it needs the user. Cards, team rows and the session's window draw it; the full sentence and
/// since when are in its tooltip.
struct SessionStatePill: View {
    let session: SessionItem
    let now: Date
    /// In the session window's header: a step taller, its type and fill beside the model pill.
    var tall = false
    /// With how long it has lasted: false where the name would be cut, the time then in its tooltip only.
    var timed = true
    /// On a card or a team's row: a click opens its session's window, so it shows a plate under the pointer.
    var opens = false

    private var needsYou: Bool { (session.isRunning && session.waitsOnUser) || session.startTrouble != nil }
    private var failed: Bool { session.status.state == .failed || session.startTrouble != nil }
    private var neutral: AnyShapeStyle { tall ? AnyShapeStyle(Ink.labelFill) : AnyShapeStyle(Ink.chipFill) }

    private var tone: (text: AnyShapeStyle, fill: AnyShapeStyle) {
        if needsYou { return failed ? (AnyShapeStyle(Ink.failedText), AnyShapeStyle(Ink.failedFill)) : (AnyShapeStyle(Ink.needsYouText), AnyShapeStyle(Ink.needsYouFill)) }
        if session.status.isNew { return (AnyShapeStyle(.primary), neutral) }
        if session.status.state == .working || session.status.state == .compacting { return (AnyShapeStyle(Ink.motion.text), AnyShapeStyle(Ink.motion.fill)) }
        return (AnyShapeStyle(.secondary), neutral)
    }

    /// "Asks · 11m", or "Asks" untimed.
    static func words(_ session: SessionItem, now: Date, timed: Bool = true) -> String {
        timed ? "\(session.stateShort) · \(Elapsed.short(from: session.stateSince, to: now))" : session.stateShort
    }

    /// "Wants to run Bash", then "Since Wed 2 Dec at 18:20".
    static func help(_ session: SessionItem, now: Date) -> String {
        "\(session.waitReason ?? session.stateWords)\n\(RowDate.help("Since", session.stateSince, now: now))"
    }

    var body: some View {
        HStack(spacing: Space.xs + 2) {
            SessionGlyph(kind: session.startTrouble != nil ? .failed : session.showsPinged ? .ping : session.isRunning ? SessionGlyphKind(session.status) : .ended)
            Text(Self.words(session, now: now, timed: timed))
                .kitType(tall ? .callout : .secondary)
                .fontWeight(needsYou ? .semibold : .medium)
                .monospacedDigit()
                .foregroundStyle(tone.text)
                .contentTransition(.numericText())
                .lineLimit(1)
        }
        .padding(.leading, Space.xs)
        .padding(.trailing, Space.sm + 2)
        .frame(height: tall ? Metric.statePill + Space.xs : Metric.statePill)
        .background(tone.fill, in: Capsule())
        .hoverPlate(.capsule, over: true, shown: opens)
        .fixedSize()
        .help(Self.help(session, now: now) + (opens ? "\nClick to open its window" : ""))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.stateWords), \(Elapsed.spoken(from: session.stateSince, to: now))")
    }
}

extension SessionItem {
    /// Its capsule's word (T-964): "Asks", "Permission", "Plan ready", "Pinged", "Working"; the sentence is `stateWords`.
    var stateShort: String {
        if startTrouble == nil, !restarting, isRunning, !showsPinged, status.state == .waiting(.permission) { return "Permission" }
        return stateWords == "Asks a question" ? "Asks" : stateWords
    }

    /// When its state began: when it ended for a closed one.
    var stateSince: Date { isRunning ? status.since : closedAt ?? status.since }

    /// "Working", "Asks a question", "Wants permission", "Done": its whole state, for tooltips, menus and VoiceOver; the
    /// capsule says `stateShort`.
    var stateWords: String {
        if let startTrouble { return startTrouble.title }
        if restarting { return "Restarting" }
        guard isRunning else { return "Ended" }
        if showsPinged { return "Pinged" }
        return status.state == .waiting(.question) ? "Asks a question" : status.title
    }

    /// Its capsule says Pinged (T-893): at its prompt with a ping the user hasn't seen; a working one keeps Working and glows.
    var showsPinged: Bool {
        isRunning && ping != nil && startTrouble == nil && !restarting && !status.needsYou && ![.working, .compacting].contains(status.state)
    }
}

/// A running session's model, effort and context on a pill, "Opus VH · 442k", the whole of it on hover (T-446, T-475).
struct ModelChip: View {
    let session: SessionItem
    /// Beside the session window's state pill: its height and type.
    var tall = false
    /// Absent where a card is drawn alone (a drag's image): no version line there.
    @Environment(AppModel.self) private var model: AppModel?

    var body: some View {
        if session.isRunning, let line = session.modelLine {
            let help = [session.modelHelp ?? line, session.claudeVersionLine(installed: model?.installedClaude)].compactMap(\.self).joined(separator: "\n")
            Group {
                if tall {
                    Text(line)
                        .kitType(.callout)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .padding(.horizontal, Space.sm + 2)
                        .frame(height: Metric.statePill + Space.xs)
                        .background(Ink.labelFill, in: Capsule())
                } else {
                    FactChip(text: line)
                }
            }
            .fixedSize()
            .help(help)
            .accessibilityLabel(help)
        }
    }
}
