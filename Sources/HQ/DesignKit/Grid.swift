import SwiftUI

/// The spacing scale. Every padding, spacing, and size sits on a 4 pt grid.
///   APP_GRID=1 HQ     draw the grid, margins, and probes over the window
/// Snapshot mode also writes <page>-<mode>-layout.json, which tools/check-layout.swift checks.
/// View › Zoom: every size scales with it (text, rows, faces, spacing). 1 is HQ as designed.
nonisolated enum Zoom {
    /// Set by the app on the main thread before views read it.
    nonisolated(unsafe) static var factor: CGFloat = 1
    static let steps: [CGFloat] = [0.85, 1, 1.15, 1.3, 1.5]

    /// Native controls follow the zoom a size at a time.
    static func controlSize(_ zoom: CGFloat) -> ControlSize { zoom >= 1.3 ? .large : zoom < 1 ? .small : .regular }
}

nonisolated enum Space {
    static var xs: CGFloat { 4 * Zoom.factor }
    static var sm: CGFloat { 8 * Zoom.factor }
    static var md: CGFloat { 12 * Zoom.factor }
    static var lg: CGFloat { 16 * Zoom.factor }
    static var xl: CGFloat { 20 * Zoom.factor }
    static var xxl: CGFloat { 24 * Zoom.factor }
    static var section: CGFloat { 32 * Zoom.factor }
    /// Window and page margins.
    static var margin: CGFloat { 20 * Zoom.factor }
}

extension View {
    /// Marks an area (a page, a card, a sheet). Probes inside it must sit on
    /// the 4 pt grid and at least `inset` from its edges; an area `within` another never reaches past its sides.
    func gridArea(_ name: String, inset: CGFloat = Space.margin, within: String? = nil) -> some View {
        modifier(GridProbeModifier(kind: .area, name: name, area: name, edge: nil, inset: inset, within: within))
    }

    /// Marks a view inside `area`. Views with the same `edge` must share one
    /// leading edge. Pass `edge: nil` for views that sit side by side.
    func gridProbe(_ name: String, area: String, edge: String? = "lead") -> some View {
        modifier(GridProbeModifier(kind: .probe, name: name, area: area, edge: edge, inset: 0))
    }

    /// Marks a fill whose text tools/check-layout.swift measures on the snapshot's pixels: 4.5:1 at least.
    func contrastProbe(_ name: String) -> some View {
        modifier(GridProbeModifier(kind: .contrast, name: name, area: name, edge: nil, inset: 0, unique: true))
    }
}

/// Frames of every probe on screen, in window points with the origin at the top left.
@Observable
final class GridProbes {
    static let shared = GridProbes()
    static let enabled = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil
        || GridOverlay.enabled

    enum Kind: String, Codable { case area, probe, contrast }

    struct Probe: Codable {
        var kind: Kind
        var name: String
        var area: String
        var edge: String?
        var inset: Double
        var within: String?
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    private(set) var probes: [String: Probe] = [:]
    /// Which view instance owns each key, so a view that leaves after its
    /// replacement arrived does not remove the replacement's frame.
    private var owners: [String: UUID] = [:]

    func update(_ probe: Probe, owner: UUID) {
        let key = "\(probe.kind.rawValue):\(probe.name)"
        probes[key] = probe
        owners[key] = owner
    }

    func remove(kind: Kind, name: String, owner: UUID) {
        let key = "\(kind.rawValue):\(name)"
        guard owners[key] == owner else { return }
        probes[key] = nil
        owners[key] = nil
    }

    /// Forgets the probes whose name starts so: a snapshot page's, before the next page draws its own.
    func remove(prefix: String) {
        for key in probes.keys where probes[key]?.name.hasPrefix(prefix) == true {
            probes[key] = nil
            owners[key] = nil
        }
    }

    /// Writes the probes next to a snapshot, for tools/check-layout.swift.
    func write(to path: String, window: CGSize, zoom: CGFloat) {
        struct File: Codable { var window: [String: Double]; var zoom: Double; var probes: [Probe] }
        let file = File(window: ["width": window.width, "height": window.height], zoom: zoom,
                        probes: probes.values.sorted { ($0.area, $0.y, $0.x) < ($1.area, $1.y, $1.x) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(file).write(to: URL(fileURLWithPath: path))
    }
}

private struct GridProbeModifier: ViewModifier {
    let kind: GridProbes.Kind
    let name: String
    let area: String
    let edge: String?
    let inset: CGFloat
    var within: String?
    /// Several views share the name: each gets its own key.
    var unique = false
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        if GridProbes.enabled {
            let name = unique ? "\(name)-\(owner.uuidString.prefix(4))" : name
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    GridProbes.shared.update(.init(kind: kind, name: name, area: area, edge: edge, inset: inset, within: within,
                                                   x: frame.minX, y: frame.minY,
                                                   width: frame.width, height: frame.height), owner: owner)
                }
                .onDisappear { GridProbes.shared.remove(kind: kind, name: name, owner: owner) }
        } else {
            content
        }
    }
}

/// Draws the 8 pt grid, each area's inset, and each probe over the window.
struct GridOverlay: View {
    static let enabled = ProcessInfo.processInfo.environment["APP_GRID"] == "1"

    var body: some View {
        let probes = Array(GridProbes.shared.probes.values)
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            Canvas { context, size in // perf: ok the grid overlay, a debug aid (APP_GRID)
                var grid = Path()
                for x in stride(from: 0, through: size.width, by: 8) {
                    grid.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height))
                }
                for y in stride(from: 0, through: size.height, by: 8) {
                    grid.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                }
                context.fill(grid, with: .color(.cyan.opacity(0.12)))

                for probe in probes {
                    let rect = CGRect(x: probe.x - origin.x, y: probe.y - origin.y,
                                      width: probe.width, height: probe.height)
                    if probe.kind == .area {
                        context.stroke(Path(rect), with: .color(.blue.opacity(0.6)), lineWidth: 1)
                        let inner = rect.insetBy(dx: probe.inset, dy: probe.inset)
                        context.stroke(Path(inner), with: .color(.blue.opacity(0.35)),
                                       style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    } else {
                        context.stroke(Path(rect), with: .color(.pink.opacity(0.8)), lineWidth: 1)
                        context.draw(Text(probe.name).font(.system(size: 9, weight: .medium)).foregroundStyle(.pink),
                                     at: CGPoint(x: rect.minX + 2, y: rect.minY - 6), anchor: .leading)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
