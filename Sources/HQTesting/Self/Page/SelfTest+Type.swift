import AppKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Type faces

    /// Each theme's faces are in the app and draw at every weight a role takes; a theme switch remakes the fonts in them,
    /// on SF's line and baseline, at every zoom.
    static func typeFaceChecks(_ model: AppModel) {
        let faces = Look.Theme.allCases.flatMap { [ThemeSpec.of($0).faces.text, ThemeSpec.of($0).faces.mono] }.compactMap { $0 }
        for face in faces {
            let drawn = [Font.Weight.regular, .semibold, .bold].map { face.nsFont(size: 13, weight: $0)?.familyName }
            check("\(face.family) is bundled at every weight", drawn.allSatisfy { $0 == face.family }, "\(drawn)")
        }
        let look = Look.shared, theme = look.theme, zoom = model.settings.zoom
        defer { look.theme = theme; model.settings.zoom = zoom }
        for each in Look.Theme.allCases {
            look.theme = each
            let faces = ThemeSpec.of(each).faces
            let text = KitType.title.nsFont.familyName, mono = KitType.meta.nsFont.familyName
            check("\(each.title)'s rows draw in its faces", text == (faces.text?.family ?? NSFont.systemFont(ofSize: 13).familyName)
                  && mono == (faces.mono?.family ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular).familyName), "\(text ?? "-"), \(mono ?? "-")")
        }
        // Each role is as tall as in SF, one line or two, its baseline where SF's is: rows, chips and headers keep their heights.
        for factor in [1, 1.15, 1.3] {
            model.settings.zoom = factor
            look.theme = .slate
            let slate = KitType.allCases.map(Self.lines)
            look.theme = .synthwave
            let synthwave = KitType.allCases.map(Self.lines)
            let off = zip(KitType.allCases, zip(slate, synthwave)).filter { abs($1.0.one - $1.1.one) > 0.01 || abs($1.0.two - $1.1.two) > 0.01
                || abs($1.0.descent - $1.1.descent) > 0.01 }
            check("at \(Int((factor * 100).rounded()))%, Synthwave's faces keep SF's line and baseline in every role", off.isEmpty,
                  off.map { "\($0.0): \($0.1.0) vs \($0.1.1)" }.joined(separator: "; "))
        }
    }

    /// A role's text as SwiftUI lays it out: one line's height, two lines', and how far its last line reaches below its baseline.
    private static func lines(_ type: KitType) -> (one: CGFloat, two: CGFloat, descent: CGFloat) {
        func height(_ text: String) -> CGFloat { NSHostingView(rootView: Text(text).kitType(type).fixedSize()).fittingSize.height }
        return (height("Ag"), height("Ag\nAg"), KitType.descent(Text("Ag").kitType(type)))
    }
}
