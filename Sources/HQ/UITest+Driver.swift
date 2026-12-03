import AppKit
import SwiftUI
import HQKit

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

/// How long the main thread went without a turn of its run loop after each step, in ms, and the work it did for the step.
final class Stall {
    private var last = CACurrentMediaTime()
    private var worst = 0.0
    /// While a measure runs: the model's clock skips its tick, which refreshes every row (T-993).
    static private(set) var measuring = false

    /// A budget in ms, held on a release build run alone; a debug build (check.sh --fast) has half again, and so has a
    /// run beside the snapshots and the self-test (check.sh sets UITEST_BESIDE), which share its CPU.
    static func budget(_ ms: Int) -> Int {
        var factor = besideFactor
        #if DEBUG
        factor *= 1.5
        #endif
        return Int(Double(ms) * factor)
    }

    static let besideFactor = ProcessInfo.processInfo.environment["UITEST_BESIDE"] == "1" ? 1.5 : 1

    /// A budget in millions of the main thread's instructions, held on a release build whatever runs beside it; a debug
    /// build (check.sh --fast) runs up to five times as many for the same step (1 to 4.8 measured, 2026-12-03).
    static func work(_ millions: Int) -> Double {
        #if DEBUG
        return Double(millions) * 5
        #else
        return Double(millions)
        #endif
    }

    struct Result: CustomStringConvertible {
        let steps: [Int]
        /// Each step's work: the main thread's instructions from the step to the end of its gap, in millions, which the
        /// gate's other runs neither stretch nor slow (T-993).
        var work: [Double] = []
        var worst: Int { steps.max() ?? 0 }
        var median: Int { steps.sorted()[steps.count / 2] }
        var workWorst: Double { work.max() ?? 0 }
        var workMedian: Double { work.isEmpty ? 0 : work.sorted()[work.count / 2] }
        var workMean: Double { work.isEmpty ? 0 : work.reduce(0, +) / Double(work.count) }
        /// Steps that held the main thread longer than two frames.
        var hitches: Int { steps.filter { $0 > 34 }.count }
        var description: String {
            "worst \(worst) at step \(steps.firstIndex(of: worst).map { $0 + 1 } ?? 0), median \(median), \(hitches) of \(steps.count) over 34 ms"
                + (work.isEmpty ? "" : String(format: "; work worst %.1fM, median %.1fM instructions, mean %.1fM", workWorst, workMedian, workMean))
        }
    }

    static func measure(_ steps: [() -> Void], gap: Double = 0.08) async -> Result {
        // After the store's first prune, 10 s after launch, which refreshes the page.
        for _ in 0..<150 where LaunchLog.times["pruned"] == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let stall = Stall()
        measuring = true
        defer { measuring = false }
        let timer = Timer(timeInterval: 0.002, repeats: true) { _ in MainActor.assumeIsolated { stall.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        try? await Task.sleep(for: .seconds(0.05))
        var results: [Int] = [], work: [Double] = []
        for step in steps {
            stall.worst = 0
            stall.last = CACurrentMediaTime()
            let start = ThreadWork.instructions()
            step()
            try? await Task.sleep(for: .seconds(gap))
            // A stall past the gap may wake this before the timer: counted up to now.
            stall.tick()
            results.append(Int(stall.worst * 1000))
            work.append(Double(ThreadWork.instructions() &- start) / 1_000_000)
        }
        timer.invalidate()
        return Result(steps: results, work: work)
    }

    private func tick() {
        let now = CACurrentMediaTime()
        worst = max(worst, now - last)
        last = now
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

    /// A click on a task's title; a background run, whose tables take no synthetic clicks, gives it the keyboard.
    /// Edits a task's title as Return on its row does.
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
        let row = outline.row(forItem: coordinator.node(.task(id)))
        guard row >= 0, let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell else { return nil }
        cell.title.scrollToVisible(cell.title.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
        window.layoutIfNeeded()
        let frame = cell.title.convert(cell.title.bounds, to: nil)
        return NSPoint(x: frame.minX + min(frame.width / 2, 20), y: frame.midY)
    }

    /// A mouse-down as the window would get it.
    func mouseDown(_ point: NSPoint, clicks: Int) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
    }

    /// The left of a task's shown description, in window coordinates.
    func descriptionPoint(_ id: Int) -> NSPoint? {
        guard let outline = find(TaskOutlineView.self), let coordinator = outline.coordinator else { return nil }
        let row = outline.row(forItem: coordinator.node(.task(id)))
        guard row >= 0, let host = (outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell)?.descriptionHost else { return nil }
        host.scrollToVisible(host.bounds)
        let frame = host.convert(host.bounds, to: nil)
        return NSPoint(x: frame.minX + 40, y: frame.maxY - 14)
    }

    var sheetIsTyping: Bool { window.attachedSheet?.firstResponder is NSTextView }
    var sheetResponder: String { window.attachedSheet?.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "none" }
}
