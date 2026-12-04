import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Data source

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        snapshot.children(of: kind(item)).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        node(snapshot.children(of: kind(item))[index])
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        switch kind(item) {
        case .header: true
        case .task(let id): snapshot.expandable.contains(id)
        default: false
        }
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? OutlineNode)?.spans ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        switch kind(item) {
        case .header: headerAlone ? Metric.outlineHeader - Space.md : Metric.outlineHeader
        case .loading: Metric.outlineEmpty
        case .task(let id): gap(of: id) + height(of: id)
        case nil: Metric.outlineRow
        }
    }

    // MARK: Views

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = outlineView.makeView(withIdentifier: OutlineRowView.id, owner: nil) as? OutlineRowView ?? OutlineRowView()
        row.identifier = OutlineRowView.id
        row.gap = (item as? OutlineNode)?.task.map(gap(of:)) ?? 0
        let task = (item as? OutlineNode)?.task
        row.alphaValue = task.map { outline?.lit?.contains($0) == false } == true ? Motion.dimmedOpacity : 1
        return row
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? OutlineNode else { return nil }
        if node.spans {
            let cell = hostCells[node.kind] ?? HostCell()
            hostCells[node.kind] = cell
            show(node, in: cell)
            return cell
        }
        switch (tableColumn?.identifier, node.kind) {
        case (Self.facesColumn, .task(let id)):
            let cell = outlineView.makeView(withIdentifier: FacesCell.id, owner: nil) as? FacesCell ?? FacesCell()
            dress(cell, id)
            return cell
        case (Self.mainColumn, .task(let id)):
            let cell = outlineView.makeView(withIdentifier: TaskCell.id, owner: nil) as? TaskCell ?? TaskCell()
            dress(cell, id)
            return cell
        default:
            return nil
        }
    }

    func show(_ node: OutlineNode, in cell: HostCell) {
        switch node.kind {
        case .header: cell.show("header") { AnyView(Color.clear) } // The section draws its header over this row.
        case .loading:
            let title = model.loadingTitle("tasks")
            cell.show(title) {
                AnyView(LoadingLine(title: title)
                    .uiTestAnchor("tasks-loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.leading, Metric.bigCardPadding + TaskCell.titleX))
            }
        case .task: break
        }
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? OutlineNode)?.task != nil
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard let outline else { return }
        // Back to one task, or a focus among several that still shows (2026-11-20, T-568); an update settles it once done (T-712).
        if !holdingFocus, !refreshing {
            if outline.selectedRowIndexes.count <= 1 { focus = nil }
            else if focus.map({ row(of: $0) < 0 }) ?? true { focus = task(atRow: outline.selectedRow) }
        }
        // A task's window: the selection is its own, the page's stays.
        if root != nil {
            outline.placeCards()
            return
        }
        let selected = outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? OutlineNode)?.task }
        if model.selectedTasks != selected { model.selectedTasks = selected }
        noteFocus()
        // A chip under a row unselects when the rows change; a click on a chip selects it again after.
        if model.modal == nil, model.selectedItem.flatMap(AppModel.section(ofItem:)) == .tasks { model.selectedItem = nil }
        if !selected.isEmpty { model.selectSection(.tasks) }
        // The selected cards take their ring; what isn't related to them fades.
        outline.placeCards()
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !refreshing, let id = ((notification.userInfo?["NSObject"]) as? OutlineNode)?.task else { return }
        // Not the outline's own expand: all its subtasks.
        model.setFold(id, .all)
        // AppKit loads its subtasks folded: the ones the user left open open again.
        refreshing = true
        defer {
            refreshing = false
            settleFocus()
        }
        expandOpen(snapshot.children(of: .task(id)))
        replanRows()
    }

    /// A task opened or folded: its tray comes or goes, the gaps around it change.
    private func replanRows() {
        noteSlideChange("a fold")
        replan()
        guard remeasure, let outline else { return }
        remeasure = false
        // The cards and trays slide with the rows AppKit animates.
        outline.placeCards(animated: noteAllHeights())
        reportHeight()
    }

    /// Every row's height noted again: sliding with this refresh's moves, or alone when nothing slides, at once while
    /// rows still slide (T-503). Returns whether it animates.
    @discardableResult
    func noteAllHeights() -> Bool {
        guard let outline else { return false }
        let animated = slideStarted || (sliding == 0 && !landedAtOnce && onScreen)
        Motion.appKit(still: !animated) { outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows)) }
        noteSlideChange(animated ? "heights" : "heights at once")
        if animated { slide() }
        return animated
    }

    func outlineViewItemWillExpand(_ notification: Notification) {
        if !refreshing { outline?.slideCards() }
    }

    func outlineViewItemWillCollapse(_ notification: Notification) {
        guard let outline, let item = notification.userInfo?["NSObject"] as? OutlineNode else { return }
        if !refreshing { outline.slideCards() }
        foldingSelection = outline.selectedRowIndexes.contains { row in
            var parent = outline.parent(forItem: outline.item(atRow: row))
            while let node = parent as? OutlineNode {
                if node === item { return true }
                parent = outline.parent(forItem: node)
            }
            return false
        }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let item = notification.userInfo?["NSObject"] as? OutlineNode, let id = item.task else { return }
        if foldingSelection {
            foldingSelection = false
            select(id, keyboard: outlineHasResponder)
        }
        guard !refreshing else { return }
        model.setFold(id, .hidden)
        replanRows()
    }
}
