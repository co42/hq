import AppKit
import HQKit

/// A person's face (DESIGN.md §10), painted part by part on the 40 grid, back to front; its hats are `HatArt`'s.
struct PersonArt {
    let spec: FaceSpec
    let colors: FaceColors
    let detail: FaceArt.Detail
    let pen: GridPen

    private var skin: SRGB { FacePalette.skins[spec.skin] }
    private var hair: SRGB { FacePalette.hair[spec.hairColor] }
    private var ink: SRGB { FacePalette.ink(on: spec.skin) }
    private var lightInk: Bool { ink == FacePalette.inkLight }
    private var hat: SRGB { colors.clothes[spec.headwearColor] }

    private var hatCoversHair: Bool {
        [.beanie, .cap, .topHat, .bucket, .hood].contains(spec.headwear)
    }

    func paint(_ part: FaceArt.Part) {
        switch part {
        case .background:
            background()
        case .headBack:
            if spec.headwear == .hood { pen.fill(Paths.hoodBack, hat) }
            hairBack()
        case .body:
            pen.fill(Paths.shoulders, colors.clothes[spec.clothes])
            // A collar line, so light clothes on a light background still read.
            if detail == .full { pen.hairline(Paths.collar, FacePalette.black, 0.8, alpha: 0.12) }
            pen.fill(Paths.neck, skin)
        case .head:
            pen.fill(Paths.ears, skin)
            pen.fill(headShape, skin)
            if detail == .full { cheeks() }
            if detail >= .features { facialHair() }
            if detail >= .features { eyesAndMouth() } else { silhouetteEyes() }
            hairTop()
            if let headwear = HatArt.Hat(spec.headwear) {
                HatArt.draw(headwear, color: hat, gem: colors.gem(on: spec.background), detail: detail, pen: pen)
            }
            eyewear()
            extras()
        }
    }

    // MARK: Background

    private func background() {
        FaceArt.background(colors.backgrounds[spec.background], diagonal: detail == .full && spec.pattern == .diagonal, pen: pen)
        guard detail == .full else { return }
        let light = FaceArt.cg(FacePalette.white, 0.2)
        switch spec.pattern {
        case .none, .diagonal: break
        case .stripes:
            pen.fill(Paths.stripes, light)
        case .rings:
            for radius in [12.0, 22, 32] {
                pen.ctx.setStrokeColor(light)
                pen.ctx.setLineWidth(3)
                pen.ctx.strokeEllipse(in: CGRect(x: 40 - radius, y: -radius, width: radius * 2, height: radius * 2))
            }
        case .dots:
            pen.fill(Paths.dots, light)
        }
    }

    // MARK: Head

    private var headShape: CGPath {
        switch spec.shape {
        case .round: Paths.round
        case .oval: Paths.oval
        case .square: Paths.square
        case .soft: Paths.soft
        }
    }

    private func cheeks() {
        if spec.extras.contains(.blush) { pen.fill(Paths.blush, FacePalette.blush, alpha: 0.55) }
        if spec.extras.contains(.freckles), !spec.eyesHidden { pen.fill(Paths.freckles, FacePalette.freckle, alpha: 0.75) }
    }

    // MARK: Hair

    private func hairBack() {
        guard spec.headwear != .hood else { return }
        switch spec.hair {
        case .long: pen.fill(Paths.longBack, hair)
        case .bob: pen.fill(Paths.bobBack, hair)
        case .afro where !hatCoversHair: pen.fill(Paths.afroBack, hair)
        default: break
        }
    }

    private func hairTop() {
        guard !hatCoversHair else { return }
        switch spec.hair {
        case .bald: break
        case .short, .long: pen.fill(Paths.hairCap, hair)
        case .bob: pen.fill(Paths.bobTop, hair)
        case .swoop: pen.fill(Paths.swoop, hair)
        case .curly: pen.fill(Paths.curly, hair)
        case .bun:
            pen.fill(Paths.hairCap, hair)
            pen.fill(Paths.bun, hair)
        case .afro: pen.fill(Paths.afroTop, hair)
        case .mohawk: pen.fill(Paths.mohawk, hair)
        case .spikes: pen.fill(Paths.spikes, hair)
        }
    }

    // MARK: Face

    private func facialHair() {
        switch spec.facialHair {
        case .none: break
        case .mustache: pen.fill(Paths.mustache, hair)
        case .beard, .stubble: pen.fill(Paths.beard, hair, alpha: spec.facialHair == .stubble ? 0.38 : 1)
        case .goatee: pen.fill(Paths.goatee, hair)
        }
    }

    /// Two dots, so a 16 pt face still looks back.
    private func silhouetteEyes() {
        guard !spec.eyesHidden else { return }
        pen.fill(Paths.silhouetteEyes, ink)
    }

    private func eyesAndMouth() {
        let width: CGFloat = 1.3
        if !spec.eyesHidden {
            let left = CGPoint(x: 16.3, y: 19.8)
            let right = CGPoint(x: 23.7, y: 19.8)
            let shift: CGFloat = spec.eyes == .glance ? 0.8 : 0
            func dot(_ center: CGPoint, _ radius: CGFloat) {
                let c = CGPoint(x: center.x + shift, y: center.y)
                if lightInk {
                    // On the deepest skins: a light eye with a dark pupil.
                    pen.fill(CGPath(ellipseIn: CGRect(x: c.x - radius - 0.5, y: c.y - radius - 0.5, width: (radius + 0.5) * 2, height: (radius + 0.5) * 2), transform: nil), ink)
                    pen.fill(CGPath(ellipseIn: CGRect(x: c.x - radius * 0.62, y: c.y - radius * 0.62, width: radius * 1.24, height: radius * 1.24), transform: nil), FacePalette.inkDark)
                } else {
                    pen.fill(CGPath(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2), transform: nil), ink)
                }
                if detail == .full, spec.eyes == .wide {
                    pen.fill(CGPath(ellipseIn: CGRect(x: c.x + 0.2, y: c.y - 0.9, width: 0.7, height: 0.7), transform: nil), FacePalette.white)
                }
            }
            func arc(_ center: CGPoint) {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: center.x - 1.4, y: center.y + 0.6))
                path.addQuadCurve(to: CGPoint(x: center.x + 1.4, y: center.y + 0.6), control: CGPoint(x: center.x, y: center.y - 1.2))
                pen.stroke(path, ink, width)
            }
            let radius: CGFloat = detail == .features ? 1.45 : 1.3
            switch spec.eyes {
            case .dots, .glance: dot(left, radius); dot(right, radius)
            case .wide: dot(left, radius + 0.4); dot(right, radius + 0.4)
            case .happy: arc(left); arc(right)
            case .wink: dot(left, radius); arc(right)
            case .sleepy:
                for center in [left, right] { pen.stroke(GridPen.line(center.x - 1.4, center.y + 0.2, center.x + 1.4, center.y + 0.2), ink, width) }
            }
        }
        // A beard hides the lips: the mouth shows as a light line on it.
        let bearded = spec.facialHair == .beard
        let lips = bearded ? FacePalette.inkLight : ink
        switch spec.mouth {
        case .smile, .tongue:
            pen.stroke(Paths.smile, lips, width)
            if spec.mouth == .tongue, detail == .full { pen.fill(Paths.tongue, FacePalette.tongue) }
        case .grin:
            pen.fill(Paths.grin, bearded || lightInk ? FacePalette.inkLight : FacePalette.mouth)
            if detail == .full, !bearded, !lightInk { pen.fill(Paths.teeth, FacePalette.white) }
        case .flat:
            pen.stroke(Paths.flat, lips, width)
        case .open:
            pen.fill(Paths.open, bearded || lightInk ? FacePalette.inkLight : FacePalette.mouth)
        case .smirk:
            pen.stroke(Paths.smirk, lips, width)
        }
    }

    // MARK: Eyewear and extras

    private func eyewear() {
        let frame = FacePalette.inkDark
        let width: CGFloat = 1.2
        switch spec.eyewear {
        case .none: break
        case .round:
            guard detail >= .features else { return }
            pen.stroke(Paths.roundGlasses, frame, width)
        case .square:
            guard detail >= .features else { return }
            pen.stroke(Paths.squareGlasses, frame, width)
        case .shades:
            pen.fill(Paths.shades, FacePalette.lens)
        case .visor:
            pen.fill(Paths.visor, FacePalette.visor)
            if detail == .full { pen.hairline(GridPen.line(14, 18.8, 19, 18.8), FacePalette.white, 0.8, alpha: 0.7) }
        case .monocle:
            guard detail >= .features else { return }
            pen.stroke(Paths.monocle, FacePalette.gold, width)
            if detail == .full { pen.hairline(Paths.monocleChain, FacePalette.gold, 0.6) }
        }
    }

    private func extras() {
        if spec.extras.contains(.headphones) {
            pen.stroke(Paths.headphonesBand, hat, 1.8)
            pen.fill(Paths.headphonesCups, hat)
        }
        if spec.extras.contains(.earrings), detail >= .features, !spec.extras.contains(.headphones), spec.headwear != .hood {
            pen.fill(Paths.earrings, FacePalette.gold)
        }
    }

    // MARK: Paths

    /// Parsed once: faces are drawn outside the layer cache too (menus, banners).
    private enum Paths {
        static let stripes: CGPath = {
            let p = CGMutablePath()
            for offset in stride(from: -40.0, through: 40, by: 11) {
                p.move(to: CGPoint(x: offset, y: 40)); p.addLine(to: CGPoint(x: offset + 40, y: 0))
                p.addLine(to: CGPoint(x: offset + 45, y: 0)); p.addLine(to: CGPoint(x: offset + 5, y: 40)); p.closeSubpath()
            }
            return p
        }()
        static let dots: CGPath = {
            let p = CGMutablePath()
            for row in 0..<5 {
                for column in 0..<5 {
                    let x = 4 + Double(column) * 8 + (row.isMultiple(of: 2) ? 0 : 4)
                    p.addEllipse(in: CGRect(x: x - 1.1, y: 4 + Double(row) * 8 - 1.1, width: 2.2, height: 2.2))
                }
            }
            return p
        }()

        static let shoulders = GridPen.path("M4 40 C4 33.6 10.6 30.4 20 30.4 C29.4 30.4 36 33.6 36 40 Z")
        static let collar = GridPen.path("M16.4 31 Q20 34.4 23.6 31")
        static let neck = CGPath(rect: CGRect(x: 17, y: 25, width: 6, height: 7), transform: nil)
        static let ears = ellipses([CGRect(x: 9.2, y: 18.2, width: 3.2, height: 4.6), CGRect(x: 27.6, y: 18.2, width: 3.2, height: 4.6)])
        static let round = CGPath(ellipseIn: CGRect(x: 10.5, y: 10, width: 19, height: 19), transform: nil)
        static let oval = CGPath(ellipseIn: CGRect(x: 11.3, y: 9.2, width: 17.4, height: 20.6), transform: nil)
        static let square = CGPath(roundedRect: CGRect(x: 10.8, y: 9.8, width: 18.4, height: 19.4), cornerWidth: 6, cornerHeight: 6, transform: nil)
        static let soft = CGPath(roundedRect: CGRect(x: 10.6, y: 9.6, width: 18.8, height: 19.8), cornerWidth: 8.4, cornerHeight: 9, transform: nil)
        static let blush = ellipses([CGRect(x: 13.2, y: 22, width: 3, height: 1.7), CGRect(x: 23.8, y: 22, width: 3, height: 1.7)])
        static let freckles = ellipses([(14.6, 22.2), (16.2, 23.1), (15, 23.8), (25.4, 22.2), (23.8, 23.1), (25, 23.8)].map { x, y in
            CGRect(x: x - 0.42, y: y - 0.42, width: 0.84, height: 0.84)
        })

        static let longBack = GridPen.path("M9.2 31 L9.2 19 Q9.2 8.2 20 8.2 Q30.8 8.2 30.8 19 L30.8 31 Q20 33.4 9.2 31 Z")
        static let bobBack = GridPen.path("M9.4 25.6 L9.4 18.6 Q9.4 8.4 20 8.4 Q30.6 8.4 30.6 18.6 L30.6 25.6 Q29.4 26.8 27.4 26.6 L12.6 26.6 Q10.6 26.8 9.4 25.6 Z")
        static let afroBack = circles([(20.0, 13.6, 10.8), (11.4, 17.8, 5.2), (28.6, 17.8, 5.2), (13.2, 9.6, 5), (26.8, 9.6, 5), (20, 6.4, 5.4)])
        static let hairCap = GridPen.path("M10.4 18.6 Q10 8.4 20 8.4 Q30 8.4 29.6 18.6 Q27.4 13.2 20 13.2 Q12.6 13.2 10.4 18.6 Z")
        static let bobTop = GridPen.path("M10.2 19.4 Q9.8 8.4 20 8.4 Q30.2 8.4 29.8 19.4 Q29 15.2 27.2 14.4 L12.8 14.4 Q11 15.2 10.2 19.4 Z")
        static let swoop = GridPen.path("M10.4 18.2 Q9.8 8.2 20.4 8.2 Q29.4 8.2 29.8 17.4 Q25 11.6 17 14.4 Q12.6 15.4 10.4 18.2 Z")
        static let curly = circles([(12.2, 15.6, 3.1), (14.2, 11.6, 3.3), (18, 9.4, 3.4), (22, 9.4, 3.4), (25.8, 11.6, 3.3), (27.8, 15.6, 3.1)])
        static let bun = CGPath(ellipseIn: CGRect(x: 16.6, y: 3.2, width: 6.8, height: 6.8), transform: nil)
        static let afroTop = GridPen.path("M10.8 17.4 Q20 9.6 29.2 17.4 Q20 12.4 10.8 17.4 Z")
        static let mohawk = GridPen.path("M17.8 14 L17.8 6.2 Q20 1.4 22.2 6.2 L22.2 14 Z")
        static let spikes = GridPen.path("M10.6 17 L11.6 9.2 L14.6 12 L16.2 6.4 L18.8 10.6 L20.4 5.2 L22.4 10.4 L24.8 6.4 L26.4 11.4 L28.6 9.2 L29.4 17 Q20 11.6 10.6 17 Z")
        static let hoodBack = GridPen.path("M7.2 33 L7.2 21 Q7.2 6.4 20 6.4 Q32.8 6.4 32.8 21 L32.8 33 Z")

        static let mustache = GridPen.path("M16.6 23.6 Q18.2 21.6 20 22.6 Q21.8 21.6 23.4 23.6 Q21.8 24.4 20 23.8 Q18.2 24.4 16.6 23.6 Z")
        static let beard = GridPen.path("M10.6 19.4 Q10.6 29.6 20 29.8 Q29.4 29.6 29.4 19.4 Q28.2 23.8 25.8 24.8 Q23.4 23 20 23 Q16.6 23 14.2 24.8 Q11.8 23.8 10.6 19.4 Z")
        static let goatee = GridPen.path("M18 26.6 Q20 30 22 26.6 Q20 27.4 18 26.6 Z")
        static let silhouetteEyes: CGPath = {
            let radius: CGFloat = 1.7
            return ellipses([16.3, 23.7].map { x in CGRect(x: x - radius, y: 19.8 - radius, width: radius * 2, height: radius * 2) })
        }()
        static let smile = GridPen.path("M17.4 24.2 Q20 26.6 22.6 24.2")
        static let tongue = GridPen.path("M19.2 25.2 Q20.2 27.6 21.2 25.2 Z")
        static let grin = GridPen.path("M16.9 23.6 L23.1 23.6 Q20 28.6 16.9 23.6 Z")
        static let teeth = CGPath(rect: CGRect(x: 17.6, y: 23.6, width: 4.8, height: 0.9), transform: nil)
        static let flat = GridPen.line(18, 24.6, 22, 24.6)
        static let open = CGPath(ellipseIn: CGRect(x: 18.8, y: 23.6, width: 2.4, height: 2.8), transform: nil)
        static let smirk = GridPen.path("M17.8 24.8 Q20.8 25.8 22.6 23.6")

        static let roundGlasses: CGPath = {
            let p = CGMutablePath()
            p.addEllipse(in: CGRect(x: 13.4, y: 17, width: 5.6, height: 5.6))
            p.addEllipse(in: CGRect(x: 21, y: 17, width: 5.6, height: 5.6))
            p.move(to: CGPoint(x: 19, y: 19.4)); p.addLine(to: CGPoint(x: 21, y: 19.4))
            return p
        }()
        static let squareGlasses: CGPath = {
            let p = CGMutablePath()
            p.addRoundedRect(in: CGRect(x: 13.2, y: 17.6, width: 5.8, height: 4.4), cornerWidth: 1, cornerHeight: 1)
            p.addRoundedRect(in: CGRect(x: 21, y: 17.6, width: 5.8, height: 4.4), cornerWidth: 1, cornerHeight: 1)
            p.move(to: CGPoint(x: 19, y: 19.2)); p.addLine(to: CGPoint(x: 21, y: 19.2))
            return p
        }()
        static let shades: CGPath = {
            let p = CGMutablePath()
            for x in [12.8, 20.8] {
                p.move(to: CGPoint(x: x, y: 17.8)); p.addLine(to: CGPoint(x: x + 6.4, y: 17.8)); p.addLine(to: CGPoint(x: x + 6.4, y: 20))
                p.addQuadCurve(to: CGPoint(x: x, y: 20), control: CGPoint(x: x + 3.2, y: 23.6)); p.closeSubpath()
            }
            p.addRect(CGRect(x: 19, y: 18, width: 2, height: 1.2))
            return p
        }()
        static let visor = CGPath(roundedRect: CGRect(x: 11.8, y: 17.2, width: 16.4, height: 5), cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
        static let monocle = CGPath(ellipseIn: CGRect(x: 20.8, y: 16.8, width: 5.8, height: 5.8), transform: nil)
        static let monocleChain = GridPen.path("M26.2 21.4 Q28 26 26.4 30")
        static let headphonesBand = GridPen.path("M8.8 20 Q20 -1.6 31.2 20")
        static let headphonesCups: CGPath = {
            let p = CGMutablePath()
            p.addRoundedRect(in: CGRect(x: 7.2, y: 17.4, width: 4, height: 6.6), cornerWidth: 1.6, cornerHeight: 1.6)
            p.addRoundedRect(in: CGRect(x: 28.8, y: 17.4, width: 4, height: 6.6), cornerWidth: 1.6, cornerHeight: 1.6)
            return p
        }()
        static let earrings = ellipses([CGRect(x: 9.6, y: 23, width: 2.2, height: 2.2), CGRect(x: 28.2, y: 23, width: 2.2, height: 2.2)])

        private static func ellipses(_ rects: [CGRect]) -> CGPath {
            let p = CGMutablePath()
            for rect in rects { p.addEllipse(in: rect) }
            return p
        }

        private static func circles(_ discs: [(CGFloat, CGFloat, CGFloat)]) -> CGPath {
            ellipses(discs.map { x, y, r in CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2) })
        }
    }
}
