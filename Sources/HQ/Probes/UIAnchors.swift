import AppKit
import HQKit
import SwiftUI

/// The UI test's anchors, registered by the views as they draw.
enum UIAnchors {
    /// The views the test clicks.
    /// Every probe by name: a sheet on its way out may still hold one beside the live window's.
    static var anchors: [String: [WeakView]] = [:]

    static func register(_ name: String, _ view: NSView) {
        register(name, WeakView(view: view), view)
    }
    static func register(_ name: String, _ group: AnchorGroup, _ token: AnchorGroup.Token) {
        register(name, WeakView(group: group, token: token), token)
    }
    /// The last one registered answers first: a probe SwiftUI just updated, a spot that just moved.
    private static func register(_ name: String, _ entry: WeakView, _ key: AnyObject) {
        var probes = anchors[name, default: []].filter { !$0.isGone && !$0.is(key) }
        probes.append(entry)
        anchors[name] = probes
    }
    /// The anchors under `view` with an AppKit view of their own.
    static func ownProbes(in view: NSView) -> [String] { AnchorView.own(in: view) }
    static func unregister(_ name: String, _ key: AnyObject) {
        anchors[name] = anchors[name]?.filter { !$0.isGone && !$0.is(key) }
    }
}

extension View {
    /// Where the UI test clicks: the view's frame, recorded only in a --uitest run.
    func uiTestAnchor(_ name: String) -> some View {
        modifier(AnchorModifier(name: name))
    }

    /// Where the anchors inside record their frames, in a --uitest run: one view for a root AppKit hosts or a scroll view's content.
    func uiTestAnchors() -> some View {
        modifier(AnchorsModifier())
    }
}

private struct AnchorModifier: ViewModifier {
    let name: String

    func body(content: Content) -> some View {
        if TestRun.uiTest {
            content.modifier(SpotAnchor(name: name))
        } else {
            content
        }
    }
}

private struct AnchorsModifier: ViewModifier {
    func body(content: Content) -> some View {
        if TestRun.uiTest {
            content.modifier(AnchorGroup.Root())
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    @Entry var anchorGroup: AnchorGroup?
}

/// An anchor in a group records its frame there; one the group doesn't reach (a popover, a row's own
/// hosting view) has a probe of its own.
private struct SpotAnchor: ViewModifier {
    let name: String
    @Environment(\.anchorGroup) private var group
    @State private var token = AnchorGroup.Token()
    @State private var stray = false

    func body(content: Content) -> some View {
        if let group, !stray {
            let space = group.space
            content
                .onGeometryChange(for: AnchorGroup.Spot?.self) { proxy in
                    proxy.bounds(of: .named(space)) == nil ? nil : AnchorGroup.Spot(name: name, frame: proxy.frame(in: .named(space)))
                } action: { spot in
                    if let spot { group.put(token, spot) } else { group.drop(token); stray = true }
                }
                // Shown again where it was (a ViewThatFits' other line, back), it reports no new geometry: its last spot.
                .onAppear { if let spot = token.last { group.put(token, spot) } }
                .onDisappear { group.drop(token) }
        } else {
            content.background(AnchorView(name: name))
        }
    }
}

/// The frames of the anchors under a root or a scroll view's content, kept with one AppKit view for them all: a check
/// that looks one up gets a view placed at its frame, made then.
final class AnchorGroup {
    /// An anchor's key in its group, with the spot it last reported.
    final class Token {
        fileprivate(set) var last: Spot?
    }

    nonisolated struct Spot: Equatable, Sendable {
        let name: String
        let frame: CGRect
    }

    private static var made = 0
    let space: Int
    fileprivate weak var host: NSView?
    private var spots: [ObjectIdentifier: Spot] = [:]
    private var views: [ObjectIdentifier: NSView] = [:]

    init() {
        Self.made += 1
        space = Self.made
    }

    func put(_ token: Token, _ spot: Spot) {
        let key = ObjectIdentifier(token)
        if let old = spots[key], old.name != spot.name { UIAnchors.unregister(old.name, token) }
        spots[key] = spot
        token.last = spot
        views[key]?.frame = spot.frame
        UIAnchors.register(spot.name, self, token)
    }

    func drop(_ token: Token) {
        let key = ObjectIdentifier(token)
        guard let spot = spots.removeValue(forKey: key) else { return }
        views.removeValue(forKey: key)?.removeFromSuperview()
        UIAnchors.unregister(spot.name, token)
    }

    func holds(_ token: Token) -> Bool { spots[ObjectIdentifier(token)] != nil }

    /// A view at the spot's frame, in the host's window.
    func view(_ token: Token) -> NSView? {
        let key = ObjectIdentifier(token)
        guard let spot = spots[key], let host else { return nil }
        let view = views[key] ?? Probe()
        if view.superview !== host { host.addSubview(view) }
        view.frame = spot.frame
        views[key] = view
        return view
    }

    fileprivate struct Root: ViewModifier {
        @State private var group = AnchorGroup()

        func body(content: Content) -> some View {
            content
                .environment(\.anchorGroup, group)
                .coordinateSpace(.named(group.space))
                .background(Host(group: group))
        }
    }

    private struct Host: NSViewRepresentable {
        let group: AnchorGroup

        func makeNSView(context: Context) -> Probe {
            let view = Probe()
            group.host = view
            return view
        }

        func updateNSView(_ view: Probe, context: Context) { group.host = view }
    }

    /// Flipped as SwiftUI's frames are, and never hit.
    final class Probe: NSView {
        nonisolated override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// An AppKit view behind the anchored one, measured when the test clicks: it works in rows that
/// an AppKit table hosts, and after scrolling.
private struct AnchorView: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
        // A row reused for another item: its probe answers only to the new name.
        if view.name != name { UIAnchors.unregister(view.name, view) }
        view.name = name
        UIAnchors.register(name, view)
    }

    /// The anchors under `view` that made an AppKit view of their own: none under a group.
    static func own(in view: NSView) -> [String] {
        view.subviews.flatMap { ($0 as? Probe).map { [$0.name] } ?? own(in: $0) }
    }

    final class Probe: NSView {
        var name = ""
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { UIAnchors.register(name, self) }
        }
    }
}

/// An anchor in the registry: a probe of its own, or a spot in a group.
struct WeakView {
    private weak var probe: NSView?
    private weak var group: AnchorGroup?
    private weak var token: AnchorGroup.Token?

    init(view: NSView) { probe = view }
    init(group: AnchorGroup, token: AnchorGroup.Token) {
        self.group = group
        self.token = token
    }

    /// The anchored view: its probe, or one its group places at the spot.
    var view: NSView? {
        if let probe { return probe }
        guard let token else { return nil }
        return group?.view(token)
    }

    var isGone: Bool {
        if probe != nil { return false }
        guard let token, let group else { return true }
        return !group.holds(token)
    }

    func `is`(_ other: AnyObject) -> Bool { probe === other || token === other }
}
