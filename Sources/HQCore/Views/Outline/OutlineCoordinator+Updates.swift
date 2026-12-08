import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Updates

    /// The window shows on screen: a locked screen or a covered window draws no motion, so its rows take none (T-534).
    var onScreen: Bool { outline?.window?.occlusionState.contains(.visible) == true }

    /// Structure as a diff with animations, content in place: now, and again once a turn after anything it read changed
    /// (`follow`).
    func refresh() { follow.run() }

    static let updatesPerTurn = 12

    /// SwiftUI's update: a refresh now, or past `updatesPerTurn` in one turn one refresh in the next, logged.
    func update() {
        updates += 1
        if updates == 1 { DispatchQueue.main.async { [weak self] in self?.updates = 0 } }
        if updates <= Self.updatesPerTurn { return refresh() }
        guard updates == Self.updatesPerTurn + 1 else { return }
        AppLog.write("outline: \(Self.updatesPerTurn) updates in one turn, the next one waits", to: "outline.log")
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    func refreshNow() {
        // Rows hold still until AppKit ends the drag: it closes the drop gap on the rows it had, after the drop elsewhere
        // and after a refused drag's image slides back, with the button already up (T-353).
        guard !dragHold.held else { return }
        // No rows before the outline has its width: they'd be laid out and measured at another.
        guard let outline, !refreshing, width > 0 else { return }
        // Made at another zoom or theme, it's on its way out: its rows hold still in the frame SwiftUI gave them until it goes.
        guard typeKey == TypeKey.current else { return }
        refreshing = true
        defer {
            refreshing = false
            settleFocus()
        }
        // Another section took the page's selection: the rows unselect, kept aside for when Tab comes back.
        if root == nil, model.selectedSection != .tasks, !outline.selectedRowIndexes.isEmpty {
            model.parkedTasks = (selectedIDs, focus)
            outline.deselectAll(nil)
        }

        let next = OutlineSnapshot.make(model, root: root)
        rowsMove = false
        landedAtOnce = false
        // Where the rows are before the change: they slide from there once it landed (RowMotion).
        let tops = onScreen && !Motion.still && outline.numberOfRows > 0 && (next != snapshot || remeasure) ? outline.motion.tops() : nil
        if outline.numberOfRows == 0 {
            snapshot = next
            outline.reloadData()
        } else if next != snapshot {
            apply(next)
        }
        replan()
        outline.dropUntrackedRows()
        refreshVisibleCells()
        if remeasure {
            remeasure = false
            noteAllHeights()
        } else {
            noteDescriptionHeights()
        }
        // A row or title to take the keyboard: the task window's outline while it's open and shows that task, else the page's
        // once no window is over it.
        if let focus = model.outlineFocus, inFront, root == nil || row(of: focus.task) >= 0 {
            model.outlineFocus = nil
            DispatchQueue.main.async { [weak self] in self?.take(focus) }
        }
        if root == nil, model.sectionFocus == .tasks {
            model.sectionFocus = nil
            let first = snapshot.children(of: .header).lazy.compactMap(\.task).first
            let back = model.parkedTasks.ids.filter { row(of: $0) >= 0 }
            let kept = model.parkedTasks.focus
            model.parkedTasks = ([], nil)
            if !back.isEmpty {
                DispatchQueue.main.async { [weak self] in self?.select(back, focus: kept); self?.tookKeyboard() }
            } else if let id = model.focusedTask.flatMap({ row(of: $0) >= 0 ? $0 : nil }) ?? first {
                DispatchQueue.main.async { [weak self] in self?.select([id]); self?.tookKeyboard() }
            }
        }
        if let edit = pendingEdit {
            pendingEdit = nil
            let caret = pendingCaret
            pendingCaret = nil
            DispatchQueue.main.async { [weak self] in self?.beginEditing(edit.id, caretAtEnd: edit.caretAtEnd, caret: caret, retry: false) }
        }
        outline.placeCards()
        if let tops, rowsMove { outline.motion.schedule(from: tops) }
        outline.verifyAtLayout()
        if root == nil, !model.tasks.isEmpty { LaunchLog.mark("tasks") }
        reportHeight()
    }

    /// Reloads that put lost rows back: none in a UI test run.
    static var repairs = 0

    /// Rows found off their place or missing after a change: reloaded, logged with what was off.
    func putBack(_ broken: [String]) {
        guard let outline, !outline.brokenRows().isEmpty else { return }
        Self.repairs += 1
        let selection = captureSelection()
        outline.reloadData()
        if let selection { restore(selection) }
        outline.placeCards()
        let outcome = outline.brokenRows().isEmpty ? "reloaded" : "still off"
        AppLog.write("outline: rows off their place after a change: \(broken.prefix(2).joined(separator: "; ")); \(outcome)", to: "outline.log")
    }

    /// Applies the new snapshot's rows as removals, moves and inserts by id, at once: the one being edited keeps its field
    /// editor, and the rows slide from where they were over their new places (RowMotion, T-954).
    private func apply(_ next: OutlineSnapshot) {
        guard let outline else { return }
        // Read on the rows as the table has them, before they change.
        let selection = captureSelection()
        let old = snapshot
        snapshot = next
        let shown = Set(old.rows), incoming = Set(next.rows)
        let changed = shown.symmetricDifference(incoming).count
        // A move by keys lands at once, as a drop: the next press finds it there (Co, 2026-11-16, T-514; kept 2026-12-04, T-954).
        let byKeys = model.keyMoves != keyMovesSeen
        keyMovesSeen = model.keyMoves
        landedAtOnce = landing || byKeys
        // Many rows at once, as a search keystroke does: they change in place, with no motion.
        let still = changed > 24 || landedAtOnce || !onScreen
        landing = false
        let moved = old.rows != next.rows || old.children != next.children
        rowsMove = !still && moved
        // Rows that land at once take no motion from a change before them in this turn.
        if still, moved { outline.motion.cancel() }
        // Most rows at once (a search keystroke over hundreds of tasks): one reload costs less than each row in turn.
        if changed > 150, editingTitle == nil, model.editingDescription == nil {
            rowsMove = false
            outline.motion.cancel()
            outline.reloadData()
            if let selection { restore(selection) }
            return
        }
        outline.cardsMove = rowsMove
        changingRows = true
        selectionChangedMidChange = false
        if rowsMove { outline.motion.leave(shown.subtracting(incoming)) }
        Motion.appKit(still: true) { applyRows(from: old.rows, to: next.rows) }
        changingRows = false
        if let selection { restore(selection) }
        if selectionChangedMidChange {
            selectionChangedMidChange = false
            noteSelection()
        }
    }

    /// The table's rows from one list to the other: those gone removed, then each row moved or inserted into its place.
    private func applyRows(from old: [OutlineRow], to next: [OutlineRow]) {
        guard let outline else { return }
        let wanted = Set(next)
        outline.beginUpdates()
        let gone = IndexSet(old.indices.filter { !wanted.contains(old[$0]) })
        if !gone.isEmpty { outline.removeRows(at: gone, withAnimation: []) }
        var list = old.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
        var at = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1, $0) })
        for (position, row) in next.enumerated() {
            if position < list.count, list[position] == row { continue }
            if let from = at[row] {
                outline.moveRow(at: from, to: position)
                list.remove(at: from)
                list.insert(row, at: position)
            } else {
                outline.insertRows(at: IndexSet(integer: position), withAnimation: [])
                list.insert(row, at: position)
            }
            // The rows between the two places shifted by one.
            for index in position..<list.count { at[list[index]] = index }
        }
        // The heights change in the same update as the rows: a second update of the rows sliding left a row view behind (T-807).
        outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows))
        outline.endUpdates()
    }

    /// Every row view the outline keeps, in view or not, shows the model as it is now, except a title being edited.
    func refreshVisibleCells() {
        guard let outline else { return }
        var rows: [Int] = []
        outline.enumerateAvailableRowViews { _, row in rows.append(row) }
        for row in rows where row >= 0 && row < outline.numberOfRows { configure(row: row) }
    }

    private func configure(row: Int) {
        guard let outline, let node = snapshot.row(at: row) else { return }
        let gap = node.task.map(gap(of:)) ?? 0
        (outline.rowView(atRow: row, makeIfNecessary: false) as? OutlineRowView)?.gap = gap
        if let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell, let id = node.task {
            dress(cell, id)
        } else if let cell = outline.view(atColumn: node.spans ? 0 : 1, row: row, makeIfNecessary: false) as? HostCell {
            show(node, in: cell)
        }
        if let faces = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? FacesCell, let id = node.task {
            dress(faces, id)
        }
    }

    /// A task's card: under its gap, its end left for its face and its chevron.
    func dress(_ cell: TaskCell, _ id: Int) {
        cell.gap = gap(of: id)
        cell.expandable = snapshot.foldable.contains(id)
        cell.open = snapshot.expandable.contains(id)
        cell.filterable = root == nil && snapshot.stories.contains(id)
        cell.show(model: model, id: id, coordinator: self)
    }

    /// A task's face: beside a header's two lines, on a subtask's line.
    func dress(_ faces: FacesCell, _ id: Int) {
        faces.gap = gap(of: id)
        faces.size = size(of: id)
        faces.show(model: model, id: id)
    }

    /// The rows' height goes to SwiftUI now, and again once row animations end.
    func reportHeight() {
        guard let container else { return }
        let height = container.contentHeight
        reports += 1
        let report = reports
        DispatchQueue.main.async { [weak self] in
            self?.onHeight(height)
            // Once the page laid out again, the container holds its rows; a defect if not, logged (no repair).
            // A later report means rows SwiftUI may not have had yet: that report's check judges them.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, report == reports, let container = self.container, container.window != nil else { return }
                guard let defect = OutlineContainer.defect(container: container.frame, outline: container.outline.frame, rows: container.contentHeight)
                else { return }
                AppLog.write("outline: \(defect)", to: "outline.log")
            }
        }
    }
}
