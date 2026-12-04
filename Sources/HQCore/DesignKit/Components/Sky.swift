import AppKit
import SwiftUI

/// What the sky says: nothing waits, something is new, or something needs the user.
enum SkyMood: Hashable {
    case calm, news, needsYou
}

/// The soft sky over the top of the page: a mesh of three colors that fades into the canvas.
/// Its colors follow the day's state and change slowly; it never loops. The toolbar's and the
/// section bar's glass refract it. Drawn once per mood on the CPU and stretched: SwiftUI's own rendering
/// of a mesh wakes its GPU renderer, which holds a lot of memory for seconds.
struct SkyView: View {
    let mood: SkyMood
    /// The band at the top of the page, or the glow at the window's foot (Settings › Appearance).
    var part: SkyPart = .top
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let look = Look.shared
        if look.sky == .topAndBottom || look.sky == .top && part == .top {
            // Strength in steps of a twentieth: one drawing per step, not per slider position.
            let strength = (look.skyStrength * 20).rounded() / 20
            SkyImage(sky: SkyLayerView.Sky(mood: mood, scheme: scheme, contrast: contrast, part: part, strength: strength))
                .frame(height: part == .top ? Metric.skyHeight : Metric.groundHeight)
                .allowsHitTesting(false)
        }
    }

    /// The mesh, filling whatever frame it gets: its points are fractions of it.
    static func mesh(_ sky: SkyLayerView.Sky) -> some View {
        let colors = Ink.sky(sky.mood)
        let top = Ink.skyOpacity(sky.scheme) * sky.strength
        let points: [SIMD2<Float>] = [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.6, 0.45], [1, 0.55],
            [0, 1], [0.5, 1], [1, 1],
        ]
        // The glow at the foot mirrors the top, fainter, its colors the other way round.
        let tints: [Color] = switch sky.part {
        case .top: [
            colors[0].opacity(top), colors[1].opacity(top * 0.75), colors[2].opacity(top),
            colors[1].opacity(top * 0.4), colors[2].opacity(top * 0.3), colors[0].opacity(top * 0.4),
            colors[2].opacity(0), colors[0].opacity(0), colors[1].opacity(0),
        ]
        case .ground: [
            colors[1].opacity(0), colors[0].opacity(0), colors[2].opacity(0),
            colors[2].opacity(top * 0.2), colors[1].opacity(top * 0.12), colors[0].opacity(top * 0.2),
            colors[2].opacity(top * 0.6), colors[1].opacity(top * 0.35), colors[0].opacity(top * 0.55),
        ]
        }
        return MeshGradient(width: 3, height: 3, points: points, colors: tints) // perf: ok drawn once per mood on the CPU (SkyLayerView) // grid: ok mesh points, not points on screen
    }
}

/// The ground under the page's and a sheet's cards: the gray canvas, the sky on it.
struct CanvasView: View {
    let mood: SkyMood
    /// How strong the sky is here: a sheet's is fainter.
    var sky: Double = 1
    /// Only the sky at the top: a pinned header's band.
    var band = false

    var body: some View {
        ZStack(alignment: .top) {
            Ink.content.color
            SkyView(mood: mood).opacity(sky)
            if !band {
                SkyView(mood: mood, part: .ground)
                    .opacity(sky)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

/// Where a sky sits: the band at the top of the page, or the glow at the window's foot.
enum SkyPart: Hashable {
    case top, ground
}

private struct SkyImage: NSViewRepresentable {
    let sky: SkyLayerView.Sky

    func makeNSView(context: Context) -> SkyLayerView { SkyLayerView() }

    func updateNSView(_ view: SkyLayerView, context: Context) { view.show(sky) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SkyLayerView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class SkyLayerView: NSView {
    struct Sky: Hashable {
        var mood: SkyMood
        var scheme: ColorScheme
        var contrast: ColorSchemeContrast
        var part: SkyPart = .top
        var strength: Double = 1
    }

    private var sky: Sky?
    /// What it shows now: the UI test reads it.
    private(set) var shown: Sky?
    /// One drawing per mood and appearance, at one pixel per point of a wide page: smooth enough to stretch.
    private static var drawings: [Sky: CGImage] = [:]
    private static let drawn = CGSize(width: 1504, height: 420)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Redrawn when its sky changes (show, a new accent), stretched when it resizes.
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        NotificationCenter.default.addObserver(self, selector: #selector(colorsChanged), name: NSColor.systemColorsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ sky: Sky) {
        guard sky != self.sky else { return }
        self.sky = sky
        needsDisplay = true
    }

    /// The accent color changed: the calm sky is in it.
    @objc private func colorsChanged() {
        Self.drawings = [:]
        shown = nil
        needsDisplay = true
    }

    override func updateLayer() {
        guard let layer, let sky, sky != shown else { return }
        layer.contentsGravity = .resize
        // A new mood fades in slowly, as the day changes; the first one shows at once.
        if shown != nil, !Motion.still {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Motion.skySeconds
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "mood")
        }
        shown = sky
        layer.contents = Self.drawing(sky, appearance: effectiveAppearance)
    }

    private static func drawing(_ sky: Sky, appearance: NSAppearance) -> CGImage? {
        if let image = drawings[sky] { return image }
        var image: CGImage?
        appearance.performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: SkyView.mesh(sky).frame(width: drawn.width, height: drawn.height) // perf: ok into a CGContext
                .environment(\.colorScheme, sky.scheme))
            // Drawn into a bitmap: Core Graphics draws the mesh as SwiftUI does on screen, without the GPU.
            renderer.render { size, draw in
                guard let space = CGColorSpace(name: CGColorSpace.displayP3),
                      let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                draw(ctx)
                image = ctx.makeImage()
            }
        }
        // A slider's drag draws a step each: keep a few drawings, not every strength tried.
        if drawings.count >= 12 { drawings = [:] }
        if let image { drawings[sky] = image }
        return image
    }
}
