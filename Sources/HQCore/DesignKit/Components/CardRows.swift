import AppKit
import SwiftUI

/// A card's rows (DESIGN.md §6): up to `limit` they stand in the card; past it they scroll inside it, `limit` rows tall,
/// under a thin overlay scroll bar, their edges fading where rows go on.
struct CardRows<Content: View>: View {
    let count: Int
    let limit: Int
    let rowHeight: CGFloat
    /// The rows' inset from the card's sides: the scroll bar sits in it, clear of the rows' right columns.
    let inset: CGFloat
    /// Names its scroll for the UI test.
    var name = ""
    @ViewBuilder var content: Content
    @State private var fades = Fades()

    struct Fades: Equatable {
        var top = false
        var bottom = false
    }

    var body: some View {
        if count > limit {
            ScrollView {
                content
                    .padding(.horizontal, inset)
                    .background(OverlayScroller())
                    .uiTestAnchors()
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(limit) * rowHeight)
            .onScrollGeometryChange(for: Fades.self) { geometry in
                Fades(top: geometry.visibleRect.minY > 1, bottom: geometry.visibleRect.maxY < geometry.contentSize.height - 1)
            } action: { _, now in fades = now }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [fades.top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Metric.listFade)
                    Color.black
                    LinearGradient(colors: [.black, fades.bottom ? .clear : .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Metric.listFade)
                }
            }
            .uiTestAnchor("card-scroll:\(name)")
        } else {
            content.padding(.horizontal, inset)
        }
    }
}

/// Gives the scroll view around it the thin overlay scroll bar whatever the user's setting: a bar shown always would
/// take its width from the rows and break their columns' line with the card beside.
private struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        private var watch: NSObjectProtocol?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            if window == nil, let watch {
                NotificationCenter.default.removeObserver(watch)
                self.watch = nil
            }
            guard window != nil, watch == nil else { return }
            // The scroll view takes the system's style when the setting changes: the overlay comes back after it.
            watch = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil,
                                                           queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { DispatchQueue.main.async { self?.apply() } }
            }
        }

        private func apply() {
            guard let scroll = enclosingScrollView, scroll.scrollerStyle != .overlay else { return }
            scroll.scrollerStyle = .overlay
            scroll.autohidesScrollers = true
        }
    }
}

/// Opens a PR or an issue in the browser.
struct OpenOnGitHubButton: View {
    let url: String

    var body: some View {
        RowIconButton("Open on GitHub", icon: .openExternal, help: "Open on GitHub") { if let link = URL(string: url) { World.current.open(link) } }
    }
}

/// A row's icon button (×, pin, Open on GitHub): secondary, its plate under the pointer.
struct RowIconButton: View {
    let title: String
    let icon: KitIcon
    let help: String
    /// Drawn primary: a pin that is on.
    var on = false
    let action: () -> Void

    init(_ title: String, icon: KitIcon, help: String, on: Bool = false, action: @escaping () -> Void) {
        (self.title, self.icon, self.help, self.on, self.action) = (title, icon, help, on, action)
    }

    var body: some View {
        Button(title, icon: icon, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .frame(width: Metric.rowAction, height: Metric.rowAction)
            .hoverPlate(.chip)
            .help(help)
    }
}

/// A hairline between rows in a card, starting where the rows' text starts.
struct RowRule: View {
    var inset = RowLead<EmptyView, EmptyView>.textInset

    var body: some View {
        Ink.rowRule.color
            .frame(height: 1)
            .padding(.leading, inset)
            .padding(.trailing, Space.sm)
            .allowsHitTesting(false)
    }
}

/// The left of every PR, file and artifact row (DESIGN.md §6): one face against the kind's icon.
/// The rows of the three cards line up.
struct RowLead<Faces: View, Icon: View>: View {
    /// Where a row's text starts: the row's padding, the face, the icon.
    static var textInset: CGFloat { Space.sm + Metric.faceRow + Space.sm + Metric.kindTile + Space.sm }
    /// The middle of the kind tile, where a stack's rail runs.
    static var tileCenter: CGFloat { Space.sm + Metric.faceRow + Space.sm + Metric.kindTile / 2 }

    @ViewBuilder var faces: Faces
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(spacing: Space.sm) {
            faces.frame(width: Metric.faceRow)
            icon.frame(width: Metric.kindTile)
        }
    }
}
