import HQKit
import SwiftUI

extension SessionCard {
    // MARK: The team's tray

    var trayView: some View {
        HStack(spacing: Space.xs) {
            if content.open {
                Text(numbers: "\(content.team.count) session\(content.team.count == 1 ? "" : "s")", in: .secondary)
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
                        Text(verbatim: "+\(faces.more)")
                            .kitType(.meta)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Metric.pillPadding)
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
    var trayTip: String {
        content.team.map { member in
            "\(member.session.name)\(member.role.map { " · \($0.name)" } ?? ""): \(member.session.stateWords)"
        }.joined(separator: "\n")
    }

    // MARK: The team's rows

    var rows: some View {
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
            Rectangle().fill(Ink.rowRule).frame(height: 1).padding(.horizontal, Space.sm)
        }
        .padding(.horizontal, Space.sm)
    }
}

/// A team's toggle (DESIGN.md §5): › at rest, ⌄ with an accent tint while its rows show. Its card takes the click.
struct TeamToggle: View {
    let id: String
    let open: Bool
    let count: Int
    @State private var hovering = false

    var body: some View {
        KitIcon.disclosure.image(Metric.iconMark)
            .rotationEffect(.degrees(open ? 90 : 0))
            .foregroundStyle(open || hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .frame(width: Metric.teamToggle, height: Metric.teamToggle)
            .hoverPlate(.circle)
            .background(open ? AnyShapeStyle(Ink.onFill.color) : AnyShapeStyle(Ink.chipFill), in: Circle())
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(Motion.lift, value: open)
            .help("\(open ? "Hide" : "Show") its \(count) session\(count == 1 ? "" : "s") (⌘\(open ? "↑" : "↓"))")
            .uiTestAnchor("team-toggle:\(id)")
    }
}

/// One of an open team's sessions (DESIGN.md §5): its face, name, role, place, time and state; deeper levels in, with an elbow.
struct TeamRow: View {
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
            // The name comes first: on a narrow row the chips shorten as a card's do (T-901), the role chip down to
            // its initial, then none; its capsule has no word on a team row (T-1228, room for Model + tokens), only
            // its glyph and time, the time going last, its glyph alone; the name is never cut.
            ViewThatFits(in: .horizontal) {
                line(place: session.place, model: true)
                line(place: session.repo, model: true)
                line(place: session.repo, model: true, roleInitial: true)
                line(place: session.repo, model: false, roleInitial: true)
                line(place: nil, model: false, roleInitial: true)
                line(place: nil, model: false, role: false)
                line(place: nil, model: false, role: false, timed: false)
            }
        }
        .padding(.leading, SessionCard.indent(member.depth))
        .padding(.horizontal, Space.sm)
        .frame(height: Metric.teamRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
            if selected || dropTarget {
                shape.fill(dropTarget ? Ink.dropFill.color : Ink.sessionSelection.color).overlay(shape.strokeBorder(Ink.accent, lineWidth: Metric.badgeRing * 0.75))
            } else if hovering {
                shape.fill(Ink.hover) // lint: ok a row's hover, its shape is Radius.row
            }
        }
        .overlay(alignment: .topLeading) { if member.depth > 1 { Elbow(depth: member.depth) } }
        .onHover { hovering = $0 }
        .help(session.waitReason.map { "\(session.name): \($0)" } ?? session.name)
    }

    /// Its name whole, the chips asked for (the role chip full or its initial) and its wordless capsule, timed or not.
    private func line(place: String?, model: Bool, role: Bool = true, roleInitial: Bool = false, timed: Bool = true) -> some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text(session.name)
                    .kitType(.secondary)
                    .fontWeight(.medium)
                    .foregroundStyle(session.isRunning ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .fixedSize(horizontal: timed, vertical: false)
                    .uiTestAnchor("team-row-name:\(session.id)")
                if role, let chip = member.role {
                    RoleChip(role: chip, initial: roleInitial).fixedSize()
                        .uiTestAnchor("team-row-role:\(session.id)")
                }
                if let place {
                    FactChip(text: place).fixedSize()
                        .uiTestAnchor("team-row-place:\(session.id)")
                }
                if model {
                    ModelChip(session: session).fixedSize()
                        .uiTestAnchor("team-row-model:\(session.id)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SessionStatePill(session: session, now: now, timed: timed, opens: true, wordless: true)
                .uiTestAnchor("team-row-state:\(session.id)")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SessionCard.space)) } action: { placed($0) }
        }
    }
}

/// The line from a row's parent down and into it.
struct Elbow: View {
    let depth: Int

    var body: some View {
        let x = Space.sm + SessionCard.indent(depth - 1) + Metric.faceTeamRow / 2 - 1
        let middle = Metric.teamRow / 2
        let turn = Space.sm
        Path { path in
            path.move(to: CGPoint(x: x, y: -Space.xs))
            path.addLine(to: CGPoint(x: x, y: middle - turn))
            path.addQuadCurve(to: CGPoint(x: x + turn, y: middle), control: CGPoint(x: x, y: middle))
            path.addLine(to: CGPoint(x: x + Metric.faceTeamRow / 2 - 1, y: middle))
        }
        .stroke(Ink.separator, style: StrokeStyle(lineWidth: Metric.badgeRing * 0.75, lineCap: .round))
        .allowsHitTesting(false)
    }
}

