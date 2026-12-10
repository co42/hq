import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// Lets one event through, so AppKit closes the open Undo group as after any click or key:
    /// direct calls come with no events, and closing AppKit's group by hand makes it throw later.
    static func endUndoGroup(_ model: AppModel) async {
        // Waits for that event to pass, then for the end of its run loop turn, which closes the group (T-1037).
        final class Seen { var passed = false }
        let seen = Seen(), tag = Int.random(in: 1..<Int(Int32.max))
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .applicationDefined) { event in
            if event.data1 == tag { seen.passed = true }
            return event
        }
        defer { monitor.map(NSEvent.removeMonitor) }
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, subtype: 0, data1: tag, data2: 0) {
            NSApp.postEvent(event, atStart: false)
        }
        for _ in 0..<50 where !seen.passed { try? await Task.sleep(for: .milliseconds(2)) }
        try? await Task.sleep(for: .milliseconds(5))
    }

    /// The large seed (500 tasks, 30 sessions), with notes so vault rescans keep its tasks.
    static func seedLarge(_ model: AppModel) {
        SeedData.fillLarge(model, now: .now)
        guard let vault = model.vault else { return }
        var tasks = model.tasks
        for index in tasks.indices where tasks[index].path == nil {
            tasks[index].path = vault.tasksDirectory.appending(path: "T-\(tasks[index].id).md").path
            try? vault.save(tasks[index])
        }
        model.tasks = tasks
    }

    /// The grid's validateDrop, with its in-out arguments kept valid for the call.
    static func validate(_ coordinator: SessionGrid.Coordinator, _ collection: NSCollectionView, _ info: FakeDrag, item: Int,
                         operation: NSCollectionView.DropOperation) -> (NSDragOperation, NSCollectionView.DropOperation) {
        var path = NSIndexPath(forItem: item, inSection: 0)
        var op = operation
        let result = withUnsafeMutablePointer(to: &path) { pathPointer in
            withUnsafeMutablePointer(to: &op) { opPointer in
                coordinator.collectionView(collection, validateDrop: info, proposedIndexPath: AutoreleasingUnsafeMutablePointer(pathPointer),
                                           dropOperation: opPointer)
            }
        }
        return (result, op)
    }

    // MARK: Outline keys

    /// The top-level tasks out of the backlog, in order: what makeTree's checks compare.
    static func tops(_ model: AppModel) -> [Int] {
        model.taskTree.top().filter { model.task($0)?.status != .backlog }
    }

    /// Tasks: A (A1, A2), B, C; then E, D in the backlog. The test vault's earlier notes go first, so a rescan can't bring them back.
    static func makeTree(_ model: AppModel) async -> [String: Int] {
        for task in model.tasks { if let path = task.path { try? FileManager.default.removeItem(atPath: path) } }
        model.tasks = []
        var ids: [String: Int] = [:]
        // A new task goes first: added from the last up.
        for title in ["D", "E"] { ids[title] = model.addTask(status: .backlog, title: title)?.id }
        for title in ["C", "B", "A"] { ids[title] = model.addTask(status: .todo, title: title)?.id }
        if let a = ids["A"] {
            ids["A1"] = model.addSubtask(to: a, title: "A1")?.id
            ids["A2"] = model.addSubtask(to: a, title: "A2")?.id
        }
        await endUndoGroup(model)
        return ids
    }
}

/// A drag that never left HQ: the drop code reads only its pasteboard and source.
final class FakeDrag: NSObject, NSDraggingInfo {
    private let pasteboard = NSPasteboard(name: NSPasteboard.Name("HQ-uitest-\(UUID().uuidString)"))
    private let source: Any?
    /// Where the pointer is, in window coordinates.
    private let location: NSPoint

    init(tasks: [Int] = [], session: String? = nil, item key: String? = nil, source: Any?, at location: NSPoint = .zero) {
        self.source = source
        self.location = location
        super.init()
        pasteboard.clearContents()
        var items: [NSPasteboardItem] = tasks.map { id in
            let item = NSPasteboardItem()
            item.setString("\(id)", forType: DragItem.taskType)
            return item
        }
        if let key {
            let item = NSPasteboardItem()
            item.setData(Data(key.utf8), forType: DragItem.itemType)
            items.append(item)
        }
        if let session {
            let item = NSPasteboardItem()
            item.setString(session, forType: DragItem.sessionType)
            items.append(item)
        }
        pasteboard.writeObjects(items)
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint { location }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

extension Driver {
    /// The menu bar's items with these titles: each one's key and whether it's on.
    func menuKeys(_ titles: String...) -> String {
        func walk(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { [$0] + ($0.submenu.map(walk) ?? []) } }
        let items = NSApp.mainMenu.map(walk) ?? []
        return titles.map { title in
            items.first { $0.title == title }.map { "\(title) [\($0.keyEquivalent)] \($0.isEnabled ? "on" : "off")" } ?? "\(title) missing"
        }.joined(separator: ", ")
    }

    func find<T: NSView>(_ type: T.Type) -> T? {
        func search(_ view: NSView) -> T? {
            if let match = view as? T { return match }
            for child in view.subviews { if let match = search(child) { return match } }
            return nil
        }
        return window.contentView.flatMap(search)
    }

    func findAll<T: NSView>(_ type: T.Type) -> [T] {
        func search(_ view: NSView) -> [T] {
            ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap(search)
        }
        return window.contentView.map(search) ?? []
    }

    /// The middle of a card, in window coordinates, scrolled into view.
    func cardPoint(_ id: String) -> NSPoint? {
        guard let collection = find(SessionGrid.CardCollection.self),
              let coordinator = collection.delegate as? SessionGrid.Coordinator,
              let index = coordinator.ids.firstIndex(of: id),
              let item = collection.item(at: IndexPath(item: index, section: 0)) else { return nil }
        item.view.scrollToVisible(item.view.bounds)
        let frame = item.view.convert(item.view.bounds, to: nil)
        return NSPoint(x: frame.minX + frame.width * 0.4, y: frame.midY)
    }

    /// The page's spots with nothing on them, each scrolled clear of the toolbar when asked for, in window coordinates.
    func emptySpots(_ collection: NSCollectionView) -> [(String, () -> NSPoint?)] {
        func card(_ index: Int) -> NSRect? {
            guard index < collection.numberOfItems(inSection: 0), let view = collection.item(at: IndexPath(item: index, section: 0))?.view else { return nil }
            view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
            window.layoutIfNeeded()
            return view.convert(view.bounds, to: nil)
        }
        return [
            ("Sessions' header, between its title and its buttons", {
                guard let buttons = self.anchor("roles-button") else { return nil }
                return NSPoint(x: buttons.x - Space.xxl - Metric.headerControl, y: buttons.y)
            }),
            ("the page's margin", {
                guard let first = card(0), let column = self.anchorFrame("page-column"), column.minX >= Space.md else { return nil }
                return NSPoint(x: column.minX / 2, y: first.midY)
            }),
            ("between two cards", {
                guard let first = card(0), let next = card(1) else { return nil }
                return next.minX > first.maxX ? NSPoint(x: (first.maxX + next.minX) / 2, y: first.midY) : NSPoint(x: first.midX, y: (first.minY + next.maxY) / 2)
            }),
            ("between Sessions and Pull Requests", {
                guard card(collection.numberOfItems(inSection: 0) - 1) != nil else { return nil }
                let grid = collection.convert(collection.bounds, to: nil)
                return NSPoint(x: grid.midX, y: grid.minY - (Space.xxl + Space.xs) / 2)
            }),
        ]
    }

    /// What a click at a page point lands on when it isn't the page's: the toolbar over it, a control, a card or a row, or
    /// one of HQ's own AppKit views, which takes the click from the page's tap (the grid's gaps unselect on their own).
    func offThePage(_ point: NSPoint) -> String? {
        guard let hit = hitView(point) else { return "nothing" }
        guard let content = window.contentView, hit.isDescendant(of: content) else { return "\(Swift.type(of: hit)), over the page" }
        if hit is SessionGrid.CardCollection { return nil }
        if Bundle(for: Swift.type(of: hit)) == Bundle.main { return "\(Swift.type(of: hit)), HQ's own view" }
        var view: NSView? = hit
        while let next = view {
            if next is NSControl || next is SessionGrid.CardView || next is NSTableRowView { return "\(Swift.type(of: next))" }
            view = next.superview
        }
        return nil
    }

    func cardLocal(_ collection: NSCollectionView, _ index: Int) -> NSPoint {
        guard let item = collection.item(at: IndexPath(item: index, section: 0)) else { return .zero }
        return NSPoint(x: item.view.frame.midX, y: item.view.frame.midY)
    }

    /// A task's title in edit, through the outline's `beginEditing` as Return on its row does: no click.
    func editTitle(_ id: Int) async {
        find(TaskOutlineView.self)?.coordinator?.beginEditing(id)
        await until { isTyping && model.focusedTask == id }
        await settle()
    }

    /// Waits until a description's editor, on the page or in a sheet, takes the keys.
    func inEditor() async {
        await until { window.firstResponder is MarkdownEditor.EditorTextView || window.attachedSheet?.firstResponder is MarkdownEditor.EditorTextView }
    }

    /// The middle of a task's title, in window coordinates, scrolled into view.
    func titlePoint(_ id: Int) -> NSPoint? {
        guard let outline = find(TaskOutlineView.self), let coordinator = outline.coordinator else { return nil }
        let row = coordinator.row(of: id)
        guard row >= 0, let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell else { return nil }
        cell.title.scrollToVisible(cell.title.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
        window.layoutIfNeeded()
        let frame = cell.title.convert(cell.title.bounds, to: nil)
        return NSPoint(x: frame.minX + min(frame.width / 2, 20), y: frame.midY)
    }

    /// A mouse-down as the window would get it.
    func mouseDown(_ point: NSPoint, clicks: Int, flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
    }

    /// A press handed straight to an outline, as a background click reaches a table, once the point lands on `target`
    /// there: else it fails by name and presses nothing, since a press on a card's control can open a real menu.
    @discardableResult
    func press(_ outline: TaskOutlineView, at point: NSPoint?, on target: TaskOutlineView.Press.Kind, right: Bool = false,
               clicks: Int = 1, line: Int = #line, file: String = #fileID) -> Bool {
        let lands = point.map { outline.press(at: $0).kind.rawValue } ?? "no point"
        guard let point, lands == target.rawValue,
              let event = right ? mouseEvent(.rightMouseDown, at: point) : mouseDown(point, clicks: clicks) else {
            UITest.record("a press at \(file):\(line) lands on the card's \(target.rawValue)", false, "it lands on \(lands)")
            return false
        }
        if right { outline.rightMouseDown(with: event) } else { outline.mouseDown(with: event) }
        return true
    }

    /// A point on a task's card where a press goes to the row, which selects and drags: off its controls, face, blockers
    /// and links, on its middle line from three quarters of its width.
    func rowPoint(_ id: Int, in outline: TaskOutlineView) -> NSPoint? {
        let row = row(id, in: outline)
        guard row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
        for x in stride(from: card.minX + card.width * 0.75, to: card.minX, by: -Space.xs) {
            let point = outline.convert(NSPoint(x: x, y: card.midY), to: nil)
            if outline.press(at: point).kind == .row { return point }
        }
        return nil
    }

    /// The left of a task's shown description, in window coordinates.
    func descriptionPoint(_ id: Int) -> NSPoint? {
        guard let outline = find(TaskOutlineView.self), let coordinator = outline.coordinator else { return nil }
        let row = coordinator.row(of: id)
        guard row >= 0, let host = (outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell)?.descriptionHost else { return nil }
        host.scrollToVisible(host.bounds)
        let frame = host.convert(host.bounds, to: nil)
        return NSPoint(x: frame.minX + 40, y: frame.maxY - 14)
    }

    var sheetIsTyping: Bool { window.attachedSheet?.firstResponder is NSTextView }
    var sheetResponder: String { window.attachedSheet?.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "none" }

    // MARK: The outline

    /// The page's outline: the first in the window.
    var outline: TaskOutlineView? { find(TaskOutlineView.self) }

    /// A task's row in an outline, the page's by default; -1 when it shows none.
    func row(_ id: Int, in table: TaskOutlineView? = nil) -> Int {
        guard let table = table ?? outline, let coordinator = table.coordinator else { return -1 }
        return coordinator.row(of: id)
    }

    /// A task's title cell, made when it's off screen unless `make` is false.
    func taskCell(_ id: Int, in table: TaskOutlineView? = nil, make: Bool = true) -> TaskCell? {
        cell(id, column: 1, in: table, make: make) as? TaskCell
    }

    /// A task's faces cell, made when it's off screen unless `make` is false.
    func facesCell(_ id: Int, in table: TaskOutlineView? = nil, make: Bool = true) -> FacesCell? {
        cell(id, column: 0, in: table, make: make) as? FacesCell
    }

    /// A task's row view, only when it's on screen unless `make` is true.
    func rowView(_ id: Int, in table: TaskOutlineView? = nil, make: Bool = false) -> OutlineRowView? {
        guard let table = table ?? outline else { return nil }
        let row = row(id, in: table)
        return row < 0 ? nil : table.rowView(atRow: row, makeIfNecessary: make) as? OutlineRowView
    }

    private func cell(_ id: Int, column: Int, in table: TaskOutlineView?, make: Bool) -> NSView? {
        guard let table = table ?? outline else { return nil }
        let row = row(id, in: table)
        return row < 0 ? nil : table.view(atColumn: column, row: row, makeIfNecessary: make)
    }

    /// A drag dropped on an outline, the page's by default: on a task, or between rows under `parent` (nil: the top) at `index`.
    @discardableResult
    func drop(_ drag: FakeDrag, on id: Int?, index: Int = OutlineDrop.onto, in table: TaskOutlineView? = nil) -> Bool {
        guard let table = table ?? outline, let coordinator = table.coordinator else { return false }
        return coordinator.acceptDrop(drag, at: OutlineDrop(parent: id.map { .task($0) }, index: index))
    }

    // MARK: The session grid

    /// The page's session grid and its coordinator.
    var grid: (collection: SessionGrid.CardCollection, coordinator: SessionGrid.Coordinator)? {
        guard let collection = find(SessionGrid.CardCollection.self), let coordinator = collection.delegate as? SessionGrid.Coordinator else { return nil }
        return (collection, coordinator)
    }

    /// A drag dropped on the grid at `item`: on that card, or before it.
    @discardableResult
    func dropOnGrid(_ drag: FakeDrag, at item: Int, operation: NSCollectionView.DropOperation = .on) -> Bool {
        guard let (collection, coordinator) = grid else { return false }
        return coordinator.collectionView(collection, acceptDrop: drag, indexPath: IndexPath(item: item, section: 0), dropOperation: operation)
    }

    // MARK: Windows and events

    /// A route's window opened, once its sheet holds still.
    func open(_ route: ModalRoute) async {
        model.open(route)
        await until { window.attachedSheet != nil }
        await settle(0.6)
    }

    /// The modal closed, once its sheet has gone.
    func closeModal() async {
        model.closeModal()
        await until { window.attachedSheet == nil }
        await settle(0.3)
    }

    /// A view of `type` in the open sheet.
    func inSheet<T: NSView>(_ type: T.Type) -> T? { find(type, in: window.attachedSheet?.contentView) }

    /// A key event for a window, the main one by default: arrows get the flags AppKit gives them.
    func keyEvent(_ key: Key, _ flags: NSEvent.ModifierFlags = [], up: Bool = false, in target: NSWindow? = nil) -> NSEvent? {
        let arrows: NSEvent.ModifierFlags = [.up, .down, .left, .right].contains(key) ? [.numericPad, .function] : []
        return keyEvent(key.characters, flags.union(arrows), code: key.code, up: up, in: target)
    }

    func keyEvent(_ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16, up: Bool = false, in target: NSWindow? = nil) -> NSEvent? {
        NSEvent.keyEvent(with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: (target ?? window).windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
    }

    /// A mouse event at a point of a window, the main one by default.
    func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = [], in target: NSWindow? = nil) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: (target ?? window).windowNumber, context: nil, eventNumber: 0, clickCount: clicks,
                           pressure: [.leftMouseDown, .rightMouseDown, .leftMouseDragged].contains(type) ? 1 : 0)
    }

    /// Every scroll view in `root`, the outer ones first.
    func scrollViews(in root: NSView) -> [NSScrollView] {
        ((root as? NSScrollView).map { [$0] } ?? []) + root.subviews.flatMap(scrollViews)
    }

    /// SwiftUI's scroll views in `root` whose scroll bar would take width from their content: without the overlay bar,
    /// or showing another one now. Each is set to the legacy style first, as with a mouse plugged in, and the system's
    /// setting announced: the overlay must come back on its own.
    func scrollBarsTakingWidth(in root: NSView) async -> [String] {
        let swiftUI = scrollViews(in: root).filter { NSStringFromClass(Swift.type(of: $0)).contains("SwiftUI") }
        for scroll in swiftUI { scroll.scrollerStyle = .legacy }
        NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        await settle(0.3)
        func probed(_ view: NSView) -> Bool { view is OverlayScrollProbe || view.subviews.contains(where: probed) }
        return swiftUI.compactMap { scroll in
            let off = !probed(scroll.documentView ?? scroll) || scroll.scrollerStyle != .overlay
                || scroll.contentView.bounds.width < scroll.bounds.width - 1
            return off ? "\(NSStringFromClass(Swift.type(of: scroll))) at \(scroll.convert(scroll.bounds, to: nil))" : nil
        }
    }

    /// The view that carries an anchor, in the main window or its sheet.
    func anchorView(_ name: String) -> NSView? {
        UITest.anchors[name, default: []].compactMap(\.view).last { $0.window != nil && ($0.window === window || $0.window === window.attachedSheet) }
    }

    /// The menu a face would show while `body` runs, with the session it's for, instead of showing it.
    func capturingFaceMenu(_ body: () async -> Void) async -> (id: String, menu: NSMenu)? {
        let show = FaceMenu.show
        var shown: (id: String, menu: NSMenu)?
        FaceMenu.show = { menu, id, _, _ in shown = (id, menu) }
        await body()
        FaceMenu.show = show
        return shown
    }

    /// The last Undo, once it ran: the name it had.
    @discardableResult
    func undo() async -> String {
        let name = model.undoManager?.undoActionName ?? "-"
        model.undoManager?.undo()
        await settle(0.3)
        return name
    }
}
