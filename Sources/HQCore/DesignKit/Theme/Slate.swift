import HQKit

extension ThemeSpec {
    /// HQ's own theme (2026-12-03, Co): cool blue-gray neutrals, even roles worked in OKLCH, a violet for merged, SF.
    /// Each tone is light, dark, then their Increase Contrast variants: deeper in light mode, lighter in dark mode.
    nonisolated static let slate: ThemeSpec = {
        let attention = Tone(0xF68600, 0xFF9C3F, 0xCA6D00, 0xFFBE8A)
        let danger = Tone(0xE2484F, 0xFA686A, 0xC2152F, 0xFF8F8D)
        let labels = Labels(
            mint: Tone(0x05A388, 0x51C1A7, 0x00816B, 0x6AD8BD),
            teal: Tone(0x009FAC, 0x3FBFCC, 0x007E88, 0x5AD5E3),
            cyan: Tone(0x089AC3, 0x50B9DF, 0x007A9B, 0x68D0F6),
            blue: Tone(0x4E90D2, 0x73B0EE, 0x2F72B1, 0x8FC6FF),
            indigo: Tone(0x7E83D3, 0x9DA3EF, 0x6265B3, 0xB4BAFF),
            purple: Tone(0xAA74BB, 0xC894D8, 0x8D539F, 0xE1A8F3),
            pink: Tone(0xC66B89, 0xE48DA8, 0xA54D6C, 0xFCA3BE),
            brown: Tone(0xA88467, 0xC5A388, 0x89674B, 0xDCB99E),
            gray: Tone(0x888C96, 0xA6ABB5, 0x6A6F78, 0xBCC1CB))
        // The warm sky's third color, between attention and pink.
        let coral = Tone(0xE77B60, 0xFF9277, 0xCC6349, 0xFFAC97)
        return ThemeSpec(
            canvas: Tone(0xEFF4FC, 0x0A0C11, 0xE6EAF2, 0x040509),
            card: Tone(0xFFFFFF, 0x16181E, 0xFFFFFF, 0x1C1F25),
            attention: attention,
            success: Tone(0x2EAF6B, 0x52CD86, 0x008F51, 0x61E599),
            danger: danger,
            merged: Tone(0x7C63D6, 0x9E8CF4, 0x6141B9, 0xB3A6FF),
            marker: Tone(0xF9D544, 0xF6D653, 0xEAC503, 0xFFE272),
            // A slate gray, as macOS draws the accent in a background window.
            on: Tone(0x6E7480, 0x5E636E, 0x4E535D, 0x4E535D),
            accent: .accent,
            motion: .colorfulAccent,
            labels: labels,
            sky: Sky(
                calm: [.accent, .tone(labels.indigo), .tone(labels.teal)],
                news: [.tone(labels.blue), .tone(labels.cyan), .tone(labels.indigo)],
                needsYou: [.tone(attention), .tone(labels.pink), .tone(coral)],
                light: 0.24, dark: 0.3, blooms: false, textures: nil),
            lights: Lights(needsYou: .tone(attention), failed: .tone(danger), working: .colorfulAccent),
            litShadow: SRGB(red: 0.16, green: 0.08, blue: 0.32),
            faceColors: .reference,
            faces: TypeFaces())
    }()
}
