import AppKit
import HQKit

/// Hats for people and animals, drawn for a head 19 wide whose top is at (20, 10) on the 40 grid: a person's head sits
/// there, an animal's is moved and scaled to it.
enum HatArt {
    enum Hat {
        case beanie, cap, capBack, topHat, beret, party, crown, flowerCrown, wizard, chef, pirate, bandana, devCap, headband, bucket, hood

        init?(_ prop: Prop) {
            switch prop {
            case .beanie: self = .beanie
            case .cap: self = .cap
            case .capBack: self = .capBack
            case .topHat: self = .topHat
            case .beret: self = .beret
            case .party: self = .party
            case .crown: self = .crown
            case .flowerCrown: self = .flowerCrown
            case .wizard: self = .wizard
            case .chef: self = .chef
            case .pirate: self = .pirate
            case .bandana: self = .bandana
            case .devCap: self = .devCap
            default: return nil
            }
        }

        init?(_ headwear: FaceSpec.Headwear) {
            switch headwear {
            case .none: return nil
            case .beanie: self = .beanie
            case .cap: self = .cap
            case .topHat: self = .topHat
            case .beret: self = .beret
            case .party: self = .party
            case .headband: self = .headband
            case .crown: self = .crown
            case .bucket: self = .bucket
            case .hood: self = .hood
            }
        }
    }

    static let pink = SRGB(hex: 0xF59ABF)
    static let yellow = SRGB(hex: 0xF6D04D)
    private static let cream = SRGB(hex: 0xFFF4D6)
    private static let leaf = SRGB(hex: 0x5FA35A)
    private static let pirate = SRGB(hex: 0x24242A)
    private static let bone = SRGB(hex: 0xF4F1EA)
    private static let chefEdge = SRGB(hex: 0xCFCFD6)
    private static let chefPleat = SRGB(hex: 0xDADAE0)
    private static let crownRim = SRGB(hex: 0xA87A1E)

    /// `hat` in `color`, a crown with `gem`.
    static func draw(_ hat: Hat, color: SRGB, gem: SRGB, detail: FaceArt.Detail, pen: GridPen) {
        let trim = color.luminance > 0.45 ? FacePalette.trim : FacePalette.white
        let features = detail >= .features, full = detail == .full
        switch hat {
        case .beanie:
            pen.fill(Paths.beanie, color)
            pen.rect(9.4, 14.2, 21.2, 3.6, 1.4, trim)
            pen.circle(20, 5.4, 2, trim)
        case .cap:
            pen.fill(Paths.capDome, color)
            pen.fill(Paths.capBrim, color)
            if full { pen.circle(20, 7.4, 0.8, trim) }
        case .capBack:
            pen.fill(Paths.capBackBrim, color)
            pen.fill(Paths.capDome, color)
            if features { pen.fill(Paths.capBackStrap, trim, alpha: 0.85) }
        case .topHat:
            pen.rect(13.6, 3.4, 12.8, 10.6, 1, color)
            pen.rect(9, 13, 22, 3, 1.4, color)
            pen.rect(13.6, 10, 12.8, 2.2, 0, trim)
        case .beret:
            // A soft disc tilted over one side, a darker band hugging the head, its little stalk on top.
            if features { pen.fill(Paths.beretStalk, color) }
            pen.fill(Paths.beret, color)
            pen.fill(Paths.beretBand, color)
            pen.fill(Paths.beretBand, FacePalette.black, alpha: 0.22)
            if full { pen.hairline(Paths.beretFold, FacePalette.black, 0.6, alpha: 0.18) }
        case .party:
            pen.fill(Paths.party, color)
            if features { pen.fill(Paths.partyBands, trim) }
            pen.circle(20, 3.4, 1.5, FacePalette.gold)
        case .crown:
            pen.stroke(Paths.crown, crownRim, 1.8)
            pen.fill(Paths.crown, FacePalette.gold)
            if features { pen.circle(20, 11.6, 1, gem) }
        case .flowerCrown:
            let spots: [(CGFloat, CGFloat)] = [(11.4, 14.4), (14.6, 11.2), (20, 9.8), (25.4, 11.2), (28.6, 14.4)]
            let colors = [pink, yellow, FacePalette.white, yellow, pink]
            if features {
                pen.stroke(Paths.flowerVine, leaf, 1.2)
                for (cx, turn) in [(17.2, -20.0), (22.8, 20.0)] as [(CGFloat, CGFloat)] {
                    var t = CGAffineTransform(translationX: cx, y: 10.4).rotated(by: turn * .pi / 180)
                    pen.fill(CGPath(ellipseIn: CGRect(x: -1.4, y: -0.7, width: 2.8, height: 1.4), transform: &t), leaf)
                }
            }
            for (index, (cx, cy)) in spots.enumerated() {
                guard features else { pen.circle(cx, cy, 2, colors[index]); continue }
                for petal in 0..<5 {
                    let angle = -CGFloat.pi / 2 + CGFloat(petal) * 2 * .pi / 5
                    pen.circle(cx + 1.3 * cos(angle), cy + 1.3 * sin(angle), 1.15, colors[index])
                }
                pen.circle(cx, cy, 0.8, index == 2 ? yellow : cream)
            }
        case .wizard:
            pen.fill(Paths.wizard, color)
            pen.fill(CGPath(ellipseIn: CGRect(x: 8.8, y: 13.5, width: 22.4, height: 3.8), transform: nil), color)
            if features { pen.fill(Paths.wizardStar, FacePalette.gold) }
            if full { pen.circle(23.4, 12.6, 0.5, FacePalette.gold); pen.circle(17, 12.8, 0.4, FacePalette.gold) }
        case .chef:
            if features { pen.stroke(Paths.chefPuffs, chefEdge, 1.2); pen.stroke(Paths.chefBand, chefEdge, 1.2) }
            pen.fill(Paths.chefPuffs, FacePalette.white)
            pen.fill(Paths.chefBand, FacePalette.white)
            if full { pen.stroke(Paths.chefPleats, chefPleat, 0.6) }
        case .pirate:
            // A black bicorne with its front raised, a gold trim, a skull over crossed bones.
            pen.fill(Paths.pirate, pirate)
            if features {
                pen.stroke(Paths.pirateTrim, FacePalette.gold, 0.8)
                pen.stroke(Paths.pirateBones, bone, 0.9)
            }
            pen.circle(20, 9.6, features ? 1.8 : 2, bone)
            if features {
                pen.rect(18.9, 10.4, 2.2, 1.6, 0.5, bone)
                pen.circle(19.3, 9.5, 0.5, pirate)
                pen.circle(20.7, 9.5, 0.5, pirate)
            }
        case .devCap:
            pen.fill(Paths.capDome, color)
            pen.fill(Paths.capBrim, color)
            if features { pen.stroke(Paths.code, trim, 0.8) }
        case .bandana:
            pen.fill(Paths.bandana, color)
            pen.fill(Paths.bandanaKnot, color)
            if full { for (cx, cy) in [(14, 12.4), (18, 10.6), (22.4, 10.8), (26, 12.6), (20, 13.4)] as [(CGFloat, CGFloat)] { pen.circle(cx, cy, 0.55, trim) } }
        case .headband:
            pen.fill(Paths.headband, color)
        case .bucket:
            pen.fill(Paths.bucketCrown, color)
            pen.fill(Paths.bucketBrim, color)
            if full { pen.hairline(GridPen.line(12.6, 12.6, 27.4, 12.6), trim, 0.7, alpha: 0.5) }
        case .hood:
            pen.fill(Paths.hood, color)
        }
    }

    /// Parsed once: faces are drawn outside the layer cache too (menus, banners).
    private enum Paths {
        static let beanie = GridPen.path("M10 16.4 Q10 6.6 20 6.6 Q30 6.6 30 16.4 Z")
        static let capDome = GridPen.path("M10.4 16 Q10.4 7.2 20 7.2 Q29.6 7.2 29.6 16 Z")
        static let capBrim = GridPen.path("M18.6 14.4 L32.6 14.4 Q33.2 17 30.4 17 L18.6 17 Z")
        static let capBackBrim = GridPen.path("M13.6 9.6 Q20 2.8 26.4 9.6 Q20 7.4 13.6 9.6 Z")
        static let capBackStrap = GridPen.path("M17.2 16.1 Q20 12.6 22.8 16.1 Z")
        static let beret: CGPath = {
            var turn = CGAffineTransform(translationX: 21.2, y: 10.6).rotated(by: -8 * .pi / 180)
            return CGPath(ellipseIn: CGRect(x: -11.4, y: -4.2, width: 22.8, height: 8.4), transform: &turn)
        }()
        static let beretBand = GridPen.path("M11.6 14.2 Q20 12.2 28.4 14.2 L28.2 16 Q20 14.2 11.8 16 Z")
        static let beretStalk = GridPen.path("M21.6 6.4 L22 3.8 L23.4 4 L22.8 6.6 Z")
        static let beretFold = GridPen.path("M13 11.4 Q21 9 30.4 8.4")
        static let party = GridPen.path("M20 3.6 L25.6 15 L14.4 15 Z")
        static let partyBands = GridPen.path("M16.8 10 L23.2 10 L23.9 11.4 L16.1 11.4 Z M18.4 6.6 L21.6 6.6 L22.2 7.8 L17.8 7.8 Z")
        static let crown = GridPen.path("M11.6 14.6 L12.4 6.6 L16.2 10.6 L20 4.4 L23.8 10.6 L27.6 6.6 L28.4 14.6 Z")
        static let flowerVine = GridPen.path("M10.6 15.4 Q20 7.4 29.4 15.4")
        static let wizard = GridPen.path("M12.6 15.4 Q16.4 10.6 18.6 5.8 Q20.6 2 25.6 3.4 Q22.2 4.2 22.4 7.4 Q24.6 11.6 27.4 15.4 Z")
        static let wizardStar = GridPen.path("M19.4 9.4 L20 8 L20.6 9.4 L22 9.6 L20.9 10.5 L21.2 11.9 L20 11.1 L18.8 11.9 L19.1 10.5 L18 9.6 Z")
        static let chefPuffs: CGPath = {
            let puffs = CGMutablePath()
            for (cx, cy, r) in [(15.2, 9.4, 3.6), (24.8, 9.4, 3.6), (20, 7.6, 4.2)] as [(CGFloat, CGFloat, CGFloat)] {
                puffs.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            }
            return puffs
        }()
        static let chefBand = CGPath(roundedRect: CGRect(x: 12.6, y: 10.6, width: 14.8, height: 5.4), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
        static let chefPleats = GridPen.path("M16 11.4 L16 15.4 M20 11 L20 15.4 M24 11.4 L24 15.4")
        static let pirate = GridPen.path("M7.4 11.6 Q11.4 12.4 14 8.8 Q16.4 4.4 20 4.4 Q23.6 4.4 26 8.8 Q28.6 12.4 32.6 11.6 Q31 16.8 20 16 Q9 16.8 7.4 11.6 Z")
        static let pirateTrim = GridPen.path("M8.6 12.3 Q12.2 12.7 14.7 9.3 Q16.9 5.5 20 5.5 Q23.1 5.5 25.3 9.3 Q27.8 12.7 31.4 12.3")
        static let pirateBones = GridPen.path("M16.8 11.2 L23.2 14.4 M23.2 11.2 L16.8 14.4")
        static let code = GridPen.path("M17.4 9.4 L15.8 11.2 L17.4 13 M22.6 9.4 L24.2 11.2 L22.6 13 M20.8 9 L19.2 13.4")
        static let bandana = GridPen.path("M10.4 15.8 Q10.4 8.2 20 8.2 Q29.6 8.2 29.6 15.8 Q20 13.6 10.4 15.8 Z")
        static let bandanaKnot = GridPen.path("M28.4 13.4 L32.8 11.2 L31.8 14.8 Z M28.6 14.8 L32.4 17.2 L29.2 16.6 Z")
        static let headband = GridPen.path("M10.3 13.6 Q20 9.2 29.7 13.6 L29.8 16.4 Q20 12 10.2 16.4 Z")
        static let bucketCrown = GridPen.path("M12.4 14 Q12.6 7 20 7 Q27.4 7 27.6 14 Z")
        static let bucketBrim = GridPen.path("M8.4 16 Q9.4 12.8 12.4 12.8 L27.6 12.8 Q30.6 12.8 31.6 16 Q20 17.8 8.4 16 Z")
        static let hood = GridPen.path("M10.4 18 Q10.8 9.4 20 9.4 Q29.2 9.4 29.6 18 Q26.4 13.2 20 13.2 Q13.6 13.2 10.4 18 Z")
    }
}
