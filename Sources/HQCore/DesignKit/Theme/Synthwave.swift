import HQKit
import SwiftUI

extension ThemeSpec {
    /// Outrun's night (2026-12-08, Co): a night violet page, a lilac paper in light mode, an 80s sky with film grain or
    /// scanlines. Each tone is light, dark, then their Increase Contrast variants.
    nonisolated static let synthwave: ThemeSpec = {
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
        // Neon violet, magenta and cyan while calm; a sunset of attention, hot pink and gold while something needs you.
        let violet = Tone(0x7B4DFF, 0x7B3CFF, 0x7B4DFF, 0x7B3CFF)
        let magenta = Tone(0xF0479A, 0xF92AAD, 0xF0479A, 0xF92AAD)
        let neonCyan = Tone(0x14B4D6, 0x22D3EE, 0x14B4D6, 0x22D3EE)
        let sunPink = Tone(0xF0479A, 0xFF2E88, 0xF0479A, 0xFF2E88)
        let sunGold = Tone(0xF5B53A, 0xFFD24D, 0xF5B53A, 0xFFD24D)
        return ThemeSpec(
            canvas: Tone(0xF5EEFA, 0x120822, 0xEDE3F4, 0x0A0414),
            card: Tone(0xFFFFFF, 0x1E1433, 0xFFFFFF, 0x251A3D),
            attention: attention,
            success: Tone(0x2EAF6B, 0x52CD86, 0x008F51, 0x61E599),
            danger: danger,
            merged: Tone(0x7C63D6, 0x9E8CF4, 0x6141B9, 0xB3A6FF),
            marker: Tone(0xF9D544, 0xF6D653, 0xEAC503, 0xFFE272),
            on: Tone(0x6E7480, 0x5E636E, 0x4E535D, 0x4E535D),
            motion: .colorfulAccent,
            labels: labels,
            sky: Sky(
                calm: [.tone(violet), .tone(magenta), .tone(neonCyan)],
                news: [.tone(violet), .tone(magenta), .tone(neonCyan)],
                needsYou: [.tone(attention), .tone(sunPink), .tone(sunGold)],
                light: 0.3, dark: 0.42, blooms: true, textures: Textures(grain: 1, scanlines: 0.6)),
            lights: Lights(needsYou: .tone(attention), failed: .tone(danger), working: .colorfulAccent),
            litShadow: SRGB(red: 0.16, green: 0.08, blue: 0.32),
            // Geist (Vercel's, OFL), a calm neo-grotesk; JetBrains Mono (OFL), whose semibold is its medium, takes its bold.
            faces: TypeFaces(text: TypeFaces.Face(family: "Geist", scale: 0.97),
                             mono: TypeFaces.Face(family: "JetBrains Mono", scale: 0.96, semibold: .bold)))
    }()
}
