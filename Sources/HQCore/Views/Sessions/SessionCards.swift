import AppKit
import HQKit
import SwiftUI

/// The Sessions section's cards (DESIGN.md §5): the grid of top-level sessions, and the place of the one team open, whose
/// card the page draws over the cards under it and the next sections, so nothing on the page moves.
struct SessionCards: View {
    let width: CGFloat
    @Environment(AppModel.self) private var model
    @State private var link = GridLink()

    var body: some View {
        let roots = model.shownRoots
        SessionGrid(sessions: roots, width: width, link: link)
            .overlay(alignment: .topLeading) {
                if let open = model.openTeam, let index = roots.firstIndex(where: { $0.id == open }) {
                    let content = model.cardContent(roots[index], open: open, selected: model.selectedSession, width: SessionGrid.itemWidth(width))
                    if content.open {
                        let frame = SessionGrid.frame(of: index, width: width)
                        Color.clear
                            .frame(width: frame.width, height: SessionCard.openHeight(rows: content.team.count))
                            .anchorPreference(key: OpenTeamPlace.self, value: .bounds) { OpenTeamPlace.Place(card: $0, content: content, link: link) }
                            .allowsHitTesting(false)
                            .padding(.leading, frame.minX)
                            .padding(.top, frame.minY)
                    }
                }
            }
            .transformAnchorPreference(key: OpenTeamPlace.self, value: .bounds) { $0?.cards = $1 }
    }
}

/// The open team's card and where it sits: the card, the grid and the Sessions section, which the page reads.
struct OpenTeamPlace: PreferenceKey {
    struct Place: Equatable {
        var card: Anchor<CGRect>
        var content: CardContent
        let link: GridLink
        var cards: Anchor<CGRect>?
        var section: Anchor<CGRect>?

        static func == (a: Place, b: Place) -> Bool {
            a.card == b.card && a.content == b.content && a.link === b.link && a.cards == b.cards && a.section == b.section
        }
    }

    static let defaultValue: Place? = nil
    static func reduce(value: inout Place?, nextValue: () -> Place?) { value = value ?? nextValue() }
}

/// The open team's card, drawn once over the page's column: over every section after Sessions, its clicks too, and cut
/// where Sessions' pinned header and its band cover it.
struct OpenTeamLayer: View {
    let place: OpenTeamPlace.Place
    let end: PageEnd
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            let card = proxy[place.card]
            let section = place.section.map { proxy[$0] } ?? card
            let cards = place.cards.map { proxy[$0] } ?? card
            let reach = Metric.shadowReach
            let cut = Cut(fromTop: card.minY - reach - section.minY, span: section.height, header: cards.minY - section.minY - SessionsSection.headerGap)
            OpenTeam(content: place.content, now: model.now, link: place.link)
                .frame(width: card.width, height: card.height)
                // Room for its shadow and glow: only the band cuts it.
                .padding(reach)
                // The window over the card moves down by the cut, the card back to its place: render side, as the header follows.
                .visualEffect { content, proxy in content.offset(y: card.minY - reach - proxy.frame(in: .named(Self.space)).minY) } // grid: ok back in place
                .clipped()
                .visualEffect { content, proxy in content.offset(y: cut.depth(proxy)) } // grid: ok follows the band
                .position(x: card.midX, y: card.midY) // grid: ok the card's place on the grid
                .onChange(of: card.maxY, initial: true) { end.openBottom = $1 }
                .onDisappear { end.openBottom = 0 }
        }
        .coordinateSpace(.named(Self.space))
    }

    nonisolated static let space = "open-team"

    /// How much of the card's window, its shadow's room around it, Sessions' pinned header band covers, from the window's place under the section's top.
    struct Cut {
        let fromTop: CGFloat
        let span: CGFloat
        let header: CGFloat

        nonisolated func depth(_ proxy: GeometryProxy) -> CGFloat {
            let top = proxy.frame(in: .scrollView).minY, section = top - fromTop
            // No band until the header pins, as PinnedHeader draws it.
            guard section < 0.5 else { return 0 }
            let foot = PinFollow.bandFoot(top: section, height: header, span: span, gap: PageStack.gap)
            return min(max(0, foot - top), proxy.size.height)
        }
    }
}

/// What the grid and its open team share: the keyboard, the drop menu, the rows to scroll to.
final class GridLink {
    weak var coordinator: SessionGrid.Coordinator?
    weak var team: TeamCardView?
}

extension AppModel {
    /// What a card shows: its session and role, its team, and the selection, the open team and blinking among them.
    func cardContent(_ session: SessionItem, tree: SessionTree? = nil, open: SessionItem.ID?, selected: SessionItem.ID?, width: CGFloat) -> CardContent {
        let tree = tree ?? sessionTree
        let team = self.team(of: session.id, in: tree).map { TeamMember(session: $0.session, depth: $0.depth, role: role(named: $0.session.role)) }
        let everyone = [session] + team.map(\.session)
        return CardContent(session: session, role: role(named: session.role), team: team, open: open == session.id && !team.isEmpty,
                           selected: everyone.contains { $0.id == selected } ? selected : nil,
                           blinking: everyone.contains(where: blinks), trayRoom: SessionCard.trayRoom(width))
    }
}
