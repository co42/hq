import AppKit
import HQKit
import SwiftUI

/// The tasks a task is blocked by, still open: a red capsule each, "⊘ T-268", first at its card's end; three, then "+2"
/// (2026-11-10). A click on one selects that task and brings it into view; on "+2", a menu of the others.
final class BlockersView: TokenStripView {
    struct Chip: Equatable {
        /// The blocking tasks it stands for: one, or the rest behind "+2".
        var ids: [Int]
        var text: String
        var help: String
    }

    static let shown = 3
    private(set) var chips: [Chip] = []

    /// The blocking tasks' keys, for the UI test: "T-268, T-269".
    var keys: String { chips.flatMap(\.ids).map { "T-\($0)" }.joined(separator: ", ") }

    func show(_ blockers: [(id: Int, title: String)]) {
        var chips = blockers.prefix(blockers.count > Self.shown ? Self.shown - 1 : Self.shown).map { Chip(ids: [$0.id], text: "T-\($0.id)", help: "Blocked by T-\($0.id) \($0.title): click to show it") }
        let rest = blockers.dropFirst(chips.count)
        if !rest.isEmpty {
            chips.append(Chip(ids: rest.map(\.id), text: "+\(rest.count)", help: "Also blocked by " + rest.map { "T-\($0.id) \($0.title)" }.joined(separator: ", ")))
        }
        guard chips != self.chips else { return }
        self.chips = chips
        tokensChanged()
    }

    private var font: NSFont { KitType.meta.nsFont }

    /// A task's chip has the red mark; "+2" has none.
    private func mark(_ chip: Chip) -> ChipStyle.Mark? {
        chip.ids.count == 1 ? KitIcon.blocked.nsImage(.mark).map { .icon($0, Ink.danger.mark.ns) } : nil
    }

    override var count: Int { chips.count }

    override func tokenWidth(_ index: Int) -> CGFloat {
        ChipStyle.width(text: TextMeasure.width(chips[index].text, font: font), mark: mark(chips[index]), padding: Space.sm)
    }

    override func drawToken(_ index: Int, in frame: NSRect) {
        ChipStyle.draw(chips[index].text, font: font, mark: mark(chips[index]), in: frame, padding: Space.sm)
    }

    override func tip(_ index: Int) -> String { chips[index].help }

    /// The blocking tasks under a point in this view.
    func ids(at point: NSPoint) -> [Int]? { index(at: point).map { chips[$0].ids } }

    /// The middle of the chip that stands for a task, in window coordinates, for the UI test.
    func windowPoint(of id: Int) -> NSPoint? { chips.firstIndex { $0.ids.contains(id) }.map(windowPoint(ofToken:)) }
}
