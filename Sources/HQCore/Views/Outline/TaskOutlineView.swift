import AppKit
import HQKit
import SwiftUI

/// The outline: top-level tasks sit at the headers' level, titles edit on one click, and the
/// keys a row's title field doesn't take go to the coordinator.
final class TaskOutlineView: NSTableView {
    weak var coordinator: OutlineCoordinator?
    /// It left its window.
    var onLeave: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Where a list's cards end: at the section's edge, as the other sections' cards (no lines, 2026-11-10).
    var cardsRight: CGFloat { bounds.width }

    /// A task's card, in the outline's coordinates: under the row's gap, its edges from the plan.
    func cardFrame(ofRow row: Int) -> NSRect? {
        guard let id = coordinator?.task(atRow: row), let coordinator else { return nil }
        let rect = rect(ofRow: row)
        let edges = coordinator.plan.card(of: id)
        let top = rect.minY + coordinator.gap(of: id)
        return NSRect(x: edges.left, y: top, width: max(cardsRight - edges.left - edges.right, 0), height: max(rect.maxY - top, 0))
    }

    /// Where a card's first line sits, from its top.
    func lineTop(ofRow row: Int) -> CGFloat {
        guard let id = coordinator?.task(atRow: row), let coordinator else { return 0 }
        return TaskCell.lineTop(coordinator.size(of: id))
    }

    /// What a card shows, in the outline's coordinates: its face, its line's controls and what's under it; its padding is
    /// the room from its card's edges (the layout probe, the UI check).
    func contentFrame(ofRow row: Int, layout: Bool = true) -> NSRect? {
        guard let cell = view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell else { return nil }
        if layout { cell.layoutSubtreeIfNeeded() }
        // The zone spans the cell: its links and buttons count, their room kept at rest too.
        let parts = cell.subviews.filter { $0 !== cell.plate && $0 !== cell.zone } + cell.zone.subviews
        var frame = parts.filter { !$0.isHidden && $0.frame.width > 0 }
            .reduce(NSRect.null) { $0.union(convert($1.frame, from: $1.superview)) }
        if let faces = view(atColumn: 0, row: row, makeIfNecessary: false) as? FacesCell {
            if layout { faces.layoutSubtreeIfNeeded() }
            frame = frame.union(convert(faces.faceFrame, from: faces))
        }
        return frame.isNull ? nil : frame
    }

    var probing = false
    let probeOwner = UUID()
    var probed: Set<String> = []
    /// The face, in its slot at the card's left, before the status glyph (2026-11-10).
    func faceFrame(ofRow row: Int) -> NSRect? {
        guard let card = cardFrame(ofRow: row), let coordinator, let id = coordinator.task(atRow: row) else { return nil }
        let size = coordinator.size(of: id)
        return NSRect(x: card.minX + Metric.cardPadding, y: card.minY, width: TaskCell.face(size), height: card.height)
    }

    /// A task's cells sit in its card: the title's cell over all of it, the face's in its slot at the left.
    /// Headers, the filter bar and empty lines span the row, flush with the page.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        let frame = super.frameOfCell(atColumn: column, row: row)
        guard let node = coordinator?.snapshot.row(at: row) else { return frame }
        if node.spans { return NSRect(x: 0, y: frame.minY, width: bounds.width, height: frame.height) }
        guard let card = cardFrame(ofRow: row) else {
            // The new task's card: its plus where a top-level task's glyph sits, its field where the title does.
            if column == 0 { return .zero }
            let x = Metric.cardPadding
            return NSRect(x: x, y: frame.minY, width: max(cardsRight - 2 * x, 0), height: frame.height)
        }
        if column == 0, let face = faceFrame(ofRow: row) { return NSRect(x: face.minX, y: frame.minY, width: face.width, height: frame.height) }
        let pad = Metric.cardPadding
        return NSRect(x: card.minX + pad, y: frame.minY, width: max(card.width - 2 * pad, 0), height: frame.height)
    }

    /// Tasks and the Backlog each sit on a raised card, from the row under their header to their last row: layers under
    /// the rows, so a scroll redraws nothing (T-337).
    lazy var cards: CardsView = {
        let view = CardsView()
        addSubview(view, positioned: .below, relativeTo: nil)
        return view
    }()
    /// The cards as drawn, for the UI test.
    var cardShapes: [CardShape] { cards.shapes }

    /// The selection's ring follows the window becoming key or not.
    private var keyObservers: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            keyObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.placeCards() }
            })
        }
    }

    override func tile() {
        super.tile()
        dropUntrackedRows()
        (superview as? OutlineContainer)?.rowsLaidOut()
        placeCards()
    }

    /// Its container sets its frame: AppKit, which sees the page's scroll view above, sizes it to its rows otherwise.
    override func setFrameSize(_ newSize: NSSize) {
        if let container = superview as? OutlineContainer, newSize != container.bounds.size { return super.setFrameSize(container.bounds.size) }
        super.setFrameSize(newSize)
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(superview is OutlineContainer ? .zero : newOrigin)
    }

    override func layout() {
        super.layout()
        placeCards()
        motion.flush()
        cardsMove = false
        if verifying { checkRowsPlaced() }
    }

    /// Rows slide over their new places, drawn on top (T-954).
    lazy var motion = RowMotion(outline: self)
    /// The rows changed with motion: the cards and trays slide with them until the next layout.
    var cardsMove = false
    /// Rows changed: the next layout checks each is on its place.
    var verifying = false

    /// The cards and trays where the rows are; while the rows move, they slide with them.
    func placeCards() {
        let animated = cardsMove
        if cards.frame != bounds { cards.frame = bounds }
        if subviews.first !== cards { addSubview(cards, positioned: .below, relativeTo: nil) }
        cards.show(storyShapes(), animated: animated)
        probeStories()
        // Each row's selection fills its card.
        // A row's cells come from its row view: asking the outline for a row mid-move throws (T-372, a task moved by keys).
        enumerateAvailableRowViews { rowView, row in
            guard let rowView = rowView as? OutlineRowView else { return }
            guard row >= 0, row < numberOfRows else {
                if !Self.staleRowLogged { AppLog.write("outline: row \(row) of \(numberOfRows) placed while the rows change; skipped", to: "outline.log") }
                Self.staleRowLogged = true
                return
            }
            let task = coordinator?.task(atRow: row)
            let card = cardFrame(ofRow: row).map { rowView.convert($0, from: self) }
            if rowView.card != card { rowView.card = card }
            let radius = task.map { coordinator?.size(of: $0) == .root ? Radius.card : Radius.row } ?? Radius.row
            if rowView.radius != radius { rowView.radius = radius }
            // The task the keys act on, unselected: the hover fill, no ring (2026-11-20, T-708).
            let focused = task != nil && task == coordinator?.focus && hasKeyboard
            if rowView.focused != focused { rowView.focused = focused }
            // A block's header: its tray takes its selection and focus fills, whole.
            let block = task.map { coordinator?.plan.blocks.contains($0) == true } ?? false
            if rowView.block != block { rowView.block = block }
            // The face's column keeps its width as the outline resizes, so AppKit leaves its cell where it was.
            if let faces = rowView.view(atColumn: 0) as? FacesCell {
                let frame = rowView.convert(frameOfCell(atColumn: 0, row: row), from: self)
                if faces.frame != frame { faces.frame = frame }
            }
            // The card's cell is placed here, with its card: the plan (edges, padding) changes without AppKit laying the row out.
            if let cell = rowView.view(atColumn: 1) as? TaskCell {
                let frame = rowView.convert(frameOfCell(atColumn: 1, row: row), from: self)
                if cell.frame != frame { cell.frame = frame }
            }
        }
    }

    /// Row views AppKit no longer tracks go once no change, fold, slide or drag holds them: a row moved half off the window's
    /// edge, its height noted in the same update, leaves its old view behind (T-960).
    func dropUntrackedRows() {
        guard coordinator?.holdsRowViews == false else { return }
        for row in untrackedRowViews { row.removeFromSuperview() }
    }

    /// The rows have the keyboard: a selected card's ring is the accent.
    var hasKeyboard: Bool {
        guard let window, window.isKeyWindow || TestRun.keyWindow else { return false }
        return (window.firstResponder as? NSView).map { $0 === self || $0.isDescendant(of: self) } ?? false
    }

    /// The last row under a task's: its open subtasks', at any depth.
    func lastRow(under row: Int) -> Int {
        guard let coordinator else { return row }
        let depth = coordinator.depth(ofRow: row)
        var last = row
        while last + 1 < numberOfRows, coordinator.depth(ofRow: last + 1) > depth { last += 1 }
        return last
    }

    /// A block's tray, then a card for each task but a block's header, bare on its tray; a selected block's tint and ring right over its tray.
    private func storyShapes() -> [CardShape] {
        guard let coordinator else { return [] }
        let selected = Set(selectedRowIndexes)
        let keyboard = hasKeyboard
        var trays: [CardShape] = []
        var cards: [CardShape] = []
        for row in 0..<numberOfRows {
            guard let id = coordinator.task(atRow: row), let card = cardFrame(ofRow: row) else { continue }
            // A selected card's accent ring, thinner on the ones the focus isn't on among several (T-708); no edge for a
            // state: blocked shows in its glyph (T-1005), doing in its own (2026-11-10).
            let ring: CardShape.Ring? = dropOnto == id ? .drop : selected.contains(row) && keyboard ? (selected.count > 1 && coordinator.focus != id ? .kept : .selected) : nil
            let top = coordinator.plan.depth[id] == 0
            // Raised means now: a backlog or done card is flat (2026-11-16, T-471).
            let status = coordinator.model.task(id)?.status
            let flat = status == .done || status == .backlog
            if coordinator.plan.blocks.contains(id) {
                let pad = top ? Metric.storyTrayPadding : Metric.trayPadding
                let edges = coordinator.plan.tray(of: id)
                // Under its last row, the trays that close there inside it, then its own padding; a folded story's ends with its header.
                let last = lastRow(under: row)
                var bottom = rect(ofRow: last).maxY + (last == row ? 0 : pad)
                var inner = coordinator.task(atRow: last).flatMap(coordinator.model.taskTree.parent(of:))
                while let block = inner, block != id {
                    if coordinator.plan.blocks.contains(block) { bottom += coordinator.plan.depth[block] == 0 ? Metric.storyTrayPadding : Metric.trayPadding }
                    inner = coordinator.model.taskTree.parent(of: block)
                }
                let tray = NSRect(x: edges.left, y: card.minY, width: max(cardsRight - edges.left - edges.right, 0), height: bottom - card.minY)
                trays.append(CardShape(rect: tray, radius: top ? Radius.card : Radius.tray, kind: .tray, key: "tray:\(id)"))
                // A block's header, a story's too, sits bare on its tray (T-991); selected, its tint and ring take the whole
                // tray, open or folded: over its tray, under the cards and trays in it.
                let tint = blockTint(selected: selected.contains(row), focused: coordinator.focus == id && keyboard, keyboard: keyboard)
                guard ring != nil || tint != nil else { continue }
                trays.append(CardShape(rect: tray.insetBy(dx: 2, dy: 2), radius: (top ? Radius.card : Radius.tray) - 2, kind: .selection, ring: ring,
                                       tint: tint, key: "card:\(id)"))
            } else {
                cards.append(CardShape(rect: card, radius: top ? Radius.card : Radius.row, kind: flat ? .flat : .card, ring: ring,
                                       key: "card:\(id)"))
            }
        }
        return trays + cards
    }

    /// A block's fill over its tray, as a card's row has it.
    private func blockTint(selected: Bool, focused: Bool, keyboard: Bool) -> CardShape.Tint? {
        if selected { return keyboard ? .selected : .inactive }
        return focused ? .focus : nil
    }

    /// While a task is dragged over the rows: the card it would drop onto, ringed; the cards hold still (2026-11-10).
    var dropOnto: Int? { didSet { if dropOnto != oldValue { placeCards() } } }
}
