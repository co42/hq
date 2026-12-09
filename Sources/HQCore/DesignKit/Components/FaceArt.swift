import AppKit
import HQKit
import SwiftUI

/// Draws a session's face (DESIGN.md §10) into a Core Graphics context with its origin at the top
/// left, from one 40 × 40 vector family. SwiftUI (`SessionFace`) and AppKit (`FaceView`) both use it.
enum FaceArt {
    /// The badge on a face: orange while the session needs the user, red when it failed.
    enum Badge {
        case needsYou, failed
    }

    /// Up to 20 pt: silhouettes. 21 to 31: features. 32 and up: every detail.
    enum Detail: Comparable {
        case silhouette, features, full

        init(size: CGFloat) {
            self = size <= 20 ? .silhouette : size < 32 ? .features : .full
        }
    }

    /// A face's parts, back to front: the head's sway, the background and the body stay.
    nonisolated enum Part: CaseIterable {
        case background, headBack, body, head

        var sways: Bool { self == .headBack || self == .head }
    }

    static let grid: CGFloat = 40
    /// The squircle's corner, 30% of the side.
    static let corner: CGFloat = 0.3

    /// One part of a `size` face, still and unclipped, with its top left at `origin` on the grid.
    static func draw(_ part: Part, of spec: FaceSpec, colors: FaceColors, size: CGFloat, in ctx: CGContext, origin: CGPoint = .zero) {
        let scale = size / grid
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: origin.x, y: origin.y)
        paint(part, of: spec, colors: colors, detail: Detail(size: size), scale: scale, in: ctx)
        ctx.restoreGState()
    }

    static func draw(_ spec: FaceSpec, colors: FaceColors, in ctx: CGContext, rect: CGRect, ended: Bool = false) {
        let size = min(rect.width, rect.height)
        let detail = Detail(size: size)
        let scale = size / grid
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.addPath(squircle(size))
        ctx.clip()
        if ended {
            // Ended: faded, in its own colors, so it stays recognizable.
            ctx.setAlpha(0.55)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        ctx.scaleBy(x: scale, y: scale)
        for part in Part.allCases { paint(part, of: spec, colors: colors, detail: detail, scale: scale, in: ctx) }
        if ended { ctx.endTransparencyLayer() }
        ctx.restoreGState()
    }

    static func badgeSide(_ size: CGFloat) -> CGFloat { max(7, (size * 0.3).rounded()) }

    /// A working head sways from the chin, 8° each way, and nods down at each end; shoulders and background stay.
    static func headMotion(_ sway: Double) -> CGAffineTransform {
        let angle = sin(sway * 2 * .pi) * 8 * .pi / 180
        let dip = (1 - cos(sway * 4 * .pi)) / 2 * 1.4
        return CGAffineTransform(translationX: 20, y: 30 + dip).rotated(by: angle).translatedBy(x: -20, y: -30)
    }

    /// Where a face is in its sway at `date`: each face starts at its own point, so faces side by side don't move together.
    static func sway(_ spec: FaceSpec, at date: Date) -> Double {
        let seed = spec.style == .animals ? spec.animal.background * 7 + spec.animal.animal.rawValue * 5 + spec.animal.prop.rawValue * 3
            : spec.background * 7 + spec.skin * 5 + spec.hair.rawValue * 3
        let offset = Double(seed % 17) / 17
        return (date.timeIntervalSinceReferenceDate / Motion.faceSway + offset).truncatingRemainder(dividingBy: 1)
    }

    static func squircle(_ size: CGFloat) -> CGPath {
        RoundedRectangle(cornerRadius: size * corner, style: .continuous)
            .path(in: CGRect(x: 0, y: 0, width: size, height: size)).cgPath
    }

    static func cg(_ rgb: SRGB, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: alpha)
    }

    /// An image of the face in the theme's colors, for menus and banners: a SwiftUI body that makes one observes the theme.
    static func image(_ spec: FaceSpec, size: CGFloat, ended: Bool = false) -> NSImage {
        let colors = ThemeSpec.of(Look.shared.theme).faceColors
        return NSImage(size: CGSize(width: size, height: size), flipped: true) { rect in
            if let ctx = NSGraphicsContext.current?.cgContext { draw(spec, colors: colors, in: ctx, rect: rect, ended: ended) }
            return true
        }
    }

    /// One part on the 40 grid: a person's, or an animal's, whose background stays still and whose whole head sways.
    private static func paint(_ part: Part, of spec: FaceSpec, colors: FaceColors, detail: Detail, scale: CGFloat, in ctx: CGContext) {
        let pen = GridPen(ctx, detail: detail, scale: scale)
        guard spec.style == .animals else { return PersonArt(spec: spec, colors: colors, detail: detail, pen: pen).paint(part) }
        switch part {
        case .background:
            let face = spec.animal
            background(colors.backgrounds[face.background], diagonal: detail == .full && face.background % 3 == 1, pen: pen)
        case .head:
            AnimalArt.draw(spec.animal, colors: colors, detail: detail, scale: scale, in: ctx)
        case .headBack, .body:
            break
        }
    }

    /// A face's background color, with a darker half under its diagonal on some.
    static func background(_ color: SRGB, diagonal: Bool, pen: GridPen) {
        pen.ctx.setFillColor(cg(color))
        pen.ctx.fill(CGRect(x: 0, y: 0, width: grid, height: grid))
        if diagonal { pen.fill(diagonalHalf, cg(FacePalette.black, 0.07)) }
    }

    private static let diagonalHalf = GridPen.path("M40 0 L40 40 L0 40 Z")
}
