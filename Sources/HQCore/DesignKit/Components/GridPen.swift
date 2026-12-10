import AppKit
import HQKit

/// Fills and strokes on a face's 40 grid, for people, animals and their hats: strokes stay at least `minimum` wide.
struct GridPen {
    let ctx: CGContext
    /// The thinnest stroke on the grid: 1 pt on screen, 1.25 pt for silhouettes.
    let minimum: CGFloat
    /// Set, it measures what it would draw, in the context's base space, and draws nothing.
    let bounds: Bounds?

    /// The box around what a measuring pen was given, and the points that outline it.
    final class Bounds {
        private(set) var box = CGRect.null
        private(set) var points: [CGPoint] = []

        func add(_ path: CGPath, _ transform: CGAffineTransform, pad: CGFloat) {
            guard !path.isEmpty else { return }
            box = box.union(path.boundingBoxOfPath.insetBy(dx: -pad, dy: -pad).applying(transform))
            var ends: [CGPoint] = []
            path.applyWithBlock { element in
                let count = switch element.pointee.type {
                case .moveToPoint, .addLineToPoint: 1
                case .addQuadCurveToPoint: 2
                case .addCurveToPoint: 3
                default: 0
                }
                ends += (0..<count).map { element.pointee.points[$0] }
            }
            let offsets = pad > 0 ? [CGPoint(x: -pad, y: -pad), CGPoint(x: pad, y: -pad), CGPoint(x: -pad, y: pad), CGPoint(x: pad, y: pad)] : [.zero]
            points += ends.flatMap { end in offsets.map { CGPoint(x: end.x + $0.x, y: end.y + $0.y).applying(transform) } }
        }
    }

    /// `scale` is points per grid unit.
    init(_ ctx: CGContext, detail: FaceArt.Detail, scale: CGFloat, bounds: Bounds? = nil) {
        self.ctx = ctx
        self.bounds = bounds
        minimum = (detail == .silhouette ? 1.25 : 1) / scale
    }

    /// A path from SVG's M, L, Q, C and Z, for art kept as text.
    static func path(_ d: String) -> CGPath { AnimalArt.parse(d).0 }

    static func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x0, y: y0))
        path.addLine(to: CGPoint(x: x1, y: y1))
        return path
    }

    func fill(_ path: CGPath, _ color: SRGB, alpha: CGFloat = 1) { fill(path, FaceArt.cg(color, alpha)) }

    func fill(_ path: CGPath, _ color: CGColor) {
        if let bounds { return bounds.add(path, ctx.ctm, pad: 0) }
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    /// At least the minimum wide.
    func stroke(_ path: CGPath, _ color: SRGB, _ width: CGFloat, alpha: CGFloat = 1) {
        hairline(path, FaceArt.cg(color, alpha), max(width, minimum))
    }

    func stroke(_ path: CGPath, _ color: CGColor, _ width: CGFloat) { hairline(path, color, max(width, minimum)) }

    /// A fine detail at its own width, under the minimum too.
    func hairline(_ path: CGPath, _ color: SRGB, _ width: CGFloat, alpha: CGFloat = 1) { hairline(path, FaceArt.cg(color, alpha), width) }

    private func hairline(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        if let bounds { return bounds.add(path, ctx.ctm, pad: width / 2) }
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }

    /// A rectangle with its corners rounded `r`, at most half its side.
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: SRGB) {
        let radius = min(r, w / 2, h / 2)
        fill(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil), color)
    }

    func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: SRGB, alpha: CGFloat = 1) {
        fill(CGPath(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2), transform: nil), color, alpha: alpha)
    }
}
