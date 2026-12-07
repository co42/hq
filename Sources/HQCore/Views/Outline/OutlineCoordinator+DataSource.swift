import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Data source

    func numberOfRows(in tableView: NSTableView) -> Int { snapshot.rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { snapshot.row(at: row)?.spans ?? false }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch snapshot.row(at: row) {
        case .header: headerAlone ? Metric.outlineHeaderBar : Metric.outlineHeader
        case .loading: Metric.outlineEmpty
        case .task(let id): gap(of: id) + height(of: id)
        case nil: Metric.outlineRow
        }
    }

    // MARK: Views

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = tableView.makeView(withIdentifier: OutlineRowView.id, owner: nil) as? OutlineRowView ?? OutlineRowView()
        view.identifier = OutlineRowView.id
        RowMotion.stop(view)
        let task = snapshot.row(at: row)?.task
        view.gap = task.map(gap(of:)) ?? 0
        return view
    }

    /// A cell the table makes as rows come into view: what it reads, the refresh follows (`Tracked.track`).
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let kind = snapshot.row(at: row) else { return nil }
        if kind.spans {
            let cell = hostCells[kind] ?? HostCell()
            hostCells[kind] = cell
            follow.track { show(kind, in: cell) }
            return cell
        }
        switch (tableColumn?.identifier, kind) {
        case (Self.facesColumn, .task(let id)):
            let cell = tableView.makeView(withIdentifier: FacesCell.id, owner: nil) as? FacesCell ?? FacesCell()
            follow.track { dress(cell, id) }
            return cell
        case (Self.mainColumn, .task(let id)):
            let cell = tableView.makeView(withIdentifier: TaskCell.id, owner: nil) as? TaskCell ?? TaskCell()
            follow.track { dress(cell, id) }
            return cell
        default:
            return nil
        }
    }

    func show(_ kind: OutlineRow, in cell: HostCell) {
        switch kind {
        case .header: cell.show("header") { AnyView(Color.clear) } // The section draws its header over this row.
        case .loading:
            let title = model.loadingTitle("tasks")
            cell.show(title) {
                AnyView(LoadingLine(title: title)
                    .uiTestAnchor("tasks-loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.leading, Metric.cardPadding + TaskCell.titleX(.root)))
            }
        case .task: break
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { snapshot.row(at: row)?.task != nil }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // Mid-change the table's rows are neither the old ones nor the new: the change notes the selection once done.
        guard !changingRows else { return selectionChangedMidChange = true }
        noteSelection()
    }

    /// The selection changed: the focus, the page's selected tasks and the cards follow.
    func noteSelection() {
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
        let selected = selectedIDs
        if model.selectedTasks != selected { model.selectedTasks = selected }
        noteFocus()
        // A chip under a row unselects when the rows change; a click on a chip selects it again after.
        if model.modal == nil, model.selectedItem.flatMap(AppModel.section(ofItem:)) == .tasks { model.selectedItem = nil }
        if !selected.isEmpty { model.selectSection(.tasks) }
        // The selected cards take their ring.
        outline.placeCards()
    }

    /// Every row's height noted again, at once: a refresh's rows slide over them as they slide over its moves (RowMotion).
    func noteAllHeights() {
        guard let outline else { return }
        if !landedAtOnce, onScreen { rowsMove = true }
        outline.cardsMove = rowsMove
        Motion.appKit(still: true) { outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows)) }
    }
}
