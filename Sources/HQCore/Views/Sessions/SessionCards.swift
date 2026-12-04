import AppKit
import HQKit
import SwiftUI

/// The Sessions section's cards (DESIGN.md §5): the grid of top-level sessions, and the one team open, its card floating
/// over the cards under it and the next section, so nothing on the page moves.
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
                        OpenTeam(content: content, now: model.now, link: link)
                            .frame(width: frame.width, height: SessionCard.openHeight(rows: content.team.count))
                            // Where it ends on the page, which makes room past its end for it.
                            .background { GeometryReader { Color.clear.preference(key: OpenTeamBottom.self, value: $0.frame(in: .named(PageEnd.space)).maxY) } }
                            .padding(.leading, frame.minX)
                            .padding(.top, frame.minY)
                    }
                }
            }
    }
}

/// The open team card's bottom in the page's content; 0 while no team is open.
struct OpenTeamBottom: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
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
