import AppKit
import HQKit
import SwiftUI

// MARK: Container

/// Holds the outline; its height goes to SwiftUI through the coordinator.
final class OutlineContainer: NSView {
    let outline = TaskOutlineView()

    init(coordinator: OutlineCoordinator) {
        super.init(frame: .zero)
        let faces = NSTableColumn(identifier: OutlineCoordinator.facesColumn)
        faces.width = Metric.facesColumn
        faces.minWidth = faces.width
        faces.maxWidth = faces.width
        faces.resizingMask = []
        let main = NSTableColumn(identifier: OutlineCoordinator.mainColumn)
        main.resizingMask = .autoresizingMask
        outline.addTableColumn(faces)
        outline.addTableColumn(main)
        outline.outlineTableColumn = main
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.headerView = nil
        outline.style = .plain
        outline.backgroundColor = .clear
        outline.intercellSpacing = .zero
        outline.indentationPerLevel = Metric.subtaskIndent
        outline.indentationMarkerFollowsCell = true
        outline.autoresizesOutlineColumn = false
        outline.floatsGroupRows = false
        // ⌘-click adds or removes a task, ⇧-click selects a range (2026-11-20, T-568).
        outline.allowsMultipleSelection = true
        outline.allowsEmptySelection = true
        outline.selectionHighlightStyle = .regular
        outline.focusRingType = .none
        outline.usesAutomaticRowHeights = false
        outline.registerForDraggedTypes([DragItem.taskType, DragItem.itemType])
        outline.setDraggingSourceOperationMask([.move, .link], forLocal: true)
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        // The cards hold still under a drag: a line shows where it lands, a ring the card it drops onto (2026-11-10).
        outline.draggingDestinationFeedbackStyle = .none
        outline.dataSource = coordinator
        outline.delegate = coordinator
        outline.coordinator = coordinator
        outline.target = coordinator
        outline.doubleAction = #selector(OutlineCoordinator.doubleClicked(_:))
        addSubview(outline)
    }

    required init?(coder: NSCoder) { fatalError() }

    // AppKit reads it off the main thread while a drag of several items starts.
    nonisolated override var isFlipped: Bool { true }

    // The outline fills the container: rows outside its frame take no clicks.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fill()
    }

    override func layout() {
        super.layout()
        fill()
    }

    func fill() {
        if outline.frame != bounds { outline.frame = bounds }
    }

    /// The rows' height, whatever the frame is now.
    var contentHeight: CGFloat {
        let rows = outline.numberOfRows
        guard rows > 0 else { return 0 }
        // The trays that close after the last task add their padding.
        let trailing = outline.coordinator?.plan.trailing ?? 0
        return outline.rect(ofRow: rows - 1).maxY + trailing
    }

    /// What's wrong when the container doesn't hold its rows, or the outline doesn't fill it; nil when they're apart by
    /// less than a point: SwiftUI rounds the container to the screen's pixels, and a zoom makes rows fractions of a point.
    static func defect(container: NSRect, outline: NSRect, rows: CGFloat) -> String? {
        let apart = [rows - container.height, abs(outline.width - container.width), abs(outline.height - container.height), abs(outline.minX), abs(outline.minY)]
        guard apart.contains(where: { $0 >= 1 }) else { return nil }
        let size = { (rect: NSRect) in String(format: "%.2f × %.2f at %.2f, %.2f", rect.width, rect.height, rect.minX, rect.minY) }
        return "container \(size(container)), outline \(size(outline)), rows \(String(format: "%.2f", rows))"
    }

    /// The page sizes the container from its rows: told the moment AppKit lays them out (`tile`).
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: contentHeight) }
    private var reported: CGFloat = -1
    var onRows: () -> Void = {}

    func rowsLaidOut() {
        let height = contentHeight
        guard height != reported else { return }
        reported = height
        invalidateIntrinsicContentSize()
        onRows()
    }
}
