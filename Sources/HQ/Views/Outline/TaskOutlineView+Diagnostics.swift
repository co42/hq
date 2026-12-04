import AppKit
import HQKit
import SwiftUI

extension TaskOutlineView {
    /// The stories' cards and their content, for the layout probe: `story-T-16`, `-folded` while its progress shows (T-962).
    func probeStories() {
        guard GridProbes.enabled, !probing else { return }
        probing = true
        DispatchQueue.main.async { [weak self] in
            self?.probing = false
            self?.probeStoriesNow()
        }
    }

    private func probeStoriesNow() {
        guard let coordinator, let height = window?.contentView?.bounds.height else { return }
        func top(_ rect: NSRect) -> NSRect {
            let base = convert(rect, to: nil)
            return NSRect(x: base.minX, y: height - base.maxY, width: base.width, height: base.height)
        }
        var names: Set<String> = []
        for row in 0..<numberOfRows {
            guard let id = (item(atRow: row) as? OutlineNode)?.task, coordinator.isBig(id),
                  let card = cardFrame(ofRow: row), let content = contentFrame(ofRow: row, layout: false) else { continue }
            let name = "story-T-\(id)" + (coordinator.showsProgress(id) ? "-folded" : "")
            let (area, inner) = (top(card), top(content))
            GridProbes.shared.update(.init(kind: .area, name: name, area: name, inset: Metric.bigCardPadding, x: area.minX, y: area.minY,
                                           width: area.width, height: area.height), owner: probeOwner)
            GridProbes.shared.update(.init(kind: .probe, name: name + "-content", area: name, inset: 0, x: inner.minX, y: inner.minY,
                                           width: inner.width, height: inner.height), owner: probeOwner)
            names.insert(name)
        }
        for name in probed.subtracting(names) {
            GridProbes.shared.remove(kind: .area, name: name, owner: probeOwner)
            GridProbes.shared.remove(kind: .probe, name: name + "-content", owner: probeOwner)
        }
        probed = names
    }

    /// The cards' layers, for the UI test.
    var cardsView: CardsView { cards }

    /// Every row view AppKit shows sits on its row: no slide is moving them, none left them off (T-514).
    var rowsInPlace: Bool {
        var placed = true
        enumerateAvailableRowViews { rowView, row in
            guard placed, row >= 0, row < numberOfRows else { return }
            let rect = rect(ofRow: row)
            if abs(rowView.frame.minY - rect.minY) > 0.5 || abs(rowView.frame.height - rect.height) > 0.5 { placed = false }
        }
        return placed
    }

    /// Where the row views AppKit shows are now: unchanged from one look to the next, the rows hold still.
    var rowViewFrames: [NSRect] {
        var frames: [NSRect] = []
        enumerateAvailableRowViews { rowView, _ in frames.append(rowView.frame) }
        return frames
    }

    /// Task rows whose card isn't drawn on its row: a row view off its row or faded out, a card cell missing, hidden,
    /// for another task or outside its row (T-503).
    func brokenRows() -> [String] {
        var broken: [String] = []
        enumerateAvailableRowViews { rowView, row in
            guard row >= 0, row < numberOfRows, let id = (item(atRow: row) as? OutlineNode)?.task else { return }
            let rect = rect(ofRow: row)
            if abs(rowView.frame.minY - rect.minY) > 0.5 || abs(rowView.frame.height - rect.height) > 0.5 {
                broken.append(String(format: "T-%d at y %.1f h %.1f, not %.1f h %.1f", id, rowView.frame.minY, rowView.frame.height, rect.minY, rect.height))
            }
            if rowView.isHidden || rowView.alphaValue < Motion.dimmedOpacity - 0.01 { broken.append("T-\(id) row hidden or faded (\(rowView.alphaValue))") }
            guard let cell = rowView.view(atColumn: 1) as? TaskCell else { return broken.append("T-\(id) no card cell") }
            if cell.id != id { broken.append("T-\(id) card shows T-\(cell.id ?? 0)") }
            if cell.isHiddenOrHasHiddenAncestor || cell.alphaValue < 0.99 { broken.append("T-\(id) card hidden (\(cell.alphaValue))") }
            let want = rowView.convert(frameOfCell(atColumn: 1, row: row), from: self)
            if abs(cell.frame.minY - want.minY) > 0.5 || abs(cell.frame.minX - want.minX) > 0.5 || abs(cell.frame.height - want.height) > 0.5 {
                broken.append("T-\(id) card at \(cell.frame), not \(want)")
            }
        }
        return broken
    }
    /// A row placed while the rows change was logged once.
    static var staleRowLogged = false
}

extension NSTableView {
    /// Row views still shown that the table no longer has a row for: left where a removed row was (T-807, T-960).
    var untrackedRowViews: [NSTableRowView] {
        subviews.compactMap { $0 as? NSTableRowView }.filter { !$0.isHidden && $0.alphaValue > 0 && row(for: $0) < 0 }
    }
}
