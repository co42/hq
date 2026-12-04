import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    // MARK: Rings and drag images

    /// The ring shows whole on every side, on a card under the pointer and on a row (T-438); a drag image is the card or the
    /// row alone, at its own size.
    static func wholeRings(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                   _ lead: String) async {
        let roots = grid.ids
        guard let id = roots.first(where: { $0 != lead && model.session($0)?.isRunning == true }), let session = model.session(id),
              let index = roots.firstIndex(of: id), let view = card(id, collection, grid), let page = grid.grid else {
            return fail("a running card")
        }
        let size = view.frame.size
        // Selected under the pointer, as when a drag starts on it, then dropped onto: drawn alone at its size, as a drag image is.
        var content = model.cardContent(session, open: nil, selected: id, width: size.width)
        var sides: [String] = []
        for dropTarget in [false, true] {
            content.dropTarget = dropTarget ? id : nil
            let hovered = SessionGrid.image(of: SessionCard(content, now: model.now).environment(\.forcedPartState, .hover), size: size, in: page)
            sides += ringMissing(hovered, NSRect(origin: .zero, size: size), page.effectiveAppearance).map { "\($0)\(dropTarget ? " (drop)" : "")" }
        }
        await check("a card's ring shows whole on every side under the pointer: the card never grows past its edges", sides.isEmpty,
                    "missing on its \(sides.joined(separator: ", "))")
        await check("a card sits inside the grid on every side", collection.bounds.contains(view.frame), "\(view.frame) in \(collection.bounds)")
        let image = grid.dragImage(of: index, size: size)
        await check("a card's drag image is the card alone: its size, drawn, no ring", image?.size == size && image.map(isDrawn) == true
                    && image.map { ringMissing($0, NSRect(origin: .zero, size: size), page.effectiveAppearance).count == 4 } == true,
                    "\(String(describing: image?.size)) for \(size)")

        // An open team's row it drops onto: the ring whole, inside the card; its drag image the row alone.
        model.openTeam = lead
        guard let open = await openCard(ui), let row = model.team(of: lead).first?.session.id, let frame = open.rowFrame(row),
              let loose = roots.first(where: { $0 != lead && $0 != row && model.session($0)?.isRunning == true && model.team(of: $0).isEmpty }) else {
            return fail("the open team")
        }
        _ = open.dropOperation(FakeDrag(session: loose, source: collection, at: center(frame, in: open)))
        await ui.settle()
        var rowSides = ["all"]
        if let bitmap = open.bitmapImageRepForCachingDisplay(in: open.bounds) {
            open.cacheDisplay(in: open.bounds, to: bitmap)
            let shot = NSImage(size: open.bounds.size)
            shot.addRepresentation(bitmap)
            rowSides = ringMissing(shot, frame, open.effectiveAppearance)
        }
        await check("a row's drop ring shows whole on every side, inside its card", open.dropOn == row && rowSides.isEmpty && open.bounds.contains(frame),
                    "missing on its \(rowSides.joined(separator: ", "))")
        open.draggingExited(nil)
        let rowImage = open.dragImage(of: row)
        await check("a row's drag image is the row alone, at its size, drawn", rowImage?.size == frame.size && rowImage.map(isDrawn) == true)
    }

    /// The sides of `rect` (points, from the top left) where the accent doesn't show within 3 pt in from the side's middle.
    static func ringMissing(_ image: NSImage, _ rect: NSRect, _ appearance: NSAppearance) -> [String] {
        guard let bitmap = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first, image.size.width > 0 else { return ["all"] }
        let scale = CGFloat(bitmap.pixelsWide) / image.size.width
        var accent = NSColor.black
        appearance.performAsCurrentDrawingAppearance { accent = Ink.accent.ns.usingColorSpace(.sRGB) ?? .black }
        func accentAt(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard let color = bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { return false }
            return abs(color.redComponent - accent.redComponent) + abs(color.greenComponent - accent.greenComponent)
                + abs(color.blueComponent - accent.blueComponent) < 0.5
        }
        let pixel = 1 / scale
        let steps = Array(stride(from: 0, through: 3, by: pixel))
        var missing: [String] = []
        if !steps.contains(where: { accentAt(rect.minX + $0, rect.midY) }) { missing.append("left") }
        if !steps.contains(where: { accentAt(rect.maxX - pixel - $0, rect.midY) }) { missing.append("right") }
        if !steps.contains(where: { accentAt(rect.midX, rect.minY + $0) }) { missing.append("top") }
        if !steps.contains(where: { accentAt(rect.midX, rect.maxY - pixel - $0) }) { missing.append("bottom") }
        return missing
    }

    /// An image with something drawn in it: more than a few colors.
    static func isDrawn(_ image: NSImage) -> Bool {
        guard let bitmap = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first else { return false }
        var seen = Set<Int>()
        for x in stride(from: 0, to: bitmap.pixelsWide, by: max(bitmap.pixelsWide / 60, 1)) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: max(bitmap.pixelsHigh / 12, 1)) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                seen.insert(Int(color.redComponent * 15) << 8 | Int(color.greenComponent * 15) << 4 | Int(color.blueComponent * 15))
            }
        }
        return seen.count > 3
    }
}
