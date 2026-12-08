import AppKit
import SwiftUI

/// What the sky says: nothing waits, something is new, or something needs the user.
enum SkyMood: Hashable {
    case calm, news, needsYou
}

/// The soft sky over the top of the page: three colors that fade into the canvas, as a mesh (Slate) or three blooms along
/// the top (Synthwave, with its film grain or scanlines).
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
            SkyImage(sky: SkyLayerView.Sky(mood: mood, scheme: scheme, contrast: contrast, part: part, strength: strength, theme: look.theme,
                                           texture: look.texture))
                .frame(height: part == .top ? Metric.skyHeight : Metric.groundHeight)
                .allowsHitTesting(false)
        }
    }

    /// The mesh, filling whatever frame it gets: its points are fractions of it.
    static func mesh(_ sky: SkyLayerView.Sky) -> some View {
        let colors = Ink.sky(sky.mood, sky.theme).map { Color(nsColor: $0) }
        let top = Ink.skyOpacity(sky.scheme, sky.theme) * sky.strength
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
        var theme = Look.Theme.slate
        var texture = Look.Texture.none

        /// The texture over this light, in a theme that has them, unless Increase Contrast is on.
        var shownTexture: Look.Texture { ThemeSpec.of(theme).sky.textures != nil && contrast == .standard ? texture : .none }
        /// How strong its light is, before its texture: the glow at the foot fainter.
        var lightAlpha: Double { Ink.skyOpacity(scheme, theme) * strength * (part == .ground ? 0.6 : 1) }
        /// How strong its texture is over that light.
        var textureAmount: Double { SkyTexture.amount(shownTexture, alpha: lightAlpha) }
    }

    private var sky: Sky?
    /// What it shows now: the UI test reads it.
    private(set) var shown: Sky?
    /// One drawing per mood and appearance, at one pixel per point of a wide page: smooth enough to stretch.
    private static var drawings: [Sky: CGImage] = [:]
    private static let drawn = CGSize(width: 1504, height: 420)
    /// The light, under its texture's mask: the texture follows it and leaves the page alone.
    private let light = CALayer()
    /// Synthwave's texture, at the screen's pixels, never resampled: a grain tile repeated, or a scanline column stretched across.
    private let texture = CALayer()
    /// What the texture shows now: the UI test reads it.
    private(set) var textureShown: Texture?

    /// What a texture was drawn for.
    struct Texture: Equatable {
        let kind: Look.Texture
        let height: Int
        let scale: CGFloat
        let fromFoot: Bool
        let amount: Double
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Redrawn when its sky changes (show, a new accent), stretched when it resizes.
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        NotificationCenter.default.addObserver(self, selector: #selector(colorsChanged), name: NSColor.systemColorsDidChangeNotification, object: nil)
        light.contentsGravity = .resize
        layer?.addSublayer(light)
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
        guard let sky, sky != shown else { return }
        // A new mood fades in slowly, as the day changes; the first one shows at once.
        if shown != nil, !Motion.still {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Motion.skySeconds
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            light.add(fade, forKey: "mood")
        }
        shown = sky
        light.contents = Self.drawing(sky, appearance: effectiveAppearance)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        light.frame = bounds
        texture.frame = bounds
        let scale = window?.backingScaleFactor ?? 2
        let kind = shown?.shownTexture ?? .none
        let next = Texture(kind: kind, height: Int((bounds.height * scale).rounded()), scale: scale, fromFoot: shown?.part == .ground,
                           amount: shown?.textureAmount ?? 0)
        guard next != textureShown, next.height > 0 else { return }
        textureShown = next
        texture.contentsScale = scale
        switch kind {
        case .none:
            light.mask = nil
        case .grain:
            texture.contents = nil
            texture.backgroundColor = SkyTexture.grain(scale: scale, amount: next.amount).map { tile in
                NSColor(patternImage: NSImage(cgImage: tile, size: NSSize(width: Metric.grainTile, height: Metric.grainTile))).cgColor
            }
            light.mask = texture
        case .scanlines:
            texture.backgroundColor = nil
            texture.contentsGravity = .resize
            texture.contents = SkyTexture.scanlines(height: next.height, scale: scale, amount: next.amount, fromFoot: next.fromFoot)
            light.mask = texture
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    private static func drawing(_ sky: Sky, appearance: NSAppearance) -> CGImage? {
        if let image = drawings[sky] { return image }
        var image: CGImage?
        appearance.performAsCurrentDrawingAppearance {
            if ThemeSpec.of(sky.theme).sky.blooms {
                image = blooms(sky)
                return
            }
            let renderer = ImageRenderer(content: SkyView.mesh(sky).frame(width: drawn.width, height: drawn.height) // perf: ok into a CGContext
                .environment(\.colorScheme, sky.scheme))
            // Drawn into a bitmap: Core Graphics draws the mesh as SwiftUI does on screen, without the GPU.
            renderer.render { size, draw in
                guard let ctx = context(size) else { return }
                draw(ctx)
                image = ctx.makeImage()
            }
        }
        // A slider's drag draws a step each: keep a few drawings, not every strength tried.
        if drawings.count >= 12 { drawings = [:] }
        if let image { drawings[sky] = image }
        return image
    }

    private static func context(_ size: CGSize) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3) else { return nil }
        return CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Synthwave's sky: three soft blooms along the top (left, middle, right), the band fading out from a quarter of the way
    /// down. The glow at the foot is the same upside down, its colors the other way round, fainter. In the current appearance.
    private static func blooms(_ sky: Sky) -> CGImage? {
        guard let ctx = context(drawn) else { return nil }
        let (width, height) = (drawn.width, drawn.height)
        let ground = sky.part == .ground
        var colors = Ink.sky(sky.mood, sky.theme).map { $0.usingColorSpace(.displayP3)?.cgColor ?? $0.cgColor }
        if ground { colors.reverse() }
        // Each bloom: its center along the edge and its radii, as fractions of the band.
        let shapes: [(x: CGFloat, rx: CGFloat, ry: CGFloat)] = [(0.06, 0.6, 0.95), (0.52, 0.55, 0.85), (1, 0.6, 0.95)]
        // The context's origin is its foot: the top's blooms sit at its top edge.
        let edge = ground ? 0 : height
        // Stronger under a texture, by what it takes away on average: the light stays as bright.
        ctx.setAlpha(min(1, sky.lightAlpha / SkyTexture.keeps(sky.shownTexture, amount: sky.textureAmount)))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        // The left bloom lies over the middle one, the middle over the right.
        for (shape, color) in zip(shapes, colors).reversed() {
            guard let clear = color.copy(alpha: 0),
                  let gradient = CGGradient(colorsSpace: ctx.colorSpace, colors: [color, clear] as CFArray, locations: [0, 0.72]) else { continue }
            ctx.saveGState()
            ctx.translateBy(x: shape.x * width, y: edge)
            ctx.scaleBy(x: shape.rx * width, y: shape.ry * height)
            ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            ctx.restoreGState()
        }
        // Full for a quarter of the band, then fading to nothing at its far end.
        let full = ground ? height * 0.25 : height * 0.75
        let far: CGFloat = ground ? height : 0
        if let fade = CGGradient(colorsSpace: ctx.colorSpace, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 1]) {
            ctx.setBlendMode(.destinationIn)
            ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: full), end: CGPoint(x: 0, y: far), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.endTransparencyLayer()
        return ctx.makeImage()
    }
}
