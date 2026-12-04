import Foundation

/// An sRGB color, channels in 0...1: the palette's values and the math its text colors are derived with.
public struct SRGB: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// From `0xRRGGBB`.
    public init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    public var hex: UInt32 {
        [red, green, blue].reduce(0) { $0 << 8 | UInt32((min(1, max(0, $1)) * 255).rounded()) }
    }

    /// WCAG's relative luminance.
    public var luminance: Double {
        let (r, g, b) = (Self.linear(red), Self.linear(green), Self.linear(blue))
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// WCAG's contrast ratio, 1 to 21.
    public func contrast(with other: SRGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// CIELAB L*, a*, b* under D65; L* says how light it looks, 0 to 100.
    public var lab: (l: Double, a: Double, b: Double) {
        let (r, g, b) = (Self.linear(red), Self.linear(green), Self.linear(blue))
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047, y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116 }
        return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
    }

    /// How far apart two colors look: CIE76 ΔE.
    public func difference(_ other: SRGB) -> Double {
        let (p, q) = (lab, other.lab)
        return ((p.l - q.l) * (p.l - q.l) + (p.a - q.a) * (p.a - q.a) + (p.b - q.b) * (p.b - q.b)).squareRoot()
    }

    /// This color with `other` laid over it at `amount`.
    public func under(_ other: SRGB, _ amount: Double) -> SRGB {
        SRGB(red: red + (other.red - red) * amount, green: green + (other.green - green) * amount, blue: blue + (other.blue - blue) * amount)
    }

    public var oklch: Oklch {
        let (r, g, b) = (Self.linear(red), Self.linear(green), Self.linear(blue))
        let l = cbrt(0.4122214708 * r + 0.5363015719 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let hue = atan2(bb, a) * 180 / .pi
        return Oklch(lightness: lightness, chroma: hypot(a, bb), hue: hue < 0 ? hue + 360 : hue)
    }

    /// Text in this color's hue and chroma (at most `maxChroma`) that reads on `background`: its lightness moved away from
    /// the background's until the contrast reaches `target`.
    public func readable(on background: SRGB, target: Double, maxChroma: Double = 0.16) -> SRGB {
        let own = oklch, ground = SRGB(hex: background.hex)
        let up = ground.luminance < 0.18
        for step in 0..<100 {
            let lightness = min(1, max(0, own.lightness + Double(step) * (up ? 0.01 : -0.01)))
            let text = SRGB(hex: Oklch(lightness: lightness, chroma: min(own.chroma, maxChroma), hue: own.hue).srgb.hex)
            if text.contrast(with: ground) >= target { return text }
        }
        return up ? SRGB(red: 1, green: 1, blue: 1) : SRGB(red: 0, green: 0, blue: 0)
    }

    static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    static func gamma(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
}

/// The faces' name for it, until the app's face art says SRGB.
public typealias RGB = SRGB

extension SRGB {
    public init(_ hex: UInt32) { self.init(hex: hex) }
}

/// A color as lightness, chroma and hue in Oklab's polar form: lightness as the eye sees it.
public struct Oklch: Hashable, Sendable {
    public var lightness: Double
    public var chroma: Double
    /// Degrees, 0..<360.
    public var hue: Double

    public init(lightness: Double, chroma: Double, hue: Double) {
        self.lightness = lightness
        self.chroma = chroma
        self.hue = hue
    }

    /// In sRGB, its chroma lowered until it fits.
    public var srgb: SRGB {
        var (low, high) = (0.0, chroma)
        if Self.fits(linear(chroma)) {
            low = chroma
        } else {
            for _ in 0..<30 {
                let mid = (low + high) / 2
                if Self.fits(linear(mid)) { low = mid } else { high = mid }
            }
        }
        let (r, g, b) = linear(low)
        return SRGB(red: SRGB.gamma(max(0, r)), green: SRGB.gamma(max(0, g)), blue: SRGB.gamma(max(0, b)))
    }

    private func linear(_ chroma: Double) -> (Double, Double, Double) {
        let a = chroma * cos(hue * .pi / 180), b = chroma * sin(hue * .pi / 180)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    private static func fits(_ c: (Double, Double, Double)) -> Bool {
        [c.0, c.1, c.2].allSatisfy { $0 >= -1e-6 && $0 <= 1 + 1e-6 }
    }
}
