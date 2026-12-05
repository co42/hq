import SwiftUI

/// Where a section's header pins while its section scrolls under the toolbar (DESIGN.md §4).
struct PinLine: Equatable {
    /// The toolbar's height over the page: a pinned header sits right under it, at the scroll view's visible top.
    var bar: CGFloat
    /// The column's leading inset and the scroll view's width: the band behind a pinned header spans the window.
    var inset: CGFloat
    var width: CGFloat
    /// The space between sections: the next header pushes this one away as it arrives.
    var gap: CGFloat
    var mood: SkyMood
}

extension EnvironmentValues {
    @Entry var pinLine: PinLine?
    /// The height of the section whose header reads it.
    @Entry var pinSpan: CGFloat = 0
    /// Its header is pinned under the toolbar: it draws slimmer.
    @Entry var headerPinned = false
}

extension View {
    /// A section whose header pins: tells the header how far it may follow.
    func pinsItsHeader() -> some View { modifier(PinnedSection()) }

    /// Pins under the toolbar while its section scrolls past, on the window's own sky and canvas.
    func pinsWhileScrolling() -> some View { modifier(PinnedHeader()) }
}

private struct PinnedSection: ViewModifier {
    @State private var span: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.pinSpan, span)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { span = $0 }
    }
}

private struct PinnedHeader: ViewModifier {
    @Environment(\.pinLine) private var line
    @Environment(\.pinSpan) private var span
    /// Above the line: its band shows. Changes only when it crosses, so scrolling redraws nothing.
    @State private var pinned = false

    func body(content: Content) -> some View {
        if let line {
            content
                .environment(\.headerPinned, pinned)
                // Per frame on the render side: the header follows the line, then leaves with its section's end, fading as
                // it goes above the line: never seen under the toolbar (T-980).
                .visualEffect { [span] content, proxy in
                    let follow = PinFollow(proxy, span: span, gap: line.gap)
                    return content
                        .offset(y: follow.shift) // grid: ok follows the scroll
                        .opacity(Self.shown(above: follow.above, height: proxy.size.height))
                }
                .background(alignment: .top) {
                    if pinned {
                        GeometryReader { header in PinBand(line: line, height: header.size.height) }
                            // Its band leaves with it, whole, its foot on the arriving header's top: what went under it never shows (T-980).
                            .visualEffect { [span] content, proxy in
                                let follow = PinFollow(proxy, span: span, gap: line.gap)
                                return content.offset(y: follow.shift - max(0, Space.xs - follow.room)) // grid: ok follows the header
                            }
                            .transition(.opacity.animation(Motion.hover))
                    }
                }
                .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < 0.5 } action: { pinned = $0 }
                .zIndex(1)
        } else {
            content
        }
    }

    /// A header pushed `above` the line: gone by half its height.
    nonisolated static func shown(above: CGFloat, height: CGFloat) -> Double {
        guard above > 0, height > 0 else { return 1 }
        return Double(max(0, 1 - above / (height / 2)))
    }
}

/// Where a header is drawn, from its place at its section's top: `shift` down to follow the line, `above` it once the
/// next header pushes it, `room` left to that header's top.
struct PinFollow {
    var shift: CGFloat
    var above: CGFloat
    var room: CGFloat

    nonisolated init(_ proxy: GeometryProxy, span: CGFloat, gap: CGFloat) {
        self.init(top: proxy.frame(in: .scrollView).minY, height: proxy.size.height, span: span, gap: gap)
    }

    nonisolated init(top: CGFloat, height: CGFloat, span: CGFloat, gap: CGFloat) {
        let reach = max(0, span + gap - height)
        shift = min(max(0, -top), reach)
        above = max(0, -(top + shift))
        room = reach - shift
    }

    /// The foot of a pinned header's band in the scroll view, for a header `height` tall at `top`: under the header, or on
    /// the arriving header's top.
    nonisolated static func bandFoot(top: CGFloat, height: CGFloat, span: CGFloat, gap: CGFloat) -> CGFloat {
        let follow = PinFollow(top: top, height: height, span: span, gap: gap)
        return top + follow.shift + height + min(Space.xs, follow.room)
    }
}

/// The window's background behind a pinned header, from the window's top to just under the header: the toolbar and the
/// header read as one band, with one hairline at its foot (T-644). What scrolls under it goes, the sky stays where it is.
private struct PinBand: View {
    let line: PinLine
    let height: CGFloat

    var body: some View {
        CanvasView(mood: line.mood, band: true)
        .frame(width: line.width, height: line.bar + height + Space.xs, alignment: .top)
        .clipped()
        .overlay(alignment: .bottom) { Ink.cardHairline.color.frame(height: Metric.tableRule) }
        .offset(x: -line.inset, y: -line.bar) // grid: ok back to the window's top left
        .allowsHitTesting(false)
    }
}
