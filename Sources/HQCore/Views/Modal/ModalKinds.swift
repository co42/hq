import AppKit
import HQKit
import SwiftUI

/// The modal's text column: a readable width, centered, scrolling. Back to it from an expanded block, it's scrolled where
/// it was (T-490).
struct ModalPage<Content: View>: View {
    var width = Metric.pageWidth
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var model
    @Environment(\.modalRoute) private var route
    @State private var position = ScrollPosition(edge: .top)
    /// What shows of the content, and how far it scrolls: kept aside, so scrolling draws nothing again.
    @State private var shown = ScrollShown()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) { content }
                .frame(maxWidth: width, alignment: .leading)
                .padding(.horizontal, Space.xxl)
                .gridArea("modal-column", inset: Space.xxl, within: "modal")
                .padding(.vertical, Space.xl)
                .frame(maxWidth: .infinity)
                .coordinateSpace(.modalPage)
                .environment(\.revealInPage, PageReveal(scroll: reveal))
                .overlayScrollBar()
                .uiTestAnchors()
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollPlace.self) { ScrollPlace(offset: $0.contentOffset.y, reach: $0.contentSize.height - $0.containerSize.height, height: $0.containerSize.height) } action: { _, place in
            shown.place = place
            guard let route else { return }
            // Back to it: its first layout scrolls where it was, before anything new is kept.
            if model.restoreScroll == route {
                guard place.reach > 0 else { return }
                model.restoreScroll = nil
                if let target = model.pageOffsets[route] { position.scrollTo(y: min(target, place.reach)) }
                return
            }
            model.pageOffsets[route] = place.offset
        }
    }

    /// Scrolls to a rect of the content, centered, unless it shows already, clear of the find bar at the foot.
    private func reveal(_ rect: CGRect) {
        guard let place = shown.place else { return }
        let margin = Metric.findBarClearance
        guard rect.minY < place.offset || rect.maxY > place.offset + place.height - margin else { return }
        position.scrollTo(y: min(max(rect.midY - place.height / 2, 0), max(place.reach, 0)))
    }
}

/// How far a page is scrolled, how far it can be, and how tall it shows.
private struct ScrollPlace: Equatable {
    let offset: CGFloat
    let reach: CGFloat
    var height: CGFloat = 0
}

/// A page's last scroll place, kept outside SwiftUI's state: scrolling draws nothing again.
private final class ScrollShown {
    var place: ScrollPlace?
}

