import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Updates

    /// The model changed: structure as a diff with animations, content in place.
    func refresh() { PerfCount.time("outline refresh") { refreshNow() } }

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

    private func refreshNow() {
        // Rows hold still until AppKit ends the drag: it closes the drop gap on the rows it had, after the drop elsewhere
        // and after a refused drag's image slides back, with the button already up (T-353).
        guard dragged.isEmpty else { return holdUntilDragEnds() }
        // Rows still slide from the last change: AppKit would lose a second change over the first and leave rows off their place
        // (T-503). The rows take what changed meanwhile when they land.
        guard sliding == 0 else {
            refreshAfterSlide = true
            return noteSlideChange("a change held")
        }
        // No rows before the outline has its width: they'd be laid out and measured at another.
        guard let outline, !refreshing, width > 0 else { return }
        // Made at another zoom, it's on its way out: its rows hold still in the frame SwiftUI gave them until it goes.
        guard zoom == Zoom.factor else { return }
        refreshing = true
        defer {
            refreshing = false
            settleFocus()
        }
        // Another section took the page's selection: the rows unselect, kept aside for when Tab comes back.
        if root == nil, model.selectedSection != .tasks, !outline.selectedRowIndexes.isEmpty {
            parked = selectedIDs
            parkedFocus = focus
            outline.deselectAll(nil)
        }

        let next = OutlineSnapshot.make(model, root: root)
        slideStarted = false
        landedAtOnce = false
        replan()
        // The first tasks come in one reload, their stories open: row by row, AppKit would leave them shut.
        if outline.numberOfRows == 0 || (!snapshot.hasTasks && next.hasTasks) {
            snapshot = next
            outline.reloadData()
            expandAll()
        } else if next != snapshot {
            apply(next)
        }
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
            let first = snapshot.children(of: .header).lazy.compactMap { kind -> Int? in if case .task(let id) = kind { id } else { nil } }.first
            let back = parked.filter { row(of: $0) >= 0 }
            let kept = parkedFocus
            parked = []
            parkedFocus = nil
            if !back.isEmpty {
                DispatchQueue.main.async { [weak self] in self?.select(back, focus: kept); self?.tookKeyboard() }
            } else if let id = model.focusedTask.flatMap({ row(of: $0) >= 0 ? $0 : nil }) ?? first {
                DispatchQueue.main.async { [weak self] in self?.select(id); self?.tookKeyboard() }
            }
        }
        if let edit = pendingEdit {
            pendingEdit = nil
            let caret = pendingCaret
            pendingCaret = nil
            DispatchQueue.main.async { [weak self] in self?.beginEditing(edit.id, caretAtEnd: edit.caretAtEnd, caret: caret, retry: false) }
        }
        verifyRows()
        outline.placeCards()
        if root == nil, !model.tasks.isEmpty { LaunchLog.mark("tasks") }
        reportHeight()
    }

    /// Reloads that put lost rows back: none in a UI test run.
    static var repairs = 0

    /// The outline shows every row of the snapshot: if AppKit lost one of the changes, a reload puts them back, logged.
    private func verifyRows() {
        guard let outline else { return }
        var expected = 0
        func count(_ parent: OutlineNode.Kind?) {
            for child in snapshot.children(of: parent) {
                expected += 1
                if snapshot.children[child] != nil, outline.isItemExpanded(node(child)) { count(child) }
            }
        }
        count(nil)
        // A task with subtasks to show that AppKit shows closed, without them: opened again, logged.
        let shut = snapshot.expandable.filter { id in row(of: id) >= 0 && !outline.isItemExpanded(node(.task(id))) }
        if !shut.isEmpty {
            Self.repairs += 1
            AppLog.write("outline: \(shut.sorted().map { "T-\($0)" }.joined(separator: ", ")) open in the model, shut in the outline; reloaded", to: "outline.log")
            for id in shut {
                outline.reloadItem(node(.task(id)), reloadChildren: true)
                outline.expandItem(node(.task(id)))
            }
            return
        }
        guard expected != outline.numberOfRows else { return }
        Self.repairs += 1
        AppLog.write("outline: \(outline.numberOfRows) rows for \(expected) in the snapshot, editing \(String(describing: editingTitle)); reloaded",
                     to: "outline.log")
        outline.reloadData()
        expandAll()
    }

    /// Applies the new snapshot as removals, moves and inserts, so rows animate and the one being
    /// edited keeps its field editor.
    private func apply(_ next: OutlineSnapshot) {
        guard let outline else { return }
        let old = snapshot
        snapshot = next
        // What the outline shows now: the children of the root, the headers and open tasks.
        func loaded(_ parent: OutlineNode.Kind?) -> Bool {
            guard let parent else { return true }
            if case .header = parent { return true }
            return outline.isItemExpanded(node(parent))
        }
        var current: [OutlineNode.Kind?: [OutlineNode.Kind]] = [:]
        for (parent, children) in old.children where loaded(parent) { current[parent] = children }
        let wanted = Set(next.children.values.flatMap { $0 })
        // Many rows at once, as a search keystroke does: they change in place, with no fades.
        let shown = Set(current.values.flatMap { $0 })
        let incoming = Set(next.children.filter { loaded($0.key) }.values.flatMap { $0 })
        let changed = shown.symmetricDifference(incoming).count
        // A move by keys lands at once, as a drop: no slide for the next press to come over (Co, 2026-11-16, T-514).
        let byKeys = model.keyMoves != keyMovesSeen
        keyMovesSeen = model.keyMoves
        landedAtOnce = landing || byKeys
        let still = changed > 24 || landedAtOnce || !onScreen
        landing = false
        slideStarted = !still && (changed > 0 || old.children != next.children)
        let effect: NSTableView.AnimationOptions = still ? [] : .effectFade
        let selection = captureSelection()
        // Most rows at once (a search keystroke over hundreds of tasks): one reload costs less than each row in turn.
        if changed > 150, editingTitle == nil, model.editingDescription == nil {
            outline.reloadData()
            expandAll()
            if let selection { restore(selection) }
            return
        }
        changingRows = true
        Motion.appKit(still: still) { applyRows(old: old, next: next, current: &current, wanted: wanted, effect: effect) }
        changingRows = false
        if slideStarted {
            noteSlideChange(Self.rowChange(added: incoming.subtracting(shown), gone: shown.subtracting(incoming)))
            slide()
        }
        // Folded tasks whose subtasks changed, and tasks that just got subtasks.
        for id in next.expandable where !outline.isItemExpanded(node(.task(id))) {
            if old.children[.task(id)] != next.children[.task(id)] { outline.reloadItem(node(.task(id)), reloadChildren: true) }
        }
        // Tasks whose last shown subtask went: their disclosure goes.
        for id in old.expandable.subtracting(next.expandable) where outline.row(forItem: node(.task(id))) >= 0 {
            outline.reloadItem(node(.task(id)), reloadChildren: true)
        }
        expandAll()
        if let selection { restore(selection) }
    }

    private func applyRows(old: OutlineSnapshot, next: OutlineSnapshot, current: inout [OutlineNode.Kind?: [OutlineNode.Kind]],
                           wanted: Set<OutlineNode.Kind>, effect: NSTableView.AnimationOptions) {
        guard let outline else { return }
        func loaded(_ parent: OutlineNode.Kind?) -> Bool {
            guard let parent else { return true }
            if case .header = parent { return true }
            return outline.isItemExpanded(node(parent))
        }
        outline.beginUpdates()
        // Rows that are gone.
        for (parent, children) in current {
            let gone = IndexSet(children.indices.filter { !wanted.contains(children[$0]) })
            guard !gone.isEmpty else { continue }
            outline.removeItems(at: gone, inParent: parent.map(node), withAnimation: effect)
            current[parent] = children.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
        }
        // Parents in outline order, each child moved or inserted into place.
        var order: [OutlineNode.Kind?] = [nil]
        var index = 0
        while index < order.count {
            for child in next.children(of: order[index]) where next.children[child] != nil { order.append(child) }
            index += 1
        }
        for parent in order where loaded(parent) || current[parent] != nil {
            let target = next.children(of: parent)
            var list = current[parent] ?? []
            for (position, child) in target.enumerated() {
                if position < list.count, list[position] == child { continue }
                if let from = list.firstIndex(of: child) {
                    outline.moveItem(at: from, inParent: parent.map(node), to: position, inParent: parent.map(node))
                    list.remove(at: from)
                    list.insert(child, at: min(position, list.count))
                } else if let (source, from) = current.first(where: { $0.key != parent && $0.value.contains(child) }).map({ ($0.key, $0.value.firstIndex(of: child)!) }) {
                    outline.moveItem(at: from, inParent: source.map(node), to: position, inParent: parent.map(node))
                    current[source]?.remove(at: from)
                    list.insert(child, at: min(position, list.count))
                } else {
                    outline.insertItems(at: IndexSet(integer: position), inParent: parent.map(node), withAnimation: effect)
                    list.insert(child, at: min(position, list.count))
                }
                current[parent] = list
            }
            // Children moved under a folded task: they leave this parent.
            if list.count > target.count {
                outline.removeItems(at: IndexSet(integersIn: target.count..<list.count), inParent: parent.map(node), withAnimation: effect)
                list.removeLast(list.count - target.count)
            }
            current[parent] = list
        }
        // The heights change in the same update as the rows: a second update of the rows sliding left a row view behind (T-807).
        outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows))
        outline.endUpdates()
    }

    /// Opens what the user left open; folds what they folded.
    func expandAll() {
        guard let outline else { return }
        if root != nil { return expandOpen(snapshot.children(of: nil)) }
        outline.expandItem(node(.header))
        expandOpen(snapshot.children(of: .header))
    }

    /// These tasks and their subtasks, open: a folded task's snapshot holds only the subtasks it still shows.
    func expandOpen(_ kinds: [OutlineNode.Kind]) {
        guard let outline else { return }
        var queue = kinds
        while let kind = queue.popLast() {
            guard case .task(let id) = kind, snapshot.expandable.contains(id) else { continue }
            if !outline.isItemExpanded(node(kind)) { outline.expandItem(node(kind)) }
            queue.append(contentsOf: snapshot.children(of: kind))
        }
    }

    /// Every row view the outline keeps, in view or not, shows the model as it is now, except a title being edited.
    func refreshVisibleCells() {
        guard let outline else { return }
        var rows: [Int] = []
        outline.enumerateAvailableRowViews { _, row in rows.append(row) }
        for row in rows where row >= 0 && row < outline.numberOfRows { configure(row: row) }
    }

    private func configure(row: Int) {
        guard let outline, let node = outline.item(atRow: row) as? OutlineNode else { return }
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

    /// A task's face, on its card's first line.
    func dress(_ faces: FacesCell, _ id: Int) {
        faces.gap = gap(of: id)
        faces.lineTop = TaskCell.lineTop(size(of: id))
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
