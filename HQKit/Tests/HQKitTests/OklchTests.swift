import Foundation
import Testing
@testable import HQKit

private func near(_ a: SRGB, _ hex: UInt32) -> Bool {
    let b = SRGB(hex: hex)
    return abs(a.red - b.red) <= 2.0 / 255 && abs(a.green - b.green) <= 2.0 / 255 && abs(a.blue - b.blue) <= 2.0 / 255
}

@Test func oklchRoundTripsInGamut() {
    for hex: UInt32 in [0xF68600, 0x2EAF6B, 0xE2484F, 0x7C63D6, 0xF9D544, 0x888C96, 0xFFFFFF, 0x000000] {
        #expect(SRGB(hex: hex).oklch.srgb.hex == hex, "\(String(hex, radix: 16))")
    }
}

@Test func outOfGamutKeepsLightnessAndHue() {
    let color = Oklch(lightness: 0.7, chroma: 0.4, hue: 150).srgb
    let back = color.oklch
    #expect(abs(back.lightness - 0.7) < 0.005)
    #expect(abs(back.hue - 150) < 1)
    #expect(back.chroma < 0.4)
}

/// The palette's text recipe: the mockup's values (T-1005), and every one reads.
@Test func readableTextMatchesThePalette() {
    let white = SRGB(hex: 0xFFFFFF), darkCard = SRGB(hex: 0x16181E)
    let cases: [(mark: UInt32, card: SRGB, fill: Double, target: Double, text: UInt32)] = [
        (0xF68600, white, 0.14, 4.5, 0xA45700),
        (0x2EAF6B, white, 0.14, 4.5, 0x007D46),
        (0xE2484F, white, 0.14, 4.5, 0xBA3D42),
        (0x7C63D6, white, 0.14, 4.5, 0x7059C4),
        (0xFF9C3F, darkCard, 0.20, 4.5, 0xFF9C3F),
        (0xC2152F, white, 0.18, 7, 0x8D091F),
    ]
    for item in cases {
        let fill = item.card.under(SRGB(hex: item.mark), item.fill)
        let text = SRGB(hex: item.mark).readable(on: fill, target: item.target)
        #expect(text.contrast(with: fill) >= item.target)
        #expect(near(text, item.text), "\(String(item.mark, radix: 16)) → \(String(text.hex, radix: 16))")
    }
}
