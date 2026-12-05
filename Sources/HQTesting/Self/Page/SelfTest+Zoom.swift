import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Zoom

    /// View › Zoom scales every size and font, and Actual Size brings them back.
    static func zoomChecks(_ model: AppModel) {
        let row = Metric.outlineRow
        let text = KitType.title.nsFont.pointSize
        model.zoom(by: 2)
        let zoomed = model.settings.zoom
        check("Zoom In scales rows, spacing and text", zoomed == 1.3 && Metric.outlineRow == row * 1.3 && Space.md == 12 * 1.3
              && abs(KitType.title.nsFont.pointSize - text * 1.3) < 0.01, "zoom \(zoomed), row \(Metric.outlineRow), text \(KitType.title.nsFont.pointSize)")
        model.settings.zoom = 1
        check("Actual Size puts them back", Metric.outlineRow == row && KitType.title.nsFont.pointSize == text)
    }
}
