import AppKit
import HQKit
import Synchronization

/// One color in each appearance: light, dark, and their Increase Contrast variants, as `0xRRGGBB`.
nonisolated struct Tone: Sendable {
    let light: UInt32
    let dark: UInt32
    let lightHigh: UInt32
    let darkHigh: UInt32

    init(_ light: UInt32, _ dark: UInt32, _ lightHigh: UInt32, _ darkHigh: UInt32) {
        self.light = light
        self.dark = dark
        self.lightHigh = lightHigh
        self.darkHigh = darkHigh
    }

    var ns: NSColor {
        .appearances(nil, light: NSColor(SRGB(hex: light)), dark: NSColor(SRGB(hex: dark)), lightHigh: NSColor(SRGB(hex: lightHigh)),
                     darkHigh: NSColor(SRGB(hex: darkHigh)))
    }

    func hex(_ mode: Look.Mode) -> UInt32 {
        switch mode {
        case .light: light
        case .dark: dark
        case .lightHigh: lightHigh
        case .darkHigh: darkHigh
        }
    }
}

extension ThemeSpec {
    /// One of the theme's tones, in the theme shown when it resolves.
    nonisolated static func ns(_ tone: @escaping @Sendable (ThemeSpec) -> Tone) -> NSColor {
        NSColor(name: nil) { NSColor(SRGB(hex: tone(current).hex(Look.Mode($0)))) }
    }

    /// One of the theme's shades, in the theme shown when it resolves: the accent follows the Mac's.
    nonisolated static func ns(_ shade: @escaping @Sendable (ThemeSpec) -> Shade) -> NSColor {
        NSColor(name: nil) { appearance in
            var color = NSColor.clear
            appearance.performAsCurrentDrawingAppearance { color = shade(current).ns.usingColorSpace(.sRGB) ?? .clear }
            return color
        }
    }
}

extension Look {
    /// The four appearances HQ draws in.
    nonisolated enum Mode: Int, Sendable {
        case light, dark, lightHigh, darkHigh

        init(_ appearance: NSAppearance) {
            self = switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: .dark
            case .accessibilityHighContrastAqua: .lightHigh
            case .accessibilityHighContrastDarkAqua: .darkHigh
            default: .light
            }
        }

        var high: Bool { self == .lightHigh || self == .darkHigh }
    }
}

extension NSColor {
    /// One color per appearance: light, dark, and their Increase Contrast variants.
    nonisolated static func appearances(_ name: String?, light: NSColor, dark: NSColor, lightHigh: NSColor? = nil,
                                        darkHigh: NSColor? = nil) -> NSColor {
        NSColor(name: name.map { NSColor.Name($0) }) { appearance in
            switch Look.Mode(appearance) {
            case .light: light
            case .dark: dark
            case .lightHigh: lightHigh ?? light
            case .darkHigh: darkHigh ?? dark
            }
        }
    }

    nonisolated convenience init(_ color: SRGB) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }

    /// This color, resolved in `appearance`, in sRGB.
    nonisolated func srgb(in appearance: NSAppearance) -> SRGB {
        var resolved: NSColor = self
        appearance.performAsCurrentDrawingAppearance { resolved = self.usingColorSpace(.sRGB) ?? self }
        return SRGB(red: resolved.redComponent, green: resolved.greenComponent, blue: resolved.blueComponent)
    }
}

/// The recipe every colored part draws with (T-1005): a role's mark, then from it a wash under a large area, a fill
/// under a capsule, an edge, and text that reads on the fill.
nonisolated enum Recipe {
    /// Under a callout's box or a card lit by its state.
    static let wash = 0.08
    /// A capsule's, a pill's or a chip's fill over the card, by appearance: stronger in dark mode and with Increase Contrast.
    static func fill(_ mode: Look.Mode) -> Double {
        switch mode {
        case .light: 0.14
        case .dark: 0.2
        case .lightHigh: 0.18
        case .darkHigh: 0.26
        }
    }

    /// A card's state edge, a callout's border, a find match's edge.
    static let edge = 0.35

    static func wash(_ mark: NSColor) -> NSColor { alpha(mark) { _ in wash } }
    static func edge(_ mark: NSColor) -> NSColor { alpha(mark) { _ in edge } }
    static func fill(_ mark: NSColor) -> NSColor { alpha(mark) { fill($0) } }

    /// The fill over the card as one opaque color: on glass, text by `text(_:)` reads on it as on a card.
    static func solidFill(_ mark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            NSColor(Self.card.srgb(in: appearance).under(mark.srgb(in: appearance), fill(Look.Mode(appearance))))
        }
    }

    /// `mark` at an opacity, resolved in each appearance.
    static func alpha(_ mark: NSColor, _ amount: @escaping @Sendable (Look.Mode) -> Double) -> NSColor {
        NSColor(name: nil) { appearance in
            var color = mark
            appearance.performAsCurrentDrawingAppearance { color = (mark.usingColorSpace(.sRGB) ?? mark).withAlphaComponent(amount(Look.Mode(appearance))) }
            return color
        }
    }

    /// White or primary text, whichever reads on `fill` (4.5:1, 7:1 with Increase Contrast).
    static func contrasting(_ fill: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let mode = Look.Mode(appearance)
            return SRGB.white.contrast(with: fill.srgb(in: appearance)) >= (mode.high ? 7 : 4.5) ? .white : .labelColor
        }
    }

    /// Text in the mark's own hue and chroma, its lightness moved until it reads on its fill over the card:
    /// 4.5:1, 7:1 with Increase Contrast.
    static func text(_ mark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let mode = Look.Mode(appearance)
            let markRGB = mark.srgb(in: appearance), card = Self.card.srgb(in: appearance)
            let key = Key(mark: markRGB.hex, card: card.hex, mode: mode.rawValue)
            if let hex = cache.withLock({ $0[key] }) { return NSColor(SRGB(hex: hex)) }
            let text = markRGB.readable(on: card.under(markRGB, fill(mode)), target: mode.high ? 7 : 4.5)
            cache.withLock { $0[key] = text.hex }
            return NSColor(text)
        }
    }

    /// The card the fill lies on, in the theme shown.
    private static let card = ThemeSpec.ns { $0.card }

    private struct Key: Hashable {
        let mark: UInt32
        let card: UInt32
        let mode: Int
    }

    private static let cache = Mutex<[Key: UInt32]>([:])
}

extension SRGB {
    nonisolated static let black = SRGB(red: 0, green: 0, blue: 0) // lint: ok the neutrals every theme shares
    nonisolated static let white = SRGB(red: 1, green: 1, blue: 1) // lint: ok the neutrals every theme shares
}
