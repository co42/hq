import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// With one session on the grid, a real click on its face focuses it, its card selected or not.
    static func singleSessionFace(_ model: AppModel, _ ui: Driver) async {
        guard let collection = ui.find(SessionGrid.CardCollection.self), let grid = collection.delegate as? SessionGrid.Coordinator,
              let only = grid.ids.first else { return await check("a session card", false) }
        // The others closed a moment, teams too: one card left.
        let others = model.sessions.filter { $0.id != only && $0.closedAt == nil }.map(\.id)
        func close(_ closed: Bool) { for id in others { if var item = model.session(id) { item.closedAt = closed ? .now : nil; model.put(item) } } }
        close(true)
        await ui.settle(0.6)
        await check("one card left on the grid", grid.ids == [only], "\(grid.ids.count) cards")
        func faceClick() async -> Bool {
            guard let card = collection.item(at: IndexPath(item: 0, section: 0))?.view else { return false }
            card.scrollToVisible(card.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
            ui.window.layoutIfNeeded()
            let local = NSPoint(x: Space.md + Metric.faceCard / 2, y: Space.md + Metric.faceCard / 2)
            let point = card.convert(card.isFlipped ? local : NSPoint(x: local.x, y: card.bounds.height - local.y), to: nil)
            let logged = model.ghosttyLog.count
            await ui.click(point)
            await ui.settle(0.3)
            return model.ghosttyLog.count > logged
        }
        model.selectSection(nil)
        collection.deselectAll(nil)
        await ui.settle(0.3)
        let unselected = await faceClick()
        await tableCheck(ui, "the only card's face, unselected, focuses its session", unselected, "\(model.ghosttyLog.suffix(1))")
        grid.collectionView(collection, didSelectItemsAt: [IndexPath(item: 0, section: 0)])
        collection.selectionIndexPaths = [IndexPath(item: 0, section: 0)]
        await ui.settle(0.3)
        let selected = await faceClick()
        await tableCheck(ui, "selected, its face still focuses its session", selected, "\(model.ghosttyLog.suffix(1))")
        close(false)
        model.selectSection(nil)
        await ui.settle(0.4)
    }
}
