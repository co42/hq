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
        noteTableZoomChecks(model)
    }

    /// A note's tables are measured again at a new zoom, not kept at the one they were first shown at (T-1068).
    private static func noteTableZoomChecks(_ model: AppModel) {
        // A note of its own, with no file on disk: its text is its draft, with a vault or without.
        let file = FileItem(id: "zoom-table.md", title: "Zoom table", date: .now, modified: .now)
        model.files.append(file)
        defer { model.files.removeAll { $0.id == file.id }; model.fileDrafts[file.id] = nil; model.settings.zoom = 1 }
        model.fileDrafts[file.id] = "| Name | Size |\n|---|---|\n| retry budget | 3 |\n"
        func width() -> CGFloat? {
            model.fileMarkdown(file.id)?.lazy.compactMap { if case .table(let table) = $0 { table.width } else { nil } }.first
        }
        let before = width() ?? 0
        model.zoom(by: 2)
        let after = width() ?? 0
        check("a note's table is measured again at a new zoom", before > 0 && after > before * 1.2, "\(before) → \(after) at \(model.settings.zoom)")
    }
}
