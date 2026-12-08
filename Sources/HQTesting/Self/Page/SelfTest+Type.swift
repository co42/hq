import AppKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Type faces

    /// Each theme's faces are in the app and draw at every weight a role takes; a theme switch remakes the fonts in them.
    static func typeFaceChecks() {
        let faces = Look.Theme.allCases.flatMap { [ThemeSpec.of($0).faces.text, ThemeSpec.of($0).faces.mono] }.compactMap { $0 }
        for face in faces {
            let drawn = [Font.Weight.regular, .semibold, .bold].map { face.nsFont(size: 13, weight: $0)?.familyName }
            check("\(face.family) is bundled at every weight", drawn.allSatisfy { $0 == face.family }, "\(drawn)")
        }
        let look = Look.shared, theme = look.theme
        defer { look.theme = theme }
        for each in Look.Theme.allCases {
            look.theme = each
            let faces = ThemeSpec.of(each).faces
            let text = KitType.title.nsFont.familyName, mono = KitType.meta.nsFont.familyName
            check("\(each.title)'s rows draw in its faces", text == (faces.text?.family ?? NSFont.systemFont(ofSize: 13).familyName)
                  && mono == (faces.mono?.family ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular).familyName), "\(text ?? "-"), \(mono ?? "-")")
        }
    }
}
