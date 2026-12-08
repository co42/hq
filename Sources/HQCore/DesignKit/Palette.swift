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

/// HQ's own palette, Slate (2026-12-03, T-1005): cool blue-gray neutrals, even roles, a violet for merged. Worked in OKLCH,
/// so the roles weigh the same; Increase Contrast deepens them in light mode and lightens them in dark mode.
nonisolated enum Palette {
    /// The neutrals the sky fades into, per theme: Synthwave's are a night violet, and a lilac paper in light mode.
    static let canvas = Themed(slate: Tone(0xEFF4FC, 0x0A0C11, 0xE6EAF2, 0x040509), synthwave: Tone(0xF5EEFA, 0x120822, 0xEDE3F4, 0x0A0414))
    static let card = Themed(slate: Tone(0xFFFFFF, 0x16181E, 0xFFFFFF, 0x1C1F25), synthwave: Tone(0xFFFFFF, 0x1E1433, 0xFFFFFF, 0x251A3D))

    /// Waits on the user, and only that.
    static let attention = Tone(0xF68600, 0xFF9C3F, 0xCA6D00, 0xFFBE8A)
    /// Finished well: done, checks passed, approved.
    static let success = Tone(0x2EAF6B, 0x52CD86, 0x008F51, 0x61E599)
    /// Broke: failed, checks failed, changes requested; the blocked glyph.
    static let danger = Tone(0xE2484F, 0xFA686A, 0xC2152F, 0xFF8F8D)
    /// A merged pull request.
    static let merged = Tone(0x7C63D6, 0x9E8CF4, 0x6141B9, 0xB3A6FF)
    /// Found or marked text, behind black text.
    static let marker = Tone(0xF9D544, 0xF6D653, 0xEAC503, 0xFFE272)
    /// The warm sky's third color, between attention and pink.
    static let coral = Tone(0xE77B60, 0xFF9277, 0xCC6349, 0xFFAC97)
    /// A control that is on: a slate gray, as macOS draws the accent in a background window; white text reads on it.
    static let on = Tone(0x6E7480, 0x5E636E, 0x4E535D, 0x4E535D)

    /// The label hues: a name's color, with no meaning.
    static let blue = Tone(0x4E90D2, 0x73B0EE, 0x2F72B1, 0x8FC6FF)
    static let indigo = Tone(0x7E83D3, 0x9DA3EF, 0x6265B3, 0xB4BAFF)
    static let teal = Tone(0x009FAC, 0x3FBFCC, 0x007E88, 0x5AD5E3)
    static let cyan = Tone(0x089AC3, 0x50B9DF, 0x007A9B, 0x68D0F6)
    static let mint = Tone(0x05A388, 0x51C1A7, 0x00816B, 0x6AD8BD)
    static let pink = Tone(0xC66B89, 0xE48DA8, 0xA54D6C, 0xFCA3BE)
    static let brown = Tone(0xA88467, 0xC5A388, 0x89674B, 0xDCB99E)
    static let gray = Tone(0x888C96, 0xA6ABB5, 0x6A6F78, 0xBCC1CB)
    static let purple = Tone(0xAA74BB, 0xC894D8, 0x8D539F, 0xE1A8F3)

    /// Synthwave's sky: violet, magenta and cyan while calm; a sunset of attention, hot pink and gold while something needs you.
    static let neonViolet = Tone(0x7B4DFF, 0x7B3CFF, 0x7B4DFF, 0x7B3CFF)
    static let neonMagenta = Tone(0xF0479A, 0xF92AAD, 0xF0479A, 0xF92AAD)
    static let neonCyan = Tone(0x14B4D6, 0x22D3EE, 0x14B4D6, 0x22D3EE)
    static let sunPink = Tone(0xF0479A, 0xFF2E88, 0xF0479A, 0xFF2E88)
    static let sunGold = Tone(0xF5B53A, 0xFFD24D, 0xF5B53A, 0xFFD24D)
}

/// A value per theme (`Look.Theme`).
nonisolated struct Themed<Value> {
    let slate: Value
    let synthwave: Value

    subscript(theme: Look.Theme) -> Value {
        switch theme {
        case .slate: slate
        case .synthwave: synthwave
        }
    }

    func map<Other>(_ transform: (Value) -> Other) -> Themed<Other> {
        Themed<Other>(slate: transform(slate), synthwave: transform(synthwave))
    }
}

extension Themed: Sendable where Value: Sendable {}

extension Themed where Value == Tone {
    /// The color in the theme shown when it resolves.
    nonisolated var ns: NSColor {
        let tones = self
        return NSColor(name: nil) { NSColor(SRGB(hex: tones[ThemeChoice.theme].hex(Look.Mode($0)))) }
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
            NSColor(Palette.card.ns.srgb(in: appearance).under(mark.srgb(in: appearance), fill(Look.Mode(appearance))))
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
            return SRGB(hex: 0xFFFFFF).contrast(with: fill.srgb(in: appearance)) >= (mode.high ? 7 : 4.5) ? .white : .labelColor
        }
    }

    /// Text in the mark's own hue and chroma, its lightness moved until it reads on its fill over the card:
    /// 4.5:1, 7:1 with Increase Contrast.
    static func text(_ mark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let mode = Look.Mode(appearance)
            let markRGB = mark.srgb(in: appearance), card = Palette.card.ns.srgb(in: appearance)
            let key = Key(mark: markRGB.hex, card: card.hex, mode: mode.rawValue)
            if let hex = cache.withLock({ $0[key] }) { return NSColor(SRGB(hex: hex)) }
            let text = markRGB.readable(on: card.under(markRGB, fill(mode)), target: mode.high ? 7 : 4.5)
            cache.withLock { $0[key] = text.hex }
            return NSColor(text)
        }
    }

    private struct Key: Hashable {
        let mark: UInt32
        let card: UInt32
        let mode: Int
    }

    private static let cache = Mutex<[Key: UInt32]>([:])
}
