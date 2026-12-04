import AppKit
import HQKit
import SwiftUI

/// The outline's motion, drawn over rows already in their place: each row view slides from where its task was, new rows
/// fade in, rows that go fade out as an image. Additive Core Animation only: it never moves a frame or holds a change, and
/// a change mid-motion stacks on the one running (2026-12-04, T-954).
@MainActor final class RowMotion {
    /// Each row's top before a change, by what it shows.
    typealias Tops = [OutlineNode.Kind: CGFloat]

    private weak var outline: TaskOutlineView?
    private var count = 0

    init(outline: TaskOutlineView) {
        self.outline = outline
    }

    /// Where every row is now, before a change.
    func tops() -> Tops {
        guard let outline else { return [:] }
        var tops = Tops(minimumCapacity: outline.numberOfRows)
        for row in 0..<outline.numberOfRows {
            if let kind = (outline.item(atRow: row) as? OutlineNode)?.kind { tops[kind] = outline.rect(ofRow: row).minY }
        }
        return tops
    }

    /// Rows about to go: an image of each, faded out where it was.
    func leave(_ kinds: Set<OutlineNode.Kind>) {
        guard let outline, !kinds.isEmpty else { return }
        for kind in kinds {
            guard case .task = kind, let node = outline.coordinator?.nodes[kind], case let row = outline.row(forItem: node), row >= 0,
                  outline.rowView(atRow: row, makeIfNecessary: false) != nil,
                  let card = outline.cardFrame(ofRow: row), let image = outline.cardImage(ofRow: row, background: false) else { continue }
            let ghost = Ghost(frame: card)
            ghost.layer?.contents = image
            outline.addSubview(ghost)
            fade(ghost.layer, from: 1, to: 0) { [weak ghost] in ghost?.removeFromSuperview() }
            ghost.layer?.opacity = 0
        }
    }

    /// Tops before changes whose motion runs at the outline's next layout, once AppKit made the row views now in view.
    private var pending: Tops?

    /// After a change: its motion at the next layout. Changes before it slide from the first one's tops.
    func schedule(from tops: Tops) {
        guard let outline else { return }
        if pending == nil { pending = tops }
        outline.needsLayout = true
    }

    /// No motion for what changed since the last schedule: a change that lands at once.
    func cancel() { pending = nil }

    /// At the outline's layout: the scheduled motion.
    func flush() {
        guard let tops = pending else { return }
        pending = nil
        run(from: tops)
    }

    /// Each row view shown slides from its task's top before, and rows that weren't there fade in.
    private func run(from tops: Tops) {
        guard let outline else { return }
        outline.enumerateAvailableRowViews { rowView, row in
            guard row >= 0, row < outline.numberOfRows, let kind = (outline.item(atRow: row) as? OutlineNode)?.kind, let layer = rowView.layer else { return }
            let top = outline.rect(ofRow: row).minY
            guard let before = tops[kind] else {
                if case .task = kind { fade(layer, from: 0, to: layer.opacity) }
                return
            }
            guard abs(before - top) > 0.5 else { return }
            // From the row's own layer space: the outline's is flipped or not as AppKit sets it.
            let delta = outline.convertToLayer(NSPoint(x: 0, y: before)).y - outline.convertToLayer(NSPoint(x: 0, y: top)).y
            slide(layer, by: delta)
        }
    }

    /// A row view reused for another row: its motion stays with the row it left.
    static func stop(_ rowView: NSView) {
        for key in rowView.layer?.animationKeys() ?? [] where key.hasPrefix("motion") { rowView.layer?.removeAnimation(forKey: key) }
    }

    private func slide(_ layer: CALayer, by delta: CGFloat) {
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = delta
        animation.toValue = 0
        animation.isAdditive = true
        animation.duration = Motion.rowsSeconds
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        count += 1
        layer.add(animation, forKey: "motion-\(count)")
    }

    private func fade(_ layer: CALayer?, from: Float, to: Float, done: (() -> Void)? = nil) {
        guard let layer else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = Motion.appearSeconds
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        count += 1
        CATransaction.begin()
        CATransaction.setCompletionBlock(done)
        layer.add(animation, forKey: "motion-\(count)")
        CATransaction.commit()
    }

    /// A row that went, as its image fading: no clicks.
    private final class Ghost: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
        }

        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
