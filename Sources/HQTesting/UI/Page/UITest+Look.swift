import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    /// Settings › Appearance reaches the page's sky at once: where it shows, its strength, the day's mood (T-642, T-790).
    static func look(_ model: AppModel, _ ui: Driver) async {
        let look = Look.shared
        let (sky, strength) = (look.sky, look.skyStrength)
        defer { look.sky = sky; look.skyStrength = strength }
        func shown() -> [SkyLayerView.Sky?] { ui.findAll(SkyLayerView.self).map(\.shown) }
        func says() -> String { shown().map { $0.map { "\($0.part) \($0.mood) \($0.strength) \($0.theme)" } ?? "nothing" }.joined(separator: ", ") }
        await check("the page shows the sky at its top and foot", shown().count == 2 && shown().allSatisfy { $0?.mood == model.skyMood }, says())
        look.skyStrength = 2
        await check("a stronger sky redraws the page's sky", shown().count == 2 && shown().allSatisfy { $0?.strength == 2 }, says())
        look.sky = .top
        await check("Top shows the sky at the top only", shown().count == 1 && shown().first??.part == .top, says())
        look.sky = .none
        await check("None shows no sky", shown().isEmpty, says())

        /// One pixel of the window as the window server draws it, at a point from its top left.
        func pixel(_ image: CGImage, x: CGFloat, y: CGFloat) -> [Int] {
            let scale = CGFloat(image.width) / ui.window.frame.width
            guard let crop = image.cropping(to: CGRect(x: Int(x * scale), y: Int(y * scale), width: 1, height: 1)),
                  let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
            return (0..<3).map { Int(data[$0]) }
        }

        // At rest the toolbar draws nothing of its own: just above and below its foot, the same sky (T-800).
        look.sky = .topAndBottom
        await Driver.holdStill(0.5, drawn: true)
        let foot = ui.window.frame.height - ui.window.contentLayoutRect.maxY
        let footName = "at rest the toolbar's foot shows no edge over the sky"
        let image = Snapshot.screenHidden ? nil : await Snapshot.grab(ui.window)
        if UITest.skipHidden(footName) {
            // Nothing to judge.
        } else if let image {
            let above = pixel(image, x: 4, y: foot - 4), below = pixel(image, x: 4, y: foot + 4)
            await check(footName, above.count == 3 && below.count == 3 && zip(above, below).allSatisfy { abs($0 - $1) <= 4 }, "above \(above), below \(below)")
        } else {
            fail("the window captures for the toolbar's foot", "no capture: \(Snapshot.whyNoCapture(ui.window))")
        }

        // AppKit cards (the task list's) follow the switches without a reload.
        let (frosted, lit) = (look.frosted, look.litCards)
        defer { look.frosted = frosted; look.litCards = lit }
        look.frosted = true
        let cardsView = CardsView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        ui.window.contentView?.addSubview(cardsView, positioned: .below, relativeTo: nil)
        defer { cardsView.removeFromSuperview() }
        cardsView.show([CardShape(rect: CGRect(x: 20, y: 20, width: 300, height: 80), radius: Radius.card)])
        func cards() -> [(alpha: CGFloat, rim: Bool)] { cardsView.raised }
        func tells() -> String { cards().map { "\(String(format: "%.2f", $0.alpha))\($0.rim ? " rim" : "")" }.joined(separator: ", ") }
        await check("AppKit cards are frosted and lit", !cards().isEmpty && cards().allSatisfy { $0.alpha < 1 && $0.rim }, tells())
        look.frosted = false
        look.litCards = false
        await check("switched off, they are solid and unlit at once", !cards().isEmpty && cards().allSatisfy { $0.alpha == 1 && !$0.rim }, tells())
        cardsView.show([CardShape(rect: CGRect(x: 20, y: 20, width: 300, height: 40), radius: Radius.card, kind: .flat),
                        CardShape(rect: CGRect(x: 20, y: 80, width: 300, height: 40), radius: Radius.card, kind: .tray)])
        await check("a done card and a tray show the page through them, never the sky (T-1085)",
                    cardsView.shapes.count == 2 && cardsView.seeThrough.isEmpty, cardsView.seeThrough.joined(separator: ", "))
        // A theme reaches the sky and the AppKit cards at once, and goes back (T-1036).
        let slate = cardsView.fills
        let slateFaces = await facesShown(model, ui)
        look.theme = .synthwave
        await check("Synthwave redraws the sky and the AppKit cards in its colors",
                    shown().allSatisfy { $0?.theme == .synthwave } && !slate.isEmpty && cardsView.fills != slate, says())
        await accentFollows(ui, theme: .synthwave)
        await facesFollow(model, ui, theme: .synthwave, from: slateFaces)
        // Its texture runs through both lights, and a switch redraws them at once.
        func textures() -> [Look.Texture?] { ui.findAll(SkyLayerView.self).map { $0.textureShown?.kind } }
        let tells = { textures().map { $0.map(\.rawValue) ?? "nothing" }.joined(separator: ", ") }
        await check("Synthwave's scanlines, its default, run through both lights", textures().count == 2 && textures().allSatisfy { $0 == .scanlines }, tells())
        look.texture = .grain
        await check("Film grain redraws both lights", textures().count == 2 && textures().allSatisfy { $0 == .grain }, tells())
        await grainShows(ui)
        look.texture = .none
        await check("None leaves both lights plain", textures().count == 2 && textures().allSatisfy { $0 == Look.Texture.none }, tells())
        look.texture = .scanlines
        look.theme = .slate
        await check("Slate back draws them as before, with no texture",
                    shown().allSatisfy { $0?.theme == .slate } && cardsView.fills == slate && textures().allSatisfy { $0 == Look.Texture.none }, says())
        await accentFollows(ui, theme: .slate)
        await facesFollow(model, ui, theme: .slate, from: slateFaces, back: true)
        await storyTrays(model, ui)
        await cardNamesWhole(model, ui)
    }

    /// What the page's faces show, and the pixels of a menu's face for the first open session.
    private struct FacesShown {
        var layers: [(theme: Look.Theme?, drawn: [AnyObject])]
        var menu: Data?
    }

    /// The faces on screen: a hidden one (a task's slot with no session) shows nothing.
    private static func shownFaces(_ ui: Driver) -> [FaceLayer] {
        ui.findAll(FaceView.self).filter { !$0.isHiddenOrHasHiddenAncestor && $0.window != nil }.map(\.face)
    }

    private static func facesShown(_ model: AppModel, _ ui: Driver) async -> FacesShown {
        let session = model.sessions.first { $0.isRunning }
        let menu = session.map { MenuBarMenu.face($0, depth: 0) }?.tiffRepresentation
        return FacesShown(layers: shownFaces(ui).map { ($0.theme, $0.drawn) }, menu: menu)
    }

    /// A theme switch redraws every face shown in its tiles and clothes at once, menus' too (T-1243).
    private static func facesFollow(_ model: AppModel, _ ui: Driver, theme: Look.Theme, from slate: FacesShown, back: Bool = false) async {
        let name = back ? "Slate back redraws every face in Slate's colors, as before"
            : "\(theme.title) redraws every face shown, cards, rows, chips and outline cells, and menus', in its tiles and clothes"
        func follows() -> Bool {
            let faces = shownFaces(ui)
            let menu = model.sessions.first { $0.isRunning }.map { MenuBarMenu.face($0, depth: 0) }?.tiffRepresentation
            let menuFollows = back ? menu == slate.menu : menu != nil && menu != slate.menu
            return faces.count >= 4 && faces.allSatisfy { $0.theme == theme && !$0.drawn.isEmpty } && menuFollows
        }
        await check(name, follows(), "\(shownFaces(ui).map { $0.theme.map(\.rawValue) ?? "none" }) of \(slate.layers.count) faces")
        if !back {
            let before = slate.layers.flatMap(\.drawn)
            await check("none of them still shows a Slate drawing", {
                let after = shownFaces(ui).flatMap(\.drawn)
                return !after.isEmpty && after.allSatisfy { image in !before.contains { $0 === image } }
            }())
        }
    }

    /// A theme’s accent rings a selected card, links, tints a selection and SwiftUI’s own controls; Slate’s is the Mac’s (T-1227).
    private static func accentFollows(_ ui: Driver, theme: Look.Theme) async {
        let cardsView = CardsView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        ui.window.contentView?.addSubview(cardsView, positioned: .below, relativeTo: nil)
        defer { cardsView.removeFromSuperview() }
        cardsView.show([CardShape(rect: CGRect(x: 20, y: 20, width: 300, height: 80), radius: Radius.card, ring: .selected, key: "ringed")])
        let appearance = cardsView.effectiveAppearance
        func rgb(_ color: NSColor) -> SRGB { color.srgb(in: appearance) }
        func rgb(_ color: CGColor?) -> SRGB? { color.flatMap(NSColor.init(cgColor:)).map(rgb) }
        let ring = rgb(cardsView.edge(of: "ringed"))
        let mac = rgb(.controlAccentColor), link = rgb(Ink.link.ns), tint = rgb(Ink.rowSelection.ns)
        switch ThemeSpec.of(theme).accent {
        case .tone(let tone):
            let own = SRGB(hex: tone.hex(Look.Mode(appearance)))
            await check("\(theme.title) rings a selected card, links and tints a selection in its own accent, not the Mac’s",
                        ring == own && link == own && tint == own && own != mac && Ink.tint != nil,
                        "ring \(ring.map { String($0.hex, radix: 16) } ?? "none"), link \(String(link.hex, radix: 16)), own \(String(own.hex, radix: 16)), Mac \(String(mac.hex, radix: 16))")
        default:
            await check("\(theme.title) keeps the Mac’s accent and link color, SwiftUI’s controls untinted",
                        ring == mac && tint == mac && link == rgb(.linkColor) && Ink.tint == nil,
                        "ring \(ring.map { String($0.hex, radix: 16) } ?? "none"), Mac \(String(mac.hex, radix: 16))")
        }
    }

    /// As the window server draws it, in the sky's margin left of the cards, film grain reads as grain: the luminance of
    /// its pixels strays from the bare light, at a Sky of 80%, by a σ of at least 4 levels in 255, and their mean stays within 1 (T-1213).
    private static func grainShows(_ ui: Driver) async {
        let name = "Synthwave's film grain shows as grain over the sky, the light as bright"
        let look = Look.shared
        let strength = look.skyStrength
        defer { look.texture = .grain; look.skyStrength = strength }
        // The user's strength.
        look.skyStrength = 0.8
        let top = ui.window.frame.height - ui.window.contentLayoutRect.maxY
        let strip = CGRect(x: 2, y: top + 8, width: max(1, Metric.pageMargin - 4), height: 120)
        func luma() async -> [Double]? {
            await Driver.holdStill(0.5, drawn: true)
            guard let image = await Snapshot.grab(ui.window) else { return nil }
            let scale = CGFloat(image.width) / ui.window.frame.width
            let rect = CGRect(x: strip.minX * scale, y: strip.minY * scale, width: strip.width * scale, height: strip.height * scale).integral
            guard let pixels = image.cropping(to: rect).flatMap({ Snapshot.Pixels($0, except: nil) }) else { return nil }
            return stride(from: 0, to: pixels.bytes.count, by: 4).map {
                0.2126 * Double(pixels.bytes[$0]) + 0.7152 * Double(pixels.bytes[$0 + 1]) + 0.0722 * Double(pixels.bytes[$0 + 2])
            }
        }
        let grain = Snapshot.screenHidden ? nil : await luma()
        // Nothing changed: a second capture reads the same, beside lit cards too.
        let again = Snapshot.screenHidden ? nil : await luma()
        look.texture = .none
        let plain = Snapshot.screenHidden ? nil : await luma()
        if UITest.skipHidden(name) { return }
        guard let grain, let plain, let again, grain.count == plain.count, grain.count == again.count, !grain.isEmpty else {
            return fail(name, "no capture: \(Snapshot.whyNoCapture(ui.window))")
        }
        let drift = zip(again, grain).map { $0 - $1 }.reduce(0, +) / Double(grain.count)
        measured("two captures of the sky's margin, nothing changed between them, read the same: mean within 0.5 in 255",
                 abs(drift) < 0.5, String(format: "mean %+.2f in 255", drift))
        let strays = zip(grain, plain).map { $0 - $1 }
        let mean = strays.reduce(0, +) / Double(strays.count)
        let sigma = (strays.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(strays.count)).squareRoot()
        measured(name, sigma >= 4 && abs(mean) <= 1, String(format: "σ %.2f, mean %+.2f in 255, over %d pixels", sigma, mean, strays.count))
    }

    /// A story open with a block inside it, and one folded: every tray, inside a story too, has the page's color under
    /// it, never the sky, as cards do (T-1125, T-1147).
    private static func storyTrays(_ model: AppModel, _ ui: Driver) async {
        let ids = await makeTree(model)
        guard let outline = ui.outline, let a1 = ids["A1"], let b = ids["B"], model.addSubtask(to: a1, title: "A1a") != nil,
              model.addSubtask(to: b, title: "B1") != nil else { return fail("a story with a block inside it, and one to fold") }
        model.setFold(b, .hidden)
        await endUndoGroup(model)
        let cards = outline.cardsView
        func trays() -> Int { cards.shapes.filter { $0.kind == .tray }.count }
        await check("the task list's cards and trays show the page through them, never the sky (T-1125)",
                    trays() == 3 && cards.seeThrough.isEmpty, "\(trays()) trays of \(cards.shapes.count) shapes; " + cards.seeThrough.joined(separator: ", "))
    }

    /// On a half-laptop window, at 100% and the user's 115%, every card's name up to 200 pt shows whole beside its state
    /// capsule, whose time goes first (T-964).
    private static func cardNamesWhole(_ model: AppModel, _ ui: Driver) async {
        let frame = ui.window.frame
        defer { ui.window.setFrame(frame, display: true); model.settings.zoom = 1 }
        ui.window.setContentSize(NSSize(width: 756, height: 640)) // grid: ok a half-laptop window
        for zoom in [1, 1.15] as [CGFloat] {
            model.settings.zoom = zoom
            await ui.settle(0.3)
            /// The names cut: what they need and the room their line leaves them before the capsule.
            func cut() -> [String] {
                model.shownRoots.compactMap { session in
                    guard let shown = ui.anchorFrame("card-name:\(session.id)") else { return "\(session.name): no name" }
                    let font = session.isRunning ? KitType.titleStrong.nsFont
                        : NSFont.systemFont(ofSize: KitType.titleStrong.nsFont.pointSize, weight: .medium)
                    let needs = (session.name as NSString).size(withAttributes: [.font: font]).width
                    guard needs <= 200 * zoom else { return nil } // grid: ok the longest name a 756 pt card keeps whole
                    return shown.width + 1 < needs ? "\(session.name): \(Int(shown.width)) of \(Int(needs.rounded(.up))) pt" : nil
                }
            }
            await check("at \(Int((zoom * 100).rounded()))% and 756 pt, every card's name up to 200 pt shows whole beside its capsule",
                        !model.shownRoots.isEmpty && cut().isEmpty, cut().joined(separator: ", "))
        }
    }
}
