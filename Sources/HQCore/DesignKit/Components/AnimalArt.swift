import AppKit
import HQKit
import Synchronization

/// The animal faces (DESIGN.md §10): each animal's shapes on the 40 grid, its fit in the squircle, and the props it wears.
/// `FaceArt` paints the background and asks it for the head.
enum AnimalArt {
    /// Every head's main shape gets the area of a circle this wide; its whole drawing is centered at `center`, and it shrinks
    /// only to stay inside.
    static let target: CGFloat = 24
    static let center = CGPoint(x: 20, y: 20)
    static let edge: CGFloat = 1.6

    /// What a shape is to the head: its outline, its main shape (for the size), the shape props sit on, over a hat.
    struct Roles: OptionSet {
        let rawValue: Int
        static let silhouette = Roles(rawValue: 1)
        static let core = Roles(rawValue: 2)
        static let head = Roles(rawValue: 4)
        static let over = Roles(rawValue: 8)
    }

    /// A shape's roles, the smallest detail it shows at, its turn and its opacity.
    struct Opt {
        var roles: Roles = []
        var detail: FaceArt.Detail = .silhouette
        var rotation: CGFloat = 0
        var alpha: CGFloat = 1

        static let plain = Opt()
        static let s = Opt(roles: .silhouette)
        static let k = Opt(roles: [.silhouette, .core])
        static let h = Opt(roles: .head)
        static let sh = Opt(roles: [.silhouette, .head])
        static let s1 = Opt(roles: .silhouette, detail: .features)
        static let o = Opt(roles: [.silhouette, .over])
        static let over = Opt(roles: .over)
        static let o1 = Opt(roles: [.silhouette, .over], detail: .features)
        static let over2 = Opt(roles: .over, detail: .full)
        static let d1 = Opt(detail: .features)
        static let d2 = Opt(detail: .full)

        func rot(_ degrees: CGFloat) -> Opt { var next = self; next.rotation = degrees; return next }
        func alpha(_ value: CGFloat) -> Opt { var next = self; next.alpha = value; return next }
    }

    struct Shape {
        enum Kind { case fill(CGPath), stroke(CGPath, width: CGFloat), eyes }
        var kind: Kind
        var color: CGColor
        var opt: Opt
        /// Its outline, sampled, for measuring.
        var points: [CGPoint]
        var area: CGFloat

        var isEyes: Bool { if case .eyes = kind { true } else { false } }
        var pad: CGFloat { if case .stroke(_, let width) = kind { width / 2 } else { 0 } }
    }

    /// Two eyes `dx` either side of `x`; light ones on dark fur.
    struct Eyes {
        var x: CGFloat = 20
        var y: CGFloat
        var dx: CGFloat
        var light = false
        var size: CGFloat = 1
    }

    /// Where a hat sits on a head whose eyes stick out above it (the frog's, the hippo's): on the eyes, its brim
    /// on `brim`, as wide as `x0` to `x1`.
    struct HatBox {
        var x0: CGFloat
        var x1: CGFloat
        var brim: CGFloat
    }

    /// The head props are placed on, measured on the animal's own grid.
    struct Anchor {
        var x: CGFloat
        var hx: CGFloat
        var top: CGFloat
        var bottom: CGFloat
        var x0: CGFloat
        var x1: CGFloat
        var eyeY: CGFloat
        var eyeDX: CGFloat
        /// The face's bottom and width there, where a bow tie or a scarf goes: the head's, or its muzzle's below it (the hippo's).
        var chin: CGFloat
        var jaw: CGFloat
        var width: CGFloat { x1 - x0 }
        /// Props scale with the head's width, up to a wide head's.
        var k: CGFloat { min(width, 21) / 19 }
    }

    struct Figure {
        var shapes: [Shape]
        var eyes: Eyes?
        var anchor: Anchor
        /// The top of its eyes: a hat's brim stays above it.
        var eyeTop: CGFloat
        /// Eyes on dark fur or a mask: eyewear there is drawn light.
        var darkEyes: Bool
        var hatBox: HatBox?
        /// The head's outlines, for its width at a height.
        var head: [[CGPoint]]
        /// Its main shape's center, which sits at x 20 in the tile, and its scale there bare.
        var middle: CGPoint
        var size: CGFloat
        /// Its outline, which stays in the tile, and its whole drawing, which is centered; eyes and props out.
        var outline: CGRect
        var drawing: CGRect
        /// Its outline's points.
        var rim: [CGPoint]

        /// The head's left and right at `y`, where its outlines cross that height.
        func span(at y: CGFloat) -> (CGFloat, CGFloat)? {
            var xs: [CGFloat] = []
            for outline in head {
                for (index, a) in outline.enumerated() {
                    let b = outline[(index + 1) % outline.count]
                    guard a.y != b.y, (a.y - y) * (b.y - y) <= 0 else { continue }
                    xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
                }
            }
            guard let low = xs.min(), let high = xs.max() else { return nil }
            return (low, high)
        }
    }

    /// Where a face sits in its tile: its fit onto the 40 grid and the grid units of the tile per unit of its own.
    struct Placement: Sendable {
        var fit: CGAffineTransform
        var scale: CGFloat
    }

    static let figures: [Animal: Figure] = Dictionary(uniqueKeysWithValues: Animal.allCases.map { ($0, figure($0)) })

    /// Each animal's place with each prop on, measured the first time it's drawn.
    private static let placements = Mutex<[Int: Placement]>([:])

    /// Where `animal` wearing `prop` sits: a head and its prop are sized and centered together.
    static func placement(_ animal: Animal, _ prop: Prop) -> Placement? {
        guard let figure = figures[animal] else { return nil }
        let key = animal.rawValue * 64 + prop.rawValue
        if let known = placements.withLock({ $0[key] }) { return known }
        let place = place(figure, with: measure(figure, prop, on: animal))
        placements.withLock { $0[key] = place }
        return place
    }

    /// The head of `face`, its prop included, on a context set to the 40 grid; `scale` is points per grid unit.
    static func draw(_ face: AnimalFace, colors: FaceColors, detail: FaceArt.Detail, scale: CGFloat, in ctx: CGContext) {
        guard let figure = figures[face.animal], let place = placement(face.animal, face.prop) else { return }
        ctx.saveGState()
        ctx.concatenate(place.fit)
        let pen = GridPen(ctx, detail: detail, scale: scale * place.scale)
        let shown = figure.shapes.filter { $0.opt.detail <= detail }
        var eyesDone = false
        for shape in shown where !shape.opt.roles.contains(.over) {
            if shape.isEyes { eyes(figure.eyes, detail: detail, in: ctx); eyesDone = true } else { paint(shape, pen: pen) }
        }
        if !eyesDone { eyes(figure.eyes, detail: detail, in: ctx) }
        let props = Props(pen: pen, figure: figure, face: face, colors: colors, detail: detail)
        // A hat or band on eyes that stick out goes over them, their stalks too.
        let under = face.prop.isUnder && !(figure.hatBox != nil && (face.prop.isHat || face.prop == .sweatband))
        if under { props.draw() }
        for shape in shown where shape.opt.roles.contains(.over) { paint(shape, pen: pen) }
        if !under { props.draw() }
        ctx.restoreGState()
    }

    private static func paint(_ shape: Shape, pen: GridPen) {
        pen.ctx.setAlpha(shape.opt.alpha)
        switch shape.kind {
        case .fill(let path): pen.fill(path, shape.color)
        case .stroke(let path, let width): pen.stroke(path, shape.color, width)
        case .eyes: break
        }
        pen.ctx.setAlpha(1)
    }

    private static func eyes(_ eyes: Eyes?, detail: FaceArt.Detail, in ctx: CGContext) {
        guard let eyes else { return }
        let radius = (detail == .silhouette ? 1.7 : detail == .features ? 1.45 : 1.3) * eyes.size
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: SRGB) {
            ctx.setFillColor(FaceArt.cg(color))
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        for x in [eyes.x - eyes.dx, eyes.x + eyes.dx] {
            if eyes.light {
                disc(x, eyes.y, radius + 0.55, FacePalette.inkLight)
                disc(x, eyes.y, radius * 0.72, FacePalette.inkDark)
            } else {
                disc(x, eyes.y, radius, FacePalette.inkDark)
            }
            if detail == .full { disc(x + radius * 0.32, eyes.y - radius * 0.34, radius * 0.28, FacePalette.white) }
        }
    }

    // MARK: Building

    private static func make(eyes: Eyes?, glasses: Eyes? = nil, weight: CGFloat = 1, hatBox: HatBox? = nil, ownEyes: CGFloat? = nil, darkEyes: Bool = false,
                             _ parts: [[Shape]]) -> Figure {
        let shapes = parts.flatMap { $0 }
        let real = shapes.filter { !$0.isEyes }
        let core = real.filter { $0.opt.roles.contains(.core) }
        let diameter = 2 * (core.reduce(0) { $0 + $1.area } / .pi).squareRoot()
        let main = box(core)
        let outline = box(real.filter { !$0.opt.roles.isDisjoint(with: [.silhouette, .core]) })
        let marked = real.filter { $0.opt.roles.contains(.head) }
        let heads = marked.isEmpty ? core : marked
        let head = box(heads)
        // A marked head inside the main shape is its face (the lion's in its mane); above it, the top of a longer face (the hippo's).
        let (chin, jaw) = main.contains(head) || head.maxY >= main.maxY ? (head.maxY, head.width) : (main.maxY, main.width)
        let at = eyes ?? glasses ?? Eyes(y: 20, dx: 4)
        let anchor = Anchor(x: at.x, hx: head.midX, top: head.minY, bottom: head.maxY, x0: head.minX, x1: head.maxX, eyeY: at.y, eyeDX: at.dx,
                            chin: chin, jaw: jaw)
        // Its eyes at 21 to 31 pt, ringed when light, or the radius of the eyes it draws itself.
        let radius = eyes.map { 1.45 * $0.size + ($0.light ? 0.55 : 0) } ?? ownEyes ?? 1.45
        return Figure(shapes: shapes, eyes: eyes, anchor: anchor, eyeTop: at.y - radius, darkEyes: darkEyes, hatBox: hatBox,
                      head: heads.map(\.points), middle: CGPoint(x: main.midX, y: main.midY), size: target / diameter * weight,
                      outline: outline, drawing: box(real), rim: real.filter { !$0.opt.roles.isDisjoint(with: [.silhouette, .core]) }.flatMap(\.points))
    }

    /// The tile's squircle, `edge` / 2 in: what a face's outline stays inside.
    private static let tile = FaceArt.squircle(40 - edge).copy(using: [CGAffineTransform(translationX: edge / 2, y: edge / 2)]) ?? FaceArt.squircle(40)

    /// Its main shape at its size, its drawing and prop centered, shrunk only to keep its outline and prop inside the tile:
    /// their box `edge` in from its sides, their points inside its rounded corners.
    private static func place(_ figure: Figure, with prop: GridPen.Bounds?) -> Placement {
        let extra = prop?.box ?? .null
        let outline = figure.outline.union(extra), drawing = figure.drawing.union(extra)
        let (cx, cy) = (figure.middle.x, figure.middle.y)
        var scale = min(figure.size, (20 - edge) / (cx - outline.minX), (20 - edge) / (outline.maxX - cx), (40 - 2 * edge) / outline.height)
        let rim = figure.rim + (prop?.points ?? [])
        while true {
            let y = min(max(center.y - (drawing.midY - cy) * scale, edge - (outline.minY - cy) * scale), 40 - edge - (outline.maxY - cy) * scale)
            let fit = CGAffineTransform(translationX: 20 - cx * scale, y: y - cy * scale).scaledBy(x: scale, y: scale)
            if scale < 0.5 || rim.allSatisfy({ tile.contains($0.applying(fit)) }) { return Placement(fit: fit, scale: scale) }
            scale *= 0.98
        }
    }

    /// What `prop` covers on `figure`'s grid, at full detail: nothing for none.
    private static func measure(_ figure: Figure, _ prop: Prop, on animal: Animal) -> GridPen.Bounds? {
        guard prop != .none, let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var face = AnimalFace(id: "")
        face.animal = animal
        face.prop = prop
        let bounds = GridPen.Bounds()
        Props(pen: GridPen(ctx, detail: .full, scale: 1.6, bounds: bounds), figure: figure, face: face, colors: .reference, detail: .full).draw()
        return bounds
    }

    private static func box(_ shapes: [Shape]) -> CGRect {
        var (x0, y0, x1, y1) = (CGFloat.infinity, CGFloat.infinity, -CGFloat.infinity, -CGFloat.infinity)
        for shape in shapes {
            for point in shape.points {
                x0 = min(x0, point.x - shape.pad); x1 = max(x1, point.x + shape.pad)
                y0 = min(y0, point.y - shape.pad); y1 = max(y1, point.y + shape.pad)
            }
        }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// How far below a head's top each hat reaches, on the hats' own grid (top at 10).
    static func brim(of prop: Prop) -> CGFloat {
        switch prop {
        case .beanie: 17.8
        case .cap, .devCap: 17
        case .capBack: 16.1
        case .topHat, .chef: 16
        case .beret: 16
        case .party: 15
        case .crown: 14.6
        case .flowerCrown: 16.4
        case .wizard: 17.3
        case .pirate: 16
        case .bandana: 17.2
        default: 10
        }
    }

    /// Where a hat goes on `figure`: its middle, its top and its scale from a head 19 wide. Its brim is as wide as the head where
    /// it sits, raised at most 3 until it clears the eyes; on eyes that stick out above the head, it sits on them.
    static func hatFit(_ figure: Figure, _ prop: Prop) -> (x: CGFloat, top: CGFloat, k: CGFloat) {
        let depth = brim(of: prop) - 10
        if let box = figure.hatBox {
            let k = (box.x1 - box.x0) / 19
            return ((box.x0 + box.x1) / 2, box.brim - depth * k, k)
        }
        let a = figure.anchor
        var (k, top) = (a.k, a.top)
        for _ in 0..<3 {
            top = a.top - min(3, max(0, a.top + depth * k - (figure.eyeTop - 0.6)))
            guard let (left, right) = figure.span(at: top + depth * k) else { break }
            k = min(max((right - left) * 1.04, 0.7 * a.width), 21) / 19
        }
        return (a.hx, top, k)
    }

    /// Where a forehead band sits on `figure`: its middle's height, its half height, and its ends: between the head's top and its
    /// eyes, or on the eyes where its hats sit.
    static func band(_ figure: Figure) -> (y: CGFloat, half: CGFloat, ends: (CGFloat, CGFloat)?) {
        let a = figure.anchor, half = 1.3 * a.k
        if let box = figure.hatBox { return (box.brim - half + 0.4, half, (box.x0, box.x1)) }
        let y = max(a.top + 0.5 + half, min((a.top + figure.eyeTop) / 2 + 0.4, figure.eyeTop - 0.4 - half))
        return (y, half, figure.span(at: y))
    }

    /// Each animal's drawing on the 40 grid with `prop` on, its eyes in and its prop out: what reads as its place in the tile.
    static func drawn(_ animal: Animal, _ prop: Prop = .none) -> CGRect {
        guard let figure = figures[animal], let place = placement(animal, prop) else { return .zero }
        return box(figure.shapes.filter { !$0.isEyes }).applying(place.fit)
    }

    /// The animals and hats or forehead bands that reach the eyes' centers: none, for the self-test.
    static func eyesUnderHats() -> [String] {
        figures.flatMap { animal, figure in
            Prop.allCases.filter { $0.isHat || $0 == .sweatband }.compactMap { prop -> String? in
                let fit = hatFit(figure, prop)
                let bottom = prop.isHat ? fit.top + (brim(of: prop) - 10) * fit.k : band(figure).y + band(figure).half
                return bottom < figure.anchor.eyeY ? nil : "\(animal) \(prop)"
            }
        }
    }

    /// The animals whose main color, which the background rule reads, isn't their main shape's: none, for the self-test.
    static func mainsOffArt() -> [String] {
        figures.compactMap { animal, figure in
            let core = figure.shapes.filter { $0.opt.roles.contains(.core) }
            return !core.isEmpty && core.allSatisfy({ $0.color == FaceArt.cg(animal.main) }) ? nil : "\(animal)"
        }
    }

    private static let mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 40, ty: 0)

    private static func mirrored(_ shapes: [Shape]) -> [Shape] {
        shapes.map { shape in
            var next = shape
            var flip = mirror
            switch shape.kind {
            case .fill(let path): next.kind = .fill(path.copy(using: &flip) ?? path)
            case .stroke(let path, let width): next.kind = .stroke(path.copy(using: &flip) ?? path, width: width)
            case .eyes: break
            }
            next.points = shape.points.map { $0.applying(mirror) }
            return next
        }
    }

    private static let eyesHere = [Shape(kind: .eyes, color: FaceArt.cg(FacePalette.inkDark), opt: .plain, points: [], area: 0)]

    private static func E(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: UInt32, _ opt: Opt = .plain) -> [Shape] {
        var turn = CGAffineTransform(translationX: cx, y: cy).rotated(by: opt.rotation * .pi / 180)
        let path = CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2), transform: &turn)
        let points = (0..<32).map { step in
            let angle = CGFloat(step) / 32 * 2 * .pi
            return CGPoint(x: rx * cos(angle), y: ry * sin(angle)).applying(turn)
        }
        return [Shape(kind: .fill(path), color: FaceArt.cg(SRGB(hex: color)), opt: opt, points: points, area: .pi * rx * ry)]
    }

    private static func C(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: UInt32, _ opt: Opt = .plain) -> [Shape] {
        E(cx, cy, r, r, color, opt)
    }

    private static func E2(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: UInt32, _ opt: Opt = .plain) -> [Shape] {
        E(cx, cy, rx, ry, color, opt) + E(40 - cx, cy, rx, ry, color, opt.rot(-opt.rotation))
    }

    private static func C2(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: UInt32, _ opt: Opt = .plain) -> [Shape] {
        E2(cx, cy, r, r, color, opt)
    }

    private static func P(_ d: String, _ color: UInt32, _ opt: Opt = .plain) -> [Shape] {
        let (path, points) = parse(d)
        return [Shape(kind: .fill(path), color: FaceArt.cg(SRGB(hex: color)), opt: opt, points: points, area: area(points))]
    }

    private static func P2(_ d: String, _ color: UInt32, _ opt: Opt = .plain) -> [Shape] {
        let shape = P(d, color, opt)
        return shape + mirrored(shape)
    }

    private static func L(_ d: String, _ color: UInt32, _ width: CGFloat, _ opt: Opt = .plain) -> [Shape] {
        let (path, points) = parse(d)
        return [Shape(kind: .stroke(path, width: width), color: FaceArt.cg(SRGB(hex: color)), opt: opt, points: points, area: 0)]
    }

    private static func L2(_ d: String, _ color: UInt32, _ width: CGFloat, _ opt: Opt = .plain) -> [Shape] {
        let shape = L(d, color, width, opt)
        return shape + mirrored(shape)
    }

    private static func area(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 2 else { return 0 }
        var sum: CGFloat = 0
        for (index, point) in points.enumerated() {
            let next = points[(index + 1) % points.count]
            sum += point.x * next.y - point.y * next.x
        }
        return abs(sum) / 2
    }

    /// A path in SVG's absolute M, L, Q, C and Z, and its outline sampled along its curves.
    static func parse(_ d: String) -> (CGPath, [CGPoint]) {
        var tokens: [String] = []
        var number = ""
        for character in d {
            if "MLQCZ".contains(character) {
                if !number.isEmpty { tokens.append(number); number = "" }
                tokens.append(String(character))
            } else if character == " " || character == "," {
                if !number.isEmpty { tokens.append(number); number = "" }
            } else if character == "-" && !number.isEmpty {
                tokens.append(number)
                number = "-"
            } else {
                number.append(character)
            }
        }
        if !number.isEmpty { tokens.append(number) }
        let path = CGMutablePath()
        var points: [CGPoint] = []
        var index = 0
        var command = "M"
        var current = CGPoint.zero
        func value() -> CGFloat { defer { index += 1 }; return index < tokens.count ? CGFloat(Double(tokens[index]) ?? 0) : 0 }
        func point() -> CGPoint { let x = value(); return CGPoint(x: x, y: value()) }
        while index < tokens.count {
            if "MLQCZ".contains(tokens[index]) { command = tokens[index]; index += 1 }
            switch command {
            case "Z":
                path.closeSubpath()
            case "M":
                current = point()
                path.move(to: current)
                points.append(current)
                command = "L"
            case "L":
                current = point()
                path.addLine(to: current)
                points.append(current)
            case "Q":
                let (control, end) = (point(), point())
                for step in 1...8 {
                    let t = CGFloat(step) / 8, u = 1 - t
                    points.append(CGPoint(x: u * u * current.x + 2 * u * t * control.x + t * t * end.x,
                                          y: u * u * current.y + 2 * u * t * control.y + t * t * end.y))
                }
                path.addQuadCurve(to: end, control: control)
                current = end
            case "C":
                let (one, two, end) = (point(), point(), point())
                for step in 1...10 {
                    let t = CGFloat(step) / 10, u = 1 - t
                    points.append(CGPoint(x: u * u * u * current.x + 3 * u * u * t * one.x + 3 * u * t * t * two.x + t * t * t * end.x,
                                          y: u * u * u * current.y + 3 * u * u * t * one.y + 3 * u * t * t * two.y + t * t * t * end.y))
                }
                path.addCurve(to: end, control1: one, control2: two)
                current = end
            default:
                index += 1
            }
            if command == "Z" { command = "M" }
        }
        return (path, points)
    }

    /// A lion's mane: `count` rounded lobes between two radii.
    private static func scallop(_ cx: CGFloat, _ cy: CGFloat, _ inner: CGFloat, _ outer: CGFloat, _ count: Int) -> String {
        func at(_ angle: CGFloat, _ r: CGFloat) -> String { "\(rounded(cx + r * cos(angle))) \(rounded(cy + r * sin(angle)))" }
        var d = "M\(at(0, inner))"
        for lobe in 0..<count {
            let a0 = CGFloat(lobe) * 2 * .pi / CGFloat(count), a1 = CGFloat(lobe + 1) * 2 * .pi / CGFloat(count)
            d += " Q\(at((a0 + a1) / 2, outer)) \(at(a1, inner))"
        }
        return d + " Z"
    }

    /// A hedgehog's quills: `count` soft points over an arc.
    private static func quills(_ cx: CGFloat, _ cy: CGFloat, _ outer: CGFloat, _ inner: CGFloat, _ count: Int, _ from: CGFloat, _ to: CGFloat) -> String {
        func at(_ angle: CGFloat, _ r: CGFloat) -> String { "\(rounded(cx + r * cos(angle))) \(rounded(cy + r * sin(angle)))" }
        let step = (to - from) / CGFloat(count)
        var d = "M\(rounded(cx)) \(rounded(cy)) L\(at(from, inner))"
        for quill in 0..<count {
            let a = from + CGFloat(quill) * step
            d += " Q\(at(a + step * 0.2, inner + (outer - inner) * 0.6)) \(at(a + step * 0.5, outer))"
            d += " Q\(at(a + step * 0.8, inner + (outer - inner) * 0.35)) \(at(a + step, inner))"
        }
        return d + " Z"
    }

    private static func rounded(_ value: CGFloat) -> String { String(format: "%.2f", value) }

    // MARK: The animals

    private static func figure(_ animal: Animal) -> Figure {
        switch animal {
        case .fox: make(eyes: Eyes(y: 18.8, dx: 4), [
            P2("M10.4 16 L11.6 4.6 L19 11.2 Z", 0xE9823A, .s), P2("M12.4 7.4 L13 12 L16.4 10.6 Z", 0x3B2A22, .d1),
            P("M9.6 17.4 Q9.6 10.8 20 10.8 Q30.4 10.8 30.4 17.4 Q30.4 22.6 26 26.8 Q22 30.8 20 30.8 Q18 30.8 14 26.8 Q9.6 22.6 9.6 17.4 Z", 0xE9823A, .k),
            P("M9.8 19.2 Q13.6 22.6 17.2 22.2 Q20 21.8 20 21.8 Q20 21.8 22.8 22.2 Q26.4 22.6 30.2 19.2 Q29.8 23.4 26 26.8 Q22 30.8 20 30.8 Q18 30.8 14 26.8 Q10.2 23.4 9.8 19.2 Z", 0xFFF4E6),
            E(20, 27.2, 1.6, 1.15, 0x3B2A22) ])
        case .cat: make(eyes: nil, glasses: Eyes(y: 20, dx: 4.1), ownEyes: 2.3, darkEyes: true, [
            P2("M10.2 17 L11 6.2 L18.4 11.6 Z", 0x2F2C35, .s), P2("M11.8 9 L12.2 13 L15.6 11.8 Z", 0xF29BB0, .d1),
            E(20, 21.2, 10.4, 9.2, 0x2F2C35, .k),
            C2(15.9, 20, 2.3, 0xC8DD5A), E2(15.9, 20, 0.75, 1.75, 0x160C08), C2(16.6, 19.2, 0.45, 0xFFFFFF, .d2),
            P("M18.8 24.2 L21.2 24.2 L20 25.6 Z", 0xF29BB0, .d1), L2("M8.6 23.4 L13.6 24.4 M8.8 26.4 L13.6 25.6", 0xD9D4E0, 0.6, .d2) ])
        case .dog: make(eyes: Eyes(y: 19.4, dx: 3.6), [
            E(20, 20.8, 9.6, 9.8, 0xD4A06A, .k), E(23.6, 19.4, 3.2, 3.4, 0x8A5532, .d1), E(20, 25.8, 5.4, 4, 0xF5E6D3),
            P2("M11.2 12.6 Q6.2 12.4 6.4 20.6 Q6.6 26 9.4 26 Q12.2 25.8 12.6 18.6 Q12.8 14.6 11.2 12.6 Z", 0x8A5532, .s),
            eyesHere, E(20, 23.8, 2, 1.4, 0x2A1F1B), L("M18 26.4 Q20 27.8 22 26.4", 0x2A1F1B, 0.9, .d1), P("M19.2 27.2 Q20 30 20.8 27.2 Z", 0xE96A7E, .d2) ])
        case .bear: make(eyes: Eyes(y: 19.6, dx: 3.9), [
            C2(11.8, 12.2, 3.8, 0x8B5A3A, .s), C2(11.8, 12.2, 2, 0xD4AE86, .d1),
            E(20, 21, 10.2, 9.6, 0x8B5A3A, .k), E(20, 25.2, 4.8, 3.6, 0xD9B48E),
            E(20, 23.8, 1.9, 1.3, 0x2A1A12), L("M20 25 L20 26.2 M18.4 26.8 Q20 27.8 21.6 26.8", 0x2A1A12, 0.8, .d2) ])
        case .panda: make(eyes: Eyes(y: 19.8, dx: 4, light: true), [
            C2(12, 12, 3.8, 0x24232B, .s), E(20, 21, 10.4, 9.6, 0xF7F6F2, .k), E2(15.8, 20.2, 2.8, 3.8, 0x24232B, .plain.rot(35)),
            E(20, 24.6, 1.6, 1.1, 0x24232B), L("M18.6 26.4 Q20 27.4 21.4 26.4", 0x24232B, 0.8, .d2) ])
        case .koala: make(eyes: Eyes(y: 19.6, dx: 4.6, size: 0.85), [
            E2(10.4, 13.8, 4.8, 4.6, 0x9EA4AB, .s), E2(10.8, 14.2, 2.8, 2.6, 0xEFE8EE, .d1),
            E(20, 21.6, 9.6, 9, 0x9EA4AB, .k), E(20, 23.8, 2.4, 3.2, 0x2E2A33) ])
        case .rabbit: make(eyes: Eyes(y: 21, dx: 3.8), [
            E2(15.6, 9, 2.8, 7, 0xE8DED2, .s.rot(-10)), E2(15.6, 9.4, 1.3, 5.2, 0xF4AFC0, .d1.rot(-10)),
            E(20, 22.6, 9.4, 8.8, 0xE8DED2, .k), P("M18.9 24.4 L21.1 24.4 L20 25.6 Z", 0xF08AA0),
            L("M18.2 25.8 Q20 26.8 21.8 25.8", 0x5A3A3A, 0.8, .d1), P("M19.1 26.5 L20.9 26.5 L20.9 28 L19.1 28 Z", 0xFFFFFF, .d2) ])
        case .mouse: make(eyes: Eyes(y: 20, dx: 3.6), [
            C2(11, 12, 5.4, 0xB3AEBF, .s), C2(11, 12, 3.4, 0xF4AFC0, .d1),
            P("M11.4 20 Q11.4 13.6 20 13.6 Q28.6 13.6 28.6 20 Q28.6 25 20 30.2 Q11.4 25 11.4 20 Z", 0xB3AEBF, .k),
            C(20, 28.4, 1.4, 0xE77F98), L2("M9.4 24.4 L15 25.4 M9.8 27.4 L15.2 26.4", 0x7E7890, 0.55, .d2) ])
        case .pig: make(eyes: Eyes(y: 19, dx: 4.6), [
            P2("M10.6 15.4 L11 7.6 L17.6 12 Z", 0xF5AFC0, .s), P2("M11.8 10 L12 13.4 L15 12.2 Z", 0xE07B98, .d1),
            E(20, 21.2, 10.4, 9.4, 0xF5AFC0, .k), E(20, 24.6, 4.6, 3.2, 0xE68AA3), E2(18.4, 24.6, 0.8, 1.2, 0x9C3E5A, .d1) ])
        case .cow: make(eyes: Eyes(y: 19.6, dx: 4), [
            E2(9, 17.4, 3.6, 1.9, 0xF8F5EF, .s.rot(20)),
            E(20, 20.6, 9.4, 9.4, 0xF8F5EF, .k), P("M21.2 11.4 Q27.8 10.8 29 16.6 Q26.4 18.6 23.6 16.8 Q20.6 15 21.2 11.4 Z", 0x2B2A30),
            E(20, 26.4, 6.8, 4.4, 0xF3B6C0), E2(17.8, 26.2, 0.9, 1.2, 0x9C5A66, .d1),
            P2("M12.6 12.4 Q9.4 9.6 9.4 6 Q12.2 7.6 14.6 10.6 Z", 0xE6D3A3, .o) ])
        case .lion: make(eyes: Eyes(y: 20.4, dx: 3.6), weight: 1.2, [
            P(scallop(20, 21, 12.4, 15.8, 12), 0xA85A22, .k), C2(13.2, 13.6, 2.6, 0xEDB25A), C2(13.2, 13.6, 1.3, 0xC98A3C, .d2),
            E(20, 22, 8.8, 8.6, 0xEDB25A, .h), E(20, 25.6, 4.4, 3.2, 0xF8E2B8),
            P("M18.4 23.6 L21.6 23.6 L20 25.4 Z", 0x4A2A16), L("M20 25.4 L20 26.6 M18.4 27.2 Q20 28 21.6 27.2", 0x4A2A16, 0.8, .d2) ])
        case .tiger: make(eyes: Eyes(y: 19.4, dx: 4), [
            C2(11.6, 12.4, 3.4, 0xF2902E, .s), C2(11.6, 12.4, 1.8, 0xFFF6EA, .d1),
            E(20, 21, 10.4, 9.6, 0xF2902E, .k), P("M18.8 11.6 L20 16 L21.2 11.6 Z", 0x2A1E1A),
            P2("M14.6 12.6 L16.6 15.4 L16.2 12 Z", 0x2A1E1A, .d1), P2("M9.8 19.6 L13.8 20.6 L10 22 Z", 0x2A1E1A, .d1),
            E(20, 25.4, 5.8, 3.8, 0xFFF6EA), P("M18.6 23.4 L21.4 23.4 L20 24.8 Z", 0xE46B7C) ])
        case .owl: make(eyes: nil, glasses: Eyes(y: 20, dx: 4.2), ownEyes: 4.8, [
            P("M9.4 7.6 L14.6 12 Q20 10.2 25.4 12 L30.6 7.6 L30.2 18 Q31 30.6 20 30.8 Q9 30.6 9.8 18 Z", 0x94704F, .k),
            C2(15.8, 20, 4.8, 0xEAD8BA), C2(15.8, 20, 2.9, 0xF6C443), C2(15.8, 20, 1.5, 0x160C08), C2(16.5, 19.3, 0.5, 0xFFFFFF, .d2),
            P("M18.6 23.2 L21.4 23.2 L20 26.2 Z", 0xE8952C), L("M15.6 28 Q16.8 29 18 28 M22 28 Q23.2 29 24.4 28", 0xEAD8BA, 0.8, .d2) ])
        case .penguin: make(eyes: Eyes(y: 19.8, dx: 3.8), [
            E(20, 20.8, 10.4, 10, 0x25262E, .k),
            P("M20 15.6 Q17 12 13.8 13.8 Q10.8 15.8 11.8 21.6 Q13.2 28.8 20 29.8 Q26.8 28.8 28.2 21.6 Q29.2 15.8 26.2 13.8 Q23 12 20 15.6 Z", 0xF8F8F6),
            eyesHere, E(20, 23.8, 2.8, 1.5, 0xF3A53A), E2(14.4, 24.4, 1.6, 0.9, 0xF08AA0, .d2.alpha(0.5)) ])
        case .frog: make(eyes: nil, glasses: Eyes(y: 15.4, dx: 6), hatBox: HatBox(x0: 13.4, x1: 26.6, brim: 13.2), ownEyes: 2.9, [
            E(20, 23.4, 11.4, 7.8, 0x6CBF5B, .k), C2(14, 15.2, 4.4, 0x6CBF5B, .s),
            C2(14, 15.2, 2.9, 0xFFFFFF), C2(14, 15.6, 1.6, 0x160C08), C2(14.6, 15, 0.45, 0xFFFFFF, .d2),
            L("M12.6 24.6 Q20 29.6 27.4 24.6", 0x2E5A26, 1.2), C2(18.6, 21, 0.45, 0x2E5A26, .d2), E2(12.2, 23.2, 1.6, 1, 0xF39AAE, .d2.alpha(0.6)) ])
        case .monkey: make(eyes: Eyes(y: 19.4, dx: 3.6), [
            C2(9.4, 20.6, 3.4, 0x7A4E32, .s), C2(9.4, 20.6, 2, 0xEFC9A0, .d1),
            E(20, 20.4, 9.8, 10, 0x7A4E32, .k), P("M18 10.8 Q19 7.8 21.4 8.6 Q20.2 9.6 20.8 10.8 Z", 0x7A4E32, .s1),
            P("M20 17.6 Q18.6 14 15.8 14.6 Q12.4 15.6 13 20 Q13.4 22 14.4 23 Q13.6 29.2 20 29.4 Q26.4 29.2 25.6 23 Q26.6 22 27 20 Q27.6 15.6 24.2 14.6 Q21.4 14 20 17.6 Z", 0xEFC9A0),
            C2(19, 24.2, 0.55, 0x2A1A12, .d1), L("M17.4 26.4 Q20 28.2 22.6 26.4", 0x2A1A12, 0.9, .d1) ])
        case .raccoon: make(eyes: Eyes(y: 19.4, dx: 4.2, light: true), darkEyes: true, [
            P2("M10.8 15.4 Q10.2 7.4 12.8 7 Q16.2 7.8 18.2 11.6 Z", 0x8E8A93, .s), P2("M12 9.6 Q12.2 12.4 12.6 13.6 L15.6 11.4 Q14 9.6 12 9.6 Z", 0x2C2A33, .d1),
            E(20, 21, 10.4, 9.6, 0x8E8A93, .k), P("M14 21.6 Q20 19.6 26 21.6 Q25.4 29.4 20 30.2 Q14.6 29.4 14 21.6 Z", 0xF5F2F0),
            P("M9.8 19.4 Q11.4 15.4 15.8 16.4 Q20 17.6 24.2 16.4 Q28.6 15.4 30.2 19.4 Q28.8 23.4 24.4 22.6 Q20 21.4 15.6 22.6 Q11.2 23.4 9.8 19.4 Z", 0x2C2A33),
            P("M19 11.6 L21 11.6 L20.6 16.6 L19.4 16.6 Z", 0x2C2A33, .d1), E(20, 25.6, 1.8, 1.3, 0x2C2A33) ])
        case .hedgehog: make(eyes: Eyes(y: 20.4, dx: 3.6), [
            P(quills(20, 21.6, 15.6, 10.6, 9, .pi * 0.9, .pi * 2.1), 0x7A5A44, .s),
            E(20, 21.6, 10.8, 9.8, 0x7A5A44, .k), P(quills(20, 21.6, 13.4, 10.4, 9, .pi * 0.95, .pi * 2.05), 0x9A7558, .d2),
            C2(12.8, 15, 2.2, 0xF2DDBE), C2(12.8, 15, 1.1, 0xE2A9A2, .d2),
            P("M11.6 20 Q11.6 13.6 20 13.6 Q28.4 13.6 28.4 20 Q28.4 25 22 29.4 Q20 30.8 18 29.4 Q11.6 25 11.6 20 Z", 0xF2DDBE, .h),
            E(20, 25, 1.8, 1.4, 0x2A1E1A), L("M18.6 27.4 Q20 28.4 21.4 27.4", 0x6B4A36, 0.8, .d1), E2(14.6, 23.6, 1.5, 0.9, 0xF08AA0, .d2.alpha(0.6)) ])
        case .sheep: make(eyes: Eyes(y: 21, dx: 2.8, light: true), weight: 0.96, darkEyes: true, [
            C(20, 18, 9, 0xF4F1EA, .k), C2(13.6, 12.4, 4, 0xF4F1EA, .s), C(20, 10.6, 4.4, 0xF4F1EA, .s), C2(10.8, 17.6, 3.6, 0xF4F1EA, .s), C2(11.6, 23, 3.2, 0xF4F1EA, .s),
            E2(10.4, 20.6, 3.2, 1.6, 0x3D3743, .plain.rot(-25)), E(20, 22.8, 6.6, 7.6, 0x3D3743),
            C(20, 15.8, 3.4, 0xF4F1EA), C2(17, 16.4, 2.6, 0xF4F1EA), eyesHere, L("M18.6 27 Q20 28 21.4 27", 0xF4F1EA, 0.8, .d1) ])
        case .chick: make(eyes: Eyes(y: 19.8, dx: 4), [
            P("M19.4 11.8 Q17.6 7.6 20.2 6.8 Q19.8 9.2 22.2 8.4 Q21.8 10.8 20.8 11.8 Z", 0xF8D24A, .s), C(20, 21.4, 10.2, 0xF8D24A, .k),
            eyesHere, P("M17.8 23.2 L20 21.8 L22.2 23.2 L20 25.4 Z", 0xF08A24), E2(13.6, 23.6, 1.8, 1.1, 0xF59A7A, .d1) ])
        case .elephant: make(eyes: Eyes(y: 18, dx: 3.8), [
            E2(10.2, 19.4, 5.6, 6.8, 0x93A7BC, .s), E2(10.6, 19.4, 3.6, 4.8, 0xE7B7C4, .d1),
            E(20, 18.8, 8.6, 8.8, 0x93A7BC, .k), P2("M16.6 25.2 Q15.6 28 13.8 28.4 Q15.2 26.6 15.6 24.6 Z", 0xFFFBF0, .d2),
            P("M17.4 22 Q17 29.6 19.4 31.6 Q21.2 33 23.4 31.8 L22.8 30 Q21.2 30.6 21 28.6 Q21.4 24.8 22.6 22 Z", 0x93A7BC, .s) ])
        case .giraffe: make(eyes: Eyes(y: 19.6, dx: 3.8), [
            E2(10.4, 15.2, 3.6, 1.7, 0xF1BF4C, .s.rot(-25)), E(20, 20.4, 8.4, 10, 0xF1BF4C, .k),
            P("M17 12.6 Q20 11.4 21.4 13.4 Q20.6 15.6 18 15 Q16.2 14.4 17 12.6 Z", 0xB4692C, .d1), E(25.2, 15, 1.8, 1.4, 0xB4692C, .d1),
            E(20, 26.4, 6, 4.4, 0xF8DFA4), E2(18.2, 26.4, 0.7, 1, 0xB4692C, .d1),
            L2("M16 11.6 L14.8 5.8", 0xB4692C, 1.6, .o), C2(14.7, 5, 1.8, 0xB4692C, .o) ])
        case .deer: make(eyes: Eyes(y: 19.4, dx: 3.6), [
            E2(10.6, 15.6, 4, 2.1, 0xB57A48, .s.rot(-30)), E2(10.8, 15.6, 2.4, 1.1, 0xF2B2BE, .d1.rot(-30)),
            P("M11.8 18 Q11.8 11.6 20 11.6 Q28.2 11.6 28.2 18 Q28.2 24 23.6 28.6 Q21.8 30.6 20 30.6 Q18.2 30.6 16.4 28.6 Q11.8 24 11.8 18 Z", 0xB57A48, .k),
            C(20, 15, 1, 0xF3E1C8, .d2), E(20, 27, 3.8, 3, 0xF3E1C8), E(20, 25.6, 2, 1.4, 0x2A1A12),
            L2("M15.6 11.8 Q12.6 8 13.2 3.6 M13.4 7.4 L10 5.4", 0x6E4B2E, 1.6, .o) ])
        case .unicorn: make(eyes: Eyes(y: 20.2, dx: 3.8), [
            P2("M12.4 15.4 L12.6 8.6 L17 12 Z", 0xF7F2FB, .s),
            P("M12 18.4 Q12 11.6 20 11.6 Q28 11.6 28 18.4 L27.6 25 Q27 30.8 20 30.8 Q13 30.8 12.4 25 Z", 0xF7F2FB, .k),
            P("M14 12.8 Q18 9.4 23 11.6 Q19.8 12.4 18.6 16 Q16.8 13.8 14 15.6 Z", 0xB07CDB), P("M23 11.6 Q26.4 12.2 28 15.4 Q25.4 14 23.2 14.6 Z", 0xF59ABF, .d1),
            E(20, 26.6, 6, 4, 0xE9D3F2), E2(18.2, 26.6, 0.6, 0.9, 0x9A6AB8, .d1),
            P("M18.6 11.8 L20 2.6 L21.4 11.8 Z", 0xEBBE4E, .o), L("M18.6 11.8 L20 2.6 L21.4 11.8", 0xC99A2E, 0.6, .o1),
            L("M19 9 L21 8.2 M19.4 6.4 L20.8 5.8", 0xC99A2E, 0.6, .over2) ])
        case .duck: make(eyes: Eyes(y: 18.4, dx: 4, light: true), darkEyes: true, [
            C(20, 20.4, 10, 0x2F8060, .k), E(20, 13.8, 4, 1.6, 0x3E9A75, .d2),
            P("M10.6 27.4 Q20 32 29.4 27.4 L30.2 29.6 Q20 35 9.8 29.6 Z", 0xFFFFFF, .s),
            eyesHere, P("M11.8 23.6 Q20 20.4 28.2 23.6 Q30 27.6 25.2 28.6 Q20 29.4 14.8 28.6 Q10 27.6 11.8 23.6 Z", 0xF4C430),
            L("M17.4 24.4 L18.4 24.4 M21.6 24.4 L22.6 24.4", 0xB08A1A, 0.8, .d1) ])
        case .sloth: make(eyes: Eyes(y: 20.8, dx: 4.4, light: true, size: 1.05), [
            E(20, 21, 10.4, 9.8, 0xA88A6C, .k), P("M15.6 12 Q17.6 9.6 20 11.2 Q22.4 9.6 24.4 12 Z", 0xA88A6C, .s1),
            E(20, 22, 8.4, 7.8, 0xEEDDC3), E2(15.2, 21.4, 4.4, 2.6, 0x4E3A2C, .plain.rot(-22)),
            eyesHere, E(20, 24.8, 2.1, 1.5, 0x2A1E1A), L("M18 27.2 Q20 28.6 22 27.2", 0x2A1E1A, 0.9, .d1) ])
        case .hamster: make(eyes: Eyes(y: 19.6, dx: 4.4), [
            C2(12.6, 12.4, 3, 0xE8A85C, .s), C2(12.6, 12.4, 1.6, 0xF4AFC0, .d1),
            E(20, 21.4, 10.6, 9.4, 0xE8A85C, .k), P("M20 13.6 Q22.2 13.6 22 17.6 Q21.2 20.2 20 20.2 Q18.8 20.2 18 17.6 Q17.8 13.6 20 13.6 Z", 0xFFF4E4, .d1),
            E2(14, 25, 5, 4.2, 0xFFF4E4), C(20, 23.4, 1.1, 0xE77F98) ])
        case .redPanda: make(eyes: Eyes(y: 19.2, dx: 4), [
            P2("M10.2 16 Q9.6 7.6 12.4 7.2 Q16.6 8 18 12 Z", 0xC4542C, .s), P2("M11.6 13.6 Q11.4 9.2 12.8 9 Q15.2 9.6 15.8 11.8 Z", 0xFFF6EE, .d1),
            E(20, 21, 10.4, 9.4, 0xC4542C, .k), E2(15.4, 16.2, 1.8, 1.2, 0xFFF6EE, .d1),
            P("M12.4 22.6 Q16 20.4 20 22 Q24 20.4 27.6 22.6 Q26.8 29 20 30.4 Q13.2 29 12.4 22.6 Z", 0xFFF6EE), E(20, 24.2, 1.8, 1.3, 0x3A1E14) ])
        case .wolf: make(eyes: Eyes(y: 18.8, dx: 4), [
            P2("M10.8 15.6 L11.4 3.2 L18.6 11.2 Z", 0x7E8896, .s), P2("M12.6 7 L13 12 L16.4 10.6 Z", 0x4E5663, .d1),
            P2("M10.4 18.4 L6.2 20.6 L9 21.8 L6.6 24.6 L10.4 24.6 L9.8 27.6 L13.4 25.6 Z", 0x7E8896, .s),
            P("M9.6 17.4 Q9.6 10.8 20 10.8 Q30.4 10.8 30.4 17.4 Q30.4 22.6 26 26.8 Q22 30.8 20 30.8 Q18 30.8 14 26.8 Q9.6 22.6 9.6 17.4 Z", 0x7E8896, .k),
            P("M18.4 10.9 L21.6 10.9 L20 17.4 Z", 0x5F6773),
            P("M9.8 19.2 Q13.6 22.6 17.2 22.2 Q20 21.8 20 21.8 Q20 21.8 22.8 22.2 Q26.4 22.6 30.2 19.2 Q29.8 23.4 26 26.8 Q22 30.8 20 30.8 Q18 30.8 14 26.8 Q10.2 23.4 9.8 19.2 Z", 0xE9ECF0),
            E(20, 27.2, 1.8, 1.25, 0x262A31) ])
        case .axolotl: make(eyes: Eyes(y: 19.4, dx: 6), [
            E2(8.6, 13.4, 1.6, 4, 0xE35D8E, .s.rot(-50)), E2(6.6, 19, 1.6, 4, 0xE35D8E, .s.rot(90)), E2(8.6, 24.6, 1.6, 4, 0xE35D8E, .s.rot(50)),
            E(20, 21, 11, 8.6, 0xF6A8C2, .k), L("M16.6 24.2 Q20 26.8 23.4 24.2", 0x5A2A3A, 1, .d1), E2(12.6, 23.4, 1.6, 0.9, 0xE35D8E, .d2.alpha(0.5)) ])
        case .octopus: make(eyes: Eyes(y: 20.4, dx: 4), [
            C2(11.4, 29.4, 3, 0x9B6BD3, .s), C2(16.6, 30.8, 3, 0x9B6BD3, .s),
            P("M9.4 22 Q9.4 9.6 20 9.6 Q30.6 9.6 30.6 22 Q30.6 29 20 29 Q9.4 29 9.4 22 Z", 0x9B6BD3, .k),
            C(15, 13.6, 1.4, 0xC7A6EC, .d1), C(24.6, 12.6, 1, 0xC7A6EC, .d1), C(26.4, 15.8, 0.8, 0xC7A6EC, .d1), L("M18 24.4 Q20 26 22 24.4", 0x2D1A44, 1, .d1) ])
        case .otter: make(eyes: Eyes(y: 19.6, dx: 4.4), [
            C2(9.4, 17.6, 2.1, 0x6A4936, .s), E(20, 21.4, 11.4, 8.8, 0x7A5640, .k),
            P("M10.2 23 Q11.4 17.6 16.4 18 Q20 18.8 23.6 18 Q28.6 17.6 29.8 23 Q28.8 29.8 20 30.2 Q11.2 29.8 10.2 23 Z", 0xE9D3B4),
            E(20, 23.2, 2.8, 1.8, 0x2A1A12), L("M20 25 L20 26 M17.8 26.6 Q20 27.8 22.2 26.6", 0x2A1A12, 0.8, .d1),
            C2(15.4, 25, 0.45, 0x7A5640, .d2), C2(14.4, 26.4, 0.45, 0x7A5640, .d2), C2(16.2, 26.8, 0.45, 0x7A5640, .d2) ])
        case .seal: make(eyes: Eyes(y: 19, dx: 4.2, size: 1.15), [
            E(20, 21, 10.6, 9.8, 0x9DB0C2, .k), C(14, 13.6, 0.7, 0x7F93A7, .d2), C(25.6, 14.2, 0.6, 0x7F93A7, .d2),
            E2(18.2, 24.4, 2.8, 2.2, 0xD6E0EA), P("M18.6 22.2 L21.4 22.2 L20 23.8 Z", 0x2B2F38),
            L2("M10.4 23.4 L15 24 M10.6 25.8 L15 25.2", 0x6E7F90, 0.55, .d2) ])
        case .bee: make(eyes: Eyes(y: 20.4, dx: 4), [
            E2(9.4, 15.6, 3.8, 2.6, 0xDDEFFB, .s.rot(-35)),
            L2("M17.6 12.4 Q16.2 8.4 13.8 7", 0x2A2420, 1.1, .s), C2(13.6, 6.8, 1.5, 0x2A2420, .s),
            C(20, 21, 10.2, 0xF6C445, .k),
            P("M10.4 17.4 Q11 13.2 13.4 12.2 Q20 9.4 26.6 12.2 Q29 13.2 29.6 17.4 Q20 13.4 10.4 17.4 Z", 0x2A2420),
            E2(14.2, 24, 1.7, 1, 0xF59A7A, .d1), L("M17.8 25 Q20 26.6 22.2 25", 0x2A2420, 0.9, .d1) ])
        case .walrus: make(eyes: Eyes(y: 17.2, dx: 4.4), [
            E(20, 19.4, 10.4, 9.4, 0xC08A70, .k), L2("M14.4 13.2 Q16 12.4 17.6 13", 0x9C6A54, 0.6, .d2),
            P2("M16.4 25.4 L18.6 25.6 L18 32.6 Q16.8 32.4 16.4 25.4 Z", 0xFFF6E6, .s),
            E2(16.9, 23.6, 4, 3.1, 0xE8C2A8), C2(15.4, 23, 0.4, 0x8A5A46, .d2), C2(14, 24.2, 0.4, 0x8A5A46, .d2), C2(16, 24.8, 0.4, 0x8A5A46, .d2),
            E(20, 21, 2, 1.3, 0x3A2620) ])
        case .turtle: make(eyes: Eyes(y: 24, dx: 3.6), weight: 0.9, [
            P("M5.4 25.6 Q5.4 7.4 20 7.4 Q34.6 7.4 34.6 25.6 Z", 0x9A6B3C, .s),
            P("M16.4 10.8 L23.6 10.8 L25.8 15.6 L23.6 20.4 L16.4 20.4 L14.2 15.6 Z", 0xB8844E, .d1), P2("M8.4 20.6 L11.4 13.2 L13 16.4 L11.6 22 Z", 0xB8844E, .d1),
            L("M6 24.8 Q20 22.4 34 24.8", 0x7A5230, 1.6),
            E(20, 25.2, 8.6, 7.6, 0x93C46A, .k), E2(14.6, 27.4, 1.5, 0.9, 0xF08AA0, .d2.alpha(0.5)),
            L("M17.8 28 Q20 29.4 22.2 28", 0x3F6B2A, 0.9, .d1) ])
        case .shark: make(eyes: Eyes(y: 19, dx: 5.6), [
            P("M17.4 10.6 L21.6 3.4 Q23.6 7.4 23.6 10.8 Z", 0x5689B5, .s),
            P("M9 22 Q9 9.4 20 9.4 Q31 9.4 31 22 Q31 31 20 31 Q9 31 9 22 Z", 0x5689B5, .k),
            P("M10.4 24 Q20 20.6 29.6 24 Q28.4 30.6 20 31 Q11.6 30.6 10.4 24 Z", 0xF2F5F8),
            P("M13.6 24.6 Q20 29.6 26.4 24.6 Q20 26.4 13.6 24.6 Z", 0x2B2F3A),
            P("M15 25.2 L16 26.4 L17 25.6 L18 26.8 L19 25.8 L20 27 L21 25.8 L22 26.8 L23 25.6 L24 26.4 L25 25.2 Z", 0xFFFFFF, .d1),
            L2("M11 18.6 Q11.8 19.8 11 21 M12.4 18.4 Q13.2 19.6 12.4 20.8", 0x3F6E96, 0.6, .d2) ])
        case .dragon: make(eyes: nil, glasses: Eyes(y: 19.4, dx: 4.2), ownEyes: 2.2, [
            P2("M10.4 17 L5.6 13.6 L7.8 18.8 L5.8 21.2 L10.6 20.6 Z", 0x2C8F7B, .s),
            P("M10 19 Q10 10.8 20 10.8 Q30 10.8 30 19 L29.4 23.4 Q28.6 30.6 20 30.6 Q11.4 30.6 10.6 23.4 Z", 0x3BAE92, .k),
            C(20, 14.4, 1, 0x2C8F7B, .d2), C2(17.4, 13.4, 0.7, 0x2C8F7B, .d2),
            E(20, 25.8, 6.6, 4.4, 0x9ADDC6), E2(17.8, 25.2, 0.8, 0.6, 0x1E5B4E, .d1), P2("M17.4 28.2 L18 29.4 L18.6 28.2 Z", 0xFFFFFF, .d2),
            C2(15.8, 19.4, 2.2, 0xF6D04D), E2(15.8, 19.4, 0.7, 1.7, 0x160C08), C2(16.4, 18.6, 0.4, 0xFFFFFF, .d2),
            P2("M13.2 12.6 Q10.4 8.2 11.2 4.2 Q13.6 7.6 16.4 10.2 Z", 0xF1DDB0, .o) ])
        case .alpaca: make(eyes: Eyes(y: 20.4, dx: 3.6), weight: 0.92, [
            E2(14.2, 9.4, 1.8, 4.2, 0xE2C39A, .s.rot(-14)), E2(14.2, 9.8, 0.8, 2.8, 0xC79F74, .d2.rot(-14)),
            P("M13 16 Q13 11.6 20 11.6 Q27 11.6 27 16 L26.6 26.4 Q26 31.4 20 31.4 Q14 31.4 13.4 26.4 Z", 0xE2C39A, .k),
            C(20, 11.4, 3.8, 0xF6EBD8, .s), C2(16.8, 12.6, 3, 0xF6EBD8, .s), C(20, 14.6, 2.8, 0xF6EBD8),
            E(20, 27, 4.6, 3.6, 0xF6EBD8), L("M18.6 26.2 Q20 27.2 21.4 26.2 M20 27.2 L20 28.4", 0x5A4434, 0.9) ])
        case .beaver: make(eyes: Eyes(y: 18.8, dx: 4.2), [
            C2(12, 13, 2.4, 0x7E5434, .s), E(20, 21, 10.4, 9.6, 0x9A6A42, .k), E(20, 24.8, 6, 4.2, 0xD9B48C),
            E(20, 22.8, 2.2, 1.4, 0x2A1A12), P("M18.4 26.2 L21.6 26.2 L21.6 29.4 Q20 29.8 18.4 29.4 Z", 0xFFFFFF), L("M20 26.4 L20 29.4", 0xC9C2B8, 0.5, .d2) ])
        case .parrot: make(eyes: Eyes(y: 19.6, dx: 4.4), [
            P("M17 11 Q18 6.4 21.6 6.2 Q20 8.4 22.6 9.6 Q20.6 9.8 21 11 Z", 0x2F7FD0, .s), C(20, 20.4, 10, 0x2F7FD0, .k),
            P("M10.8 24.4 Q20 33.6 29.2 24.4 Q26 28.4 20 28.6 Q14 28.4 10.8 24.4 Z", 0xF5C43A), E2(15.6, 20, 3.4, 3.8, 0xF4F4F4),
            L2("M13.4 21.6 L15 21.4 M13.6 22.8 L15.2 22.6", 0x26242A, 0.5, .d2),
            eyesHere, P("M17.4 21.4 Q20 19.6 22.6 21.4 Q23.4 26.2 20.2 28 Q20.6 25.2 18.8 24.2 Q17.4 23.4 17.4 21.4 Z", 0x2A2A30) ])
        case .bat: make(eyes: Eyes(y: 20, dx: 3.8, light: true), darkEyes: true, [
            P2("M12 17.4 L3.8 5.2 Q10.6 5 17.8 11.8 Z", 0x4B3F63, .s), P2("M11.6 13.8 L7.2 7.6 Q11.4 7.8 15.4 11.8 Z", 0xC98BA6, .d1),
            E(20, 21.2, 10, 9.4, 0x4B3F63, .k), E(20, 23.4, 6.8, 5.8, 0x6E5E8A),
            P("M18.4 22.6 Q20 21.6 21.6 22.6 L20 24.4 Z", 0x2A2236), L("M17.4 25.8 Q20 27.2 22.6 25.8", 0x2A2236, 0.8, .d1),
            P2("M17.6 26.2 L18.6 29 L19.6 26.6 Z", 0xFFFFFF) ])
        case .capybara: make(eyes: Eyes(y: 17.2, dx: 5, size: 0.9), [
            C2(12.6, 11.8, 2.3, 0x8A5E3A, .s), C2(12.6, 11.8, 1.1, 0x5E3C24, .d1),
            P("M11.2 17 Q11.2 10.8 20 10.8 Q28.8 10.8 28.8 17 L28.8 25.4 Q28.8 31.2 20 31.2 Q11.2 31.2 11.2 25.4 Z", 0xA8784C, .k),
            P("M13.6 22.8 Q13.6 19.8 20 19.8 Q26.4 19.8 26.4 22.8 L26.4 26.8 Q26.4 30.6 20 30.6 Q13.6 30.6 13.6 26.8 Z", 0x7A5034),
            E2(17.6, 22.8, 1, 0.7, 0x2A1A12, .d1), L("M17.6 27.2 Q20 28.4 22.4 27.2", 0x2A1A12, 0.8, .d1) ])
        case .skunk: make(eyes: Eyes(y: 20.4, dx: 4.4, light: true), darkEyes: true, [
            C2(12.2, 13.4, 2.8, 0x2B2A33, .s), C2(12.2, 13.4, 1.4, 0xF29BB0, .d1),
            E(20, 21.4, 10.2, 9.4, 0x2B2A33, .k),
            P("M18 22 Q17.6 13.4 18.4 8.6 Q20 5.8 21.6 8.6 Q22.4 13.4 22 22 Q20 23 18 22 Z", 0xF5F3F0, .s),
            E(20, 25.6, 4.2, 3, 0x45434F), E(20, 24.4, 1.8, 1.3, 0xF29BB0),
            L("M18.4 26.8 Q20 27.8 21.6 26.8", 0xF5F3F0, 0.8, .d1) ])
        case .zebra: make(eyes: Eyes(y: 19.8, dx: 3.8), [
            P2("M12.6 15.4 L12.4 8 L17.2 12 Z", 0xF7F7F4, .s), P2("M13.4 13 L13.4 10 L15.6 11.8 Z", 0x26262B, .d1),
            P("M17 12 Q18 6.2 20 5.8 Q22 6.2 23 12 Z", 0x26262B, .s),
            P("M12 18.4 Q12 11.6 20 11.6 Q28 11.6 28 18.4 L27.6 25 Q27 30.8 20 30.8 Q13 30.8 12.4 25 Z", 0xF7F7F4, .k),
            P("M17.8 11.8 L20 16 L22.2 11.8 Z", 0x26262B), P2("M12.2 15.6 Q15.4 15 17 17.2 Q14.6 17 12.1 18.2 Z", 0x26262B),
            P2("M12.4 21.4 Q15 21 16 22.6 Q14.2 22.6 12.5 23.8 Z", 0x26262B, .d1),
            E(20, 26.6, 6, 4.2, 0x3A3A40), E2(18.2, 26.4, 0.7, 1, 0x9A9AA2, .d1) ])
        case .hippo: make(eyes: Eyes(y: 13.6, dx: 4.2), hatBox: HatBox(x0: 12.8, x1: 27.2, brim: 12), [
            C2(12.6, 10.6, 2.2, 0x8A7DA0, .s), C2(12.6, 10.6, 1, 0xE7B7C4, .d2), C2(15.8, 13.4, 3, 0x9B8FB0, .s),
            E(20, 17.6, 8.6, 7, 0x9B8FB0, .sh),
            P("M8.4 24.4 Q8.4 18.4 14 18.4 L26 18.4 Q31.6 18.4 31.6 24.4 Q31.6 31.6 20 31.6 Q8.4 31.6 8.4 24.4 Z", 0xB4A9C8, .k),
            E2(15.6, 21.8, 1.1, 1.5, 0x6E6286), L("M12.4 27 Q20 30 27.6 27", 0x6E6286, 0.9, .d1),
            P2("M13.8 27.4 L15.6 27.9 L15.2 29.6 Z", 0xFFFFFF, .d2), E2(11.6, 24.2, 1.6, 1, 0xF08AA0, .d2.alpha(0.5)) ])
        case .flamingo: make(eyes: Eyes(y: 18, dx: 4.4), [
            P("M19 10.8 Q18.4 7 20.8 6.4 Q20.2 8.6 22.4 8.8 Q21 9.8 21.2 10.8 Z", 0xF59AB4, .s), C(20, 19.8, 9.6, 0xF59AB4, .k),
            E2(13.4, 22.4, 1.8, 1.1, 0xF27198, .d2),
            P("M17.6 20.4 Q20 18.8 22.4 20.4 L22 26 Q21.6 29.6 20 30.4 Q18.4 29.6 18 26 Z", 0xF7F2EE),
            P("M18.1 25 L21.9 25 Q21.6 29.6 20 30.4 Q18.4 29.6 18.1 25 Z", 0x26222A) ])
        case .toucan: make(eyes: Eyes(y: 17.6, dx: 5), [
            C(20, 19.6, 9.8, 0x24242A, .k), P("M13.2 21.8 Q20 31 26.8 21.8 Q24 23.4 20 23.4 Q16 23.4 13.2 21.8 Z", 0xF7F4EA),
            C2(15, 17.6, 2.7, 0x7FD3C0),
            eyesHere, P("M16 20.6 Q20 17.6 24 20.6 Q25.6 27.4 20 33.2 Q14.4 27.4 16 20.6 Z", 0xF59B2A),
            P("M18.2 30.4 Q20 31.8 21.8 30.4 Q21 32.4 20 33.2 Q19 32.4 18.2 30.4 Z", 0x26222A, .d1), L("M20 19.4 L20 27", 0xD97F14, 0.6, .d2) ])
        case .ram: make(eyes: Eyes(y: 20.4, dx: 3.8), [
            P2("M15.4 12.2 Q9.6 6.6 5.4 11.4 Q2.4 15.6 5 20.2 Q7.6 24 11.4 22.6 Q14 21.2 13 18.4 Q12 16.2 9.6 17 Q8.2 17.8 9 19.4 Q7 18.6 7.4 16 Q8.4 12.6 12 13.6 Q13.8 14.4 14.2 15.8 Z", 0xB58E5C, .s),
            L2("M7 12.4 L8.6 14.6 M4.8 16.4 L7.4 16.8 M6 20.6 L8.6 19.4", 0x8E6C40, 0.6, .d1),
            P("M13.2 16.4 Q13.2 12.8 20 12.8 Q26.8 12.8 26.8 16.4 L26 26 Q25.2 31.2 20 31.2 Q14.8 31.2 14 26 Z", 0xD9C2A0, .k),
            C(20, 12.6, 4.6, 0xF2EADA, .s), C2(16, 13.8, 3.2, 0xF2EADA, .s), C(20, 15.4, 3, 0xF2EADA),
            E(20, 27, 4.2, 3.2, 0xE9DCC4), L("M18.4 26.4 Q20 27.4 21.6 26.4 M20 27.4 L20 28.6", 0x6B5440, 0.9) ])
        case .rhino: make(eyes: Eyes(y: 18.6, dx: 5), [
            E2(12.4, 12.4, 1.8, 3.4, 0x9C958C, .s.rot(-25)), E2(12.4, 12.6, 0.8, 2, 0xD4B2AE, .d2.rot(-25)),
            P("M11 18 Q11 11.4 20 11.4 Q29 11.4 29 18 L28.6 25.6 Q27.6 31 20 31 Q12.4 31 11.4 25.6 Z", 0x9C958C, .k),
            P("M17.6 24.4 Q19.2 17 21.8 14.4 Q21.4 20 22.6 24.4 Z", 0xE9DFCF),
            E2(17.6, 27.4, 0.8, 0.6, 0x5A5552, .d1), L("M16.6 29 Q20 30 23.4 29", 0x5A5552, 0.8, .d2) ])
        }
    }

    // MARK: Props

    /// What an animal wears, placed from its head's measures on its own grid.
    private struct Props {
        let pen: GridPen
        let figure: Figure
        let face: AnimalFace
        let colors: FaceColors
        let detail: FaceArt.Detail

        private static let mic = SRGB(hex: 0x26262B)

        private var hat: SRGB { colors.clothes[face.propColor] }
        /// A detail on a prop: dark on a light one, light on a dark one.
        private var trim: SRGB { hat.luminance > 0.45 ? FacePalette.trim : FacePalette.white }
        private var features: Bool { detail >= .features }
        private var full: Bool { detail == .full }

        func draw() {
            let a = figure.anchor
            if face.prop.isHat {
                // Hats are drawn for a head 19 wide whose top is at (20, 10), then put on this head at its width there.
                let fit = AnimalArt.hatFit(figure, face.prop)
                pen.ctx.saveGState()
                pen.ctx.translateBy(x: fit.x, y: fit.top)
                pen.ctx.scaleBy(x: fit.k, y: fit.k)
                pen.ctx.translateBy(x: -20, y: -10)
                if let hat = HatArt.Hat(face.prop) { HatArt.draw(hat, color: self.hat, gem: colors.gem(on: face.background), detail: detail, pen: pen) }
                pen.ctx.restoreGState()
                return
            }
            let k = a.k, x = a.x, y = a.eyeY, dx = a.eyeDX
            let lens = max(1.5, min(dx * 0.72, 3.1))
            switch face.prop {
            case .headphones, .headset:
                let level = max(y, a.top + 0.42 * (a.bottom - a.top)), left = a.x0 + 0.2, right = a.x1 - 0.2
                let band = CGMutablePath()
                band.move(to: CGPoint(x: left + 0.4, y: level - 1.6))
                band.addCurve(to: CGPoint(x: right - 0.4, y: level - 1.6), control1: CGPoint(x: left + 0.4, y: a.top - 4.2 * k),
                              control2: CGPoint(x: right - 0.4, y: a.top - 4.2 * k))
                pen.stroke(band, hat, max(1.8 * k, pen.minimum * 1.2))
                for side in [left, right] { pen.rect(side - 2 * k, level - 3.2 * k, 4 * k, 6.6 * k, 1.6 * k, hat) }
                if face.prop == .headset {
                    let mouth = CGPoint(x: a.hx - 3.4 * k, y: y + 0.62 * (a.chin - y))
                    let boom = CGMutablePath()
                    boom.move(to: CGPoint(x: left, y: level + 2.4 * k))
                    boom.addQuadCurve(to: mouth, control: CGPoint(x: left + 1, y: mouth.y + 0.6))
                    pen.stroke(boom, Self.mic, max(0.9 * k, pen.minimum))
                    pen.circle(mouth.x, mouth.y, 1.1 * k, Self.mic)
                }
            case .glasses:
                guard features else { return }
                let frame = CGMutablePath()
                for center in [x - dx, x + dx] { frame.addEllipse(in: CGRect(x: center - lens, y: y - lens, width: lens * 2, height: lens * 2)) }
                frame.move(to: CGPoint(x: x - dx + lens, y: y - 0.4))
                frame.addQuadCurve(to: CGPoint(x: x + dx - lens, y: y - 0.4), control: CGPoint(x: x, y: y - 1.2))
                pen.stroke(frame, figure.darkEyes ? FacePalette.inkLight : FacePalette.inkDark, max(1.1, pen.minimum))
            case .shades:
                let shades = CGMutablePath()
                for center in [x - dx, x + dx] {
                    let w = lens + 0.6
                    shades.move(to: CGPoint(x: center - w, y: y - 1.6))
                    shades.addLine(to: CGPoint(x: center + w, y: y - 1.6))
                    shades.addLine(to: CGPoint(x: center + w, y: y + 0.4))
                    shades.addQuadCurve(to: CGPoint(x: center - w, y: y + 0.4), control: CGPoint(x: center, y: y + lens + 1.8))
                    shades.closeSubpath()
                }
                pen.fill(shades, FacePalette.lens)
                // A light rim on dark fur, half the thinnest stroke wide, so the shades still read as dark.
                if figure.darkEyes { pen.hairline(shades, FacePalette.inkLight, pen.minimum / 2, alpha: 0.7) }
                pen.rect(x - dx + lens, y - 1.5, max(0.4, 2 * (dx - lens)), 1.1, 0, FacePalette.lens)
                if full { pen.stroke(GridPen.line(x - dx - lens + 0.6, y - 0.6, x - dx, y - 0.6), FacePalette.white, 0.7, alpha: 0.5) }
            case .monocle:
                guard features else { return }
                let glass = CGPath(ellipseIn: CGRect(x: x + dx - lens - 0.2, y: y - lens - 0.2, width: (lens + 0.2) * 2, height: (lens + 0.2) * 2), transform: nil)
                pen.fill(glass, FacePalette.white, alpha: 0.18)
                pen.stroke(glass, FacePalette.gold, max(1.1, pen.minimum))
                if full {
                    let chain = CGMutablePath()
                    chain.move(to: CGPoint(x: x + dx + lens * 0.7, y: y + lens * 0.7))
                    chain.addQuadCurve(to: CGPoint(x: x + dx + lens, y: a.chin), control: CGPoint(x: x + dx + lens + 1.6, y: y + 4))
                    pen.stroke(chain, FacePalette.gold, 0.6)
                }
            case .bowTie:
                let level = a.chin - 0.8 * k, w = 4.2 * k, h = 2.2 * k
                let bow = CGMutablePath()
                for side in [-w, w] {
                    bow.move(to: CGPoint(x: a.hx, y: level))
                    bow.addLine(to: CGPoint(x: a.hx + side, y: level - h))
                    bow.addLine(to: CGPoint(x: a.hx + side, y: level + h))
                    bow.closeSubpath()
                }
                pen.fill(bow, hat)
                pen.circle(a.hx, level, 1.2 * k, hat)
                if features { pen.circle(a.hx, level, 0.55 * k, trim) }
            case .scarf:
                let level = a.chin - 3 * k, left = a.hx - 0.42 * a.jaw, right = a.hx + 0.42 * a.jaw
                let wrap = CGMutablePath()
                wrap.move(to: CGPoint(x: left, y: level))
                wrap.addQuadCurve(to: CGPoint(x: right, y: level), control: CGPoint(x: a.hx, y: level + 3.2 * k))
                wrap.addLine(to: CGPoint(x: right + 0.4, y: level + 2.6 * k))
                wrap.addQuadCurve(to: CGPoint(x: left - 0.4, y: level + 2.6 * k), control: CGPoint(x: a.hx, y: level + 6.4 * k))
                wrap.closeSubpath()
                wrap.move(to: CGPoint(x: right - 4.6 * k, y: level + 3 * k))
                wrap.addLine(to: CGPoint(x: right - 1.4 * k, y: level + 2.4 * k))
                wrap.addLine(to: CGPoint(x: right - 0.6 * k, y: level + 8 * k))
                wrap.addLine(to: CGPoint(x: right - 3.6 * k, y: level + 8.2 * k))
                wrap.closeSubpath()
                pen.fill(wrap, hat)
                if full {
                    let knit = CGMutablePath()
                    knit.move(to: CGPoint(x: left + 2, y: level + 1.6 * k))
                    knit.addQuadCurve(to: CGPoint(x: right - 2, y: level + 1.6 * k), control: CGPoint(x: a.hx, y: level + 4.6 * k))
                    pen.stroke(knit, trim, 0.7, alpha: 0.6)
                }
            case .flower:
                // Tucked at the head's top corner, its petals the color that stands out most on the fur and the tile.
                let center = CGPoint(x: a.x1 - 2.6 * k, y: a.top + 2.8 * k)
                let tile = colors.backgrounds[face.background]
                let petals = FacePalette.petals.max { min($0.contrast(with: face.animal.main), $0.contrast(with: tile))
                    < min($1.contrast(with: face.animal.main), $1.contrast(with: tile)) } ?? FacePalette.white
                for petal in 0..<5 {
                    let angle = -CGFloat.pi / 2 + CGFloat(petal) * 2 * .pi / 5
                    pen.circle(center.x + 2.1 * k * cos(angle), center.y + 2.1 * k * sin(angle), 1.9 * k, petals)
                }
                pen.circle(center.x, center.y, 1.3 * k, petals == FacePalette.petals[1] ? FacePalette.pistilDark : FacePalette.pistil)
            case .helmet:
                // A glass bubble around the head, faintly tinted so the face reads through it, a rim, a shine and a collar.
                let middle = CGPoint(x: a.hx, y: (a.top + a.chin) / 2)
                let r = max(a.width, a.chin - a.top) / 2 + 1.8
                let glass = CGPath(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2), transform: nil)
                pen.fill(glass, FacePalette.white, alpha: 0.14)
                pen.stroke(glass, FacePalette.helmet, 1.2)
                if features {
                    let shine = CGMutablePath()
                    shine.addArc(center: middle, radius: r - 1.6, startAngle: .pi * 1.1, endAngle: .pi * 1.4, clockwise: false)
                    pen.stroke(shine, FacePalette.white, 0.9, alpha: 0.85)
                }
                pen.rect(middle.x - r * 0.62, middle.y + r - 1.8, r * 1.24, 3.4, 1.6, FacePalette.helmet)
                if full { pen.hairline(GridPen.line(middle.x - r * 0.5, middle.y + r - 0.1, middle.x + r * 0.5, middle.y + r - 0.1), FacePalette.trim, 0.5, alpha: 0.4) }
            case .antennae:
                // A band over the head's top and two springy stalks ending in glowing balls.
                let rise = a.top + 2.8 * k
                if let (l, r) = figure.span(at: rise) {
                    let band = CGMutablePath()
                    band.move(to: CGPoint(x: l + 0.2, y: rise))
                    band.addQuadCurve(to: CGPoint(x: r - 0.2, y: rise), control: CGPoint(x: a.hx, y: a.top - 2.4 * k))
                    pen.stroke(band, hat, 1.1 * k)
                }
                for side: CGFloat in [-1, 1] {
                    let foot = CGPoint(x: a.hx + side * 3.4 * k, y: a.top + 0.4 * k)
                    let tip = CGPoint(x: a.hx + side * 6.2 * k, y: a.top - 6 * k)
                    let stalk = CGMutablePath()
                    stalk.move(to: foot)
                    stalk.addQuadCurve(to: tip, control: CGPoint(x: foot.x - side * 0.6 * k, y: a.top - 4.4 * k))
                    pen.stroke(stalk, hat, 0.9 * k)
                    if features { pen.circle(tip.x, tip.y, 2.5 * k, FacePalette.alien, alpha: 0.3) }
                    pen.circle(tip.x, tip.y, 1.6 * k, FacePalette.alien)
                }
            case .cursor:
                // A pointer clicking the face at its cheek's edge, below the eye and beside the mouth, its body outside.
                let level = y + 0.45 * (a.chin - y)
                let edge = (figure.span(at: level)?.1 ?? a.x1) - 0.8
                let s = 0.85 * k
                let arrow = CGMutablePath()
                arrow.addLines(between: [(0, 0), (0, 8.6), (2.2, 6.6), (3.7, 9.8), (5.1, 9.2), (3.6, 6), (6.4, 6)]
                    .map { CGPoint(x: edge + $0.0 * s, y: level + $0.1 * s) })
                arrow.closeSubpath()
                pen.stroke(arrow, FacePalette.white, 1.4 * s)
                pen.fill(arrow, FacePalette.inkDark)
            case .neonShades:
                // One dark shield over both eyes, a neon rim and glow, a sunset's stripes on each lens.
                let w = dx + lens + 1.2, top = y - 1.9, bottom = y + lens * 0.9 + 0.6
                let shield = CGMutablePath()
                shield.move(to: CGPoint(x: x - w, y: top))
                shield.addLine(to: CGPoint(x: x + w, y: top))
                shield.addQuadCurve(to: CGPoint(x: x + dx, y: bottom), control: CGPoint(x: x + w, y: bottom))
                shield.addQuadCurve(to: CGPoint(x: x, y: y + 0.4), control: CGPoint(x: x + 1.2, y: bottom))
                shield.addQuadCurve(to: CGPoint(x: x - dx, y: bottom), control: CGPoint(x: x - 1.2, y: bottom))
                shield.addQuadCurve(to: CGPoint(x: x - w, y: top), control: CGPoint(x: x - w, y: bottom))
                shield.closeSubpath()
                if features { pen.stroke(shield, FacePalette.neonPink, 1.8, alpha: 0.3) }
                pen.fill(shield, FacePalette.lens)
                pen.stroke(shield, FacePalette.neonPink, 0.7)
                if features {
                    for (offset, color) in [(0.2, FacePalette.neonPink), (1.1, FacePalette.neonCyan)] as [(CGFloat, SRGB)] {
                        let stripes = CGMutablePath()
                        stripes.addPath(GridPen.line(x - w + 1.4, y + offset, x - 1.6, y + offset))
                        stripes.addPath(GridPen.line(x + 1.6, y + offset, x + w - 1.4, y + offset))
                        pen.hairline(stripes, color, 0.5, alpha: 0.9)
                    }
                }
            case .visor:
                // A glowing bar across the eyes, as wide as the head there, or the eyes when they stick out above it.
                let half = max(1.7, y - figure.eyeTop + 0.5)
                let span = a.top < y ? figure.span(at: y).map { ($0.0 - 0.5, $0.1 + 0.5) } : nil
                let (left, right) = span ?? (x - dx - lens - 1.2, x + dx + lens + 1.2)
                let bar = CGPath(roundedRect: CGRect(x: left, y: y - half, width: right - left, height: half * 2),
                                 cornerWidth: half, cornerHeight: half, transform: nil)
                if features { pen.stroke(bar, FacePalette.neonCyan, 1.8, alpha: 0.3) }
                pen.fill(bar, FacePalette.neonCyan, alpha: 0.8)
                if features { pen.rect(left + half * 0.7, y - half + 0.55, right - left - half * 1.4, 0.6, 0.3, FacePalette.white) }
                if full { pen.hairline(GridPen.line(left + half * 0.7, y + half - 0.8, right - half * 0.7, y + half - 0.8), FacePalette.neonPink, 0.5) }
            case .sweatband:
                // A neon band around the forehead, curved with it, a stripe through it.
                let (mid, half, ends) = AnimalArt.band(figure)
                guard let (l, r) = ends else { return }
                let left = l - 0.3, right = r + 0.3, middle = (l + r) / 2, bow = 0.9 * k
                let band = CGMutablePath()
                band.move(to: CGPoint(x: left, y: mid - half + 0.3))
                band.addQuadCurve(to: CGPoint(x: right, y: mid - half + 0.3), control: CGPoint(x: middle, y: mid - half - bow))
                band.addLine(to: CGPoint(x: right, y: mid + half + 0.3))
                band.addQuadCurve(to: CGPoint(x: left, y: mid + half + 0.3), control: CGPoint(x: middle, y: mid + half - bow))
                band.closeSubpath()
                if features { pen.stroke(band, FacePalette.neonPink, 1.6, alpha: 0.3) }
                pen.fill(band, FacePalette.neonPink)
                if features {
                    let stripe = CGMutablePath()
                    stripe.move(to: CGPoint(x: left + 0.2, y: mid + 0.3))
                    stripe.addQuadCurve(to: CGPoint(x: right - 0.2, y: mid + 0.3), control: CGPoint(x: middle, y: mid - bow + 0.1))
                    pen.stroke(stripe, FacePalette.neonCyan, 0.7 * k)
                }
            default:
                break
            }
        }
    }
}
