import HQKit
import SwiftUI

extension ThemeSpec {
    /// Outrun's night (2026-12-08, Co): a night violet page, a lilac paper in light mode, an 80s sky with film grain or
    /// scanlines. Each tone is light, dark, then their Increase Contrast variants.
    nonisolated static let synthwave: ThemeSpec = {
        // Night drive's roles: neon on the night, deeper on the lilac paper.
        let attention = Tone(0xF27420, 0xFF8B39, 0xC95900, 0xFFAF7F)
        let danger = Tone(0xE3304A, 0xFE4450, 0xBB0031, 0xFE7A79)
        let motion = Tone(0x0C8FD8, 0x3DC8FF, 0x0C70AA, 0x90DAFD)
        let labels = Labels(
            mint: Tone(0x029E72, 0x4AD09A, 0x0F825E, 0x65E7B0),
            teal: Tone(0x06999A, 0x38CCC8, 0x0B7F7F, 0x57E3DF),
            cyan: Tone(0x0A9FBF, 0x36D9F0, 0x0A85A0, 0x7DECFF),
            blue: Tone(0x2F8ADC, 0x6ABCFE, 0x0871C1, 0x9CD1FF),
            indigo: Tone(0x6B66E0, 0x9C94FF, 0x564DC5, 0xB3B0FD),
            purple: Tone(0xB05AD3, 0xD694FD, 0x9741B8, 0xE3B6FF),
            pink: Tone(0xD2459F, 0xFF7EDB, 0xB62886, 0xFEACE4),
            brown: Tone(0xB07D4E, 0xE2B07E, 0x976536, 0xF9C694),
            gray: Tone(0x858495, 0xB3B2C4, 0x6E6C7D, 0xCAC8DA))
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
            success: Tone(0x16A974, 0x72F1B8, 0x0C875C, 0xB3FED8),
            danger: danger,
            merged: Tone(0x8457E2, 0xB39CFF, 0x6835C0, 0xC7B9FE),
            marker: Tone(0xF8D23F, 0xFEDE5D, 0xE8C226, 0xFEEBA2),
            on: Tone(0x6E7480, 0x5E636E, 0x4E535D, 0x4E535D),
            // Hot magenta (2026-12-08, Co): no role's hue; deeper on the paper, so links and white on it read at 4.5:1.
            accent: .tone(Tone(0xD42A8A, 0xF92AAD, 0xB8106F, 0xFF5EC4)),
            motion: .tone(motion),
            labels: labels,
            sky: Sky(
                calm: [.tone(violet), .tone(magenta), .tone(neonCyan)],
                news: [.tone(violet), .tone(magenta), .tone(neonCyan)],
                needsYou: [.tone(attention), .tone(sunPink), .tone(sunGold)],
                light: 0.3, dark: 0.42, blooms: true, textures: Textures(grain: 1, scanlines: 0.6)),
            lights: Lights(needsYou: .tone(attention), failed: .tone(danger), working: .tone(motion)),
            litShadow: SRGB(red: 0.16, green: 0.08, blue: 0.32),
            // Neon tiles at Slate's two lightnesses, each hue where Slate's index keeps the same skins and fur; night clothes.
            faceColors: FaceColors(
                backgrounds: [0xFFE38C, 0x87F4C7, 0x6FF1FF, 0xD3D3FF, 0xF5C9FF, 0xFFC9DF,
                              0x925DF8, 0x00979D, 0x0083E0, 0x626CFF, 0xC53FBE, 0xDD2E88],
                clothes: [0x393052, 0xF3EAFF, 0x0D5ED7, 0x008C98, 0x00835E, 0x772DC7, 0xC71885, 0xE2B54E, 0x30246C, 0x2AB2D5]),
            // Geist (Vercel's, OFL), a calm neo-grotesk; JetBrains Mono (OFL), whose semibold is its medium, takes its bold.
            faces: TypeFaces(text: TypeFaces.Face(family: "Geist", scale: 0.97),
                             mono: TypeFaces.Face(family: "JetBrains Mono", scale: 0.96, semibold: .bold)))
    }()
}
