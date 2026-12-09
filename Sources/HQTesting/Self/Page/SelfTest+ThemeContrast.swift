import AppKit
import HQKit
@testable import HQCore

extension SelfTest {
    // MARK: Theme contrast

    /// In every theme and appearance, a role's and a label's text read on its fill over the card in its own hue: 4.5:1,
    /// 7:1 with Increase Contrast; white reads on a control that is on.
    static func themeContrastChecks() {
        let look = Look.shared, theme = look.theme
        defer { look.theme = theme }
        for each in Look.Theme.allCases {
            look.theme = each
            let spec = ThemeSpec.of(each), labels = spec.labels
            var tones: [(String, Tone)] = [("attention", spec.attention), ("success", spec.success), ("danger", spec.danger), ("merged", spec.merged)]
                + LabelColor.allCases.map { ($0.rawValue, labels[$0]) }
            if case .tone(let motion) = spec.motion { tones.append(("motion", motion)) }
            if case .tone(let accent) = spec.accent { tones.append(("accent", accent)) }
            var low: [String] = []
            // Named Increase Contrast appearances resolve as plain ones, so each mode is read from the tones.
            for mode in [Look.Mode.light, .dark, .lightHigh, .darkHigh] {
                let target = mode.high ? 7.0 : 4.5, card = SRGB(hex: spec.card.hex(mode))
                for (role, tone) in tones {
                    let mark = SRGB(hex: tone.hex(mode)), fill = SRGB(hex: card.under(mark, Recipe.fill(mode)).hex)
                    let text = mark.readable(on: fill, target: target), ratio = text.contrast(with: fill)
                    let hue = text.oklch.chroma > 0.03 || mark.oklch.chroma <= 0.03
                    if ratio < target - 0.01 || !hue { low.append("\(role) \(mode) \(String(format: "%.2f", ratio))\(hue ? "" : " grey")") }
                }
                let on = SRGB.white.contrast(with: SRGB(hex: spec.on.hex(mode)))
                if !mode.high, on < 4.5 - 0.01 { low.append("on \(mode) \(String(format: "%.2f", on))") }
            }
            check("\(each.title)'s roles and labels read on their fills in their hue (4.5:1, 7:1 with Increase Contrast)", low.isEmpty,
                  low.joined(separator: ", "))
            let faces = spec.faceColors.violations
            check("\(each.title)'s face tiles and clothes keep every skin and fur Slate's keep (T-1243)", faces.isEmpty, faces.prefix(6).joined(separator: ", "))
        }
    }
}
