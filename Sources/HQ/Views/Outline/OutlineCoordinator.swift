import AppKit
import HQKit
import SwiftUI

// MARK: Coordinator

final class OutlineCoordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
    static let facesColumn = NSUserInterfaceItemIdentifier("faces")
    static let mainColumn = NSUserInterfaceItemIdentifier("main")

    var model: AppModel
    /// In a task's window: that task, whose subtasks it shows. Nil: the page's Tasks and Backlog.
    let root: Int?
    weak var container: OutlineContainer?

    struct Live { weak var coordinator: OutlineCoordinator? }
    /// The outlines on screen: a row's menu and keys act through the one that shows it.
    static var live: [Live] = []

    /// The outline the user works in: a task window's while it's the window open, the page's when no window is over it.
    var inFront: Bool {
        if let root { return model.modal == .task(root) }
        return model.modal == nil
    }

    /// The outline that shows a task: a task's window's, while open, over the page's.
    static func owner(of id: Int) -> OutlineCoordinator? {
        live.removeAll { $0.coordinator == nil }
        let shown = live.compactMap(\.coordinator).filter { $0.outline?.window != nil }
        return shown.first { $0.root != nil && $0.row(of: id) >= 0 } ?? shown.first { $0.root == nil }
    }
    var onHeight: (CGFloat) -> Void = { _ in }
    /// The heights reported so far: a container check judges only the last one.
    var reports = 0
    /// The zoom it was made at: the page and a task's window are made again at another (`.id(model.zoom)`).
    let zoom = Zoom.factor
    var width: CGFloat = 0 { didSet { if width != oldValue { heights.removeAll(); remeasure = true } } }
    var outline: TaskOutlineView? { container?.outline }
    var snapshot = OutlineSnapshot() {
        didSet {
            replan()
            // The header row keeps room above a first task only when one follows (T-902).
            if headerAlone != (oldValue.children[.header] ?? []).isEmpty, let outline, outline.numberOfRows > 0 {
                outline.noteHeightOfRows(withIndexesChanged: [0])
            }
        }
    }
    /// No row under the header: an empty or folded list.
    var headerAlone: Bool { (snapshot.children[.header] ?? []).isEmpty }
    /// Where each task's card sits: made again when the rows or what's open change.
    var plan = OutlinePlan()

    /// A story: its header big, on its tray.
    func isBig(_ id: Int) -> Bool { plan.big.contains(id) }

    /// A card's size: a story's header, a top-level task's taller line (2026-12-01, T-864), a subtask's line.
    func size(of id: Int) -> TaskCell.Size { isBig(id) ? .big : plan.depth[id] == 0 ? .root : .line }

    /// A story folded, or its filter on: its progress shows under its line (T-962).
    func showsProgress(_ id: Int) -> Bool { isBig(id) && (!snapshot.expandable.contains(id) || model.storyFilter.contains(id)) }

    /// The longest key among the tasks: the width of every card's key column.
    var longestKey: String { "T-\(model.tasks.lazy.map(\.id).max() ?? 0)" }

    /// While a task is selected: it, its parents and subtasks, what blocks it and what it blocks, what it comes after and
    /// what comes after it; the rest fades. Nil, nothing fades, unless it has such a link and the outline has the keyboard
    /// in the key window: the fade shows those links and nothing else (2026-11-11).
    func lit() -> Set<Int>? {
        let selected = selectedIDs
        guard !selected.isEmpty, outline?.hasKeyboard == true else { return nil }
        var linked = false
        let tree = model.taskTree
        let flow = model.taskFlow
        var lit = Set<Int>()
        for id in selected {
            lit.formUnion(tree.subtree(of: id))
            lit.formUnion(tree.ancestors(of: id))
            guard let task = model.task(id) else { continue }
            let links = task.blockedBy + task.after + flow.dependents(of: id, .blockedBy) + flow.dependents(of: id, .after)
            if !links.isEmpty { linked = true }
            lit.formUnion(links)
        }
        return linked ? lit : nil
    }
    var nodes: [OutlineNode.Kind: OutlineNode] = [:]
    /// Headers, the filter bar and empty lines: kept, so scrolling back to them doesn't rebuild their SwiftUI views.
    var hostCells: [OutlineNode.Kind: HostCell] = [:]
    /// Description heights by task, for the current width and text.
    var heights: [Int: (key: Int, height: CGFloat)] = [:]
    var remeasure = false
    var refreshing = false
    /// The row whose title takes the keyboard after the next update, and where its caret goes.
    var pendingEdit: (id: Int, caretAtEnd: Bool)?
    /// Where the caret goes in that title, when not at its end.
    var pendingCaret: Int?
    /// A task whose row moved while its title was edited: kept, even empty, until the title is edited again.
    var reEditing: Int?
    private var mermaidObserver: NSObjectProtocol?
    private var clickMonitor: Any?
    private let clicks = ClickTaker()
    /// The rows selected when Tab left the tasks, and the focus among them.
    var parked: [Int] = []
    var parkedFocus: Int?
    /// The completion list is opening, or the last key deleted: no new list.
    var completing = false
    var deleting = false

    init(model: AppModel, root: Int? = nil) {
        self.model = model
        self.root = root
        super.init()
        Self.live.append(Live(coordinator: self))
        mermaidObserver = NotificationCenter.default.addObserver(forName: .mermaidDidRender, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.descriptionsChanged() }
        }
        // Before the description's own views take the click.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self else { return event }
            return self.clicks.pass(event) { self.descriptionClick($0) }
        }
    }

    isolated deinit {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let mermaidObserver { NotificationCenter.default.removeObserver(mermaidObserver) }
    }

    /// Link… on a row: the link picker in a popover under the task's title, the row selected.
    func showLinkPicker(_ id: Int) {
        showPicker(id) { [model] popover in AnyView(LinkPicker(task: id) { [weak popover] in popover?.close() }.environment(model)) }
    }

    /// Block…, Blocked By… or After… on a row: their picker in a popover under the task's title, the row selected.
    func showHoldPicker(_ id: Int, _ kind: HoldPicker.Kind) {
        showPicker(id) { [model] popover in
            AnyView(HoldPicker(task: id, kind: kind) { [weak popover] in popover?.close() }.environment(model))
        }
    }

    /// New Project… on rows: its name in a popover under the first task's title; Return sets it on every one.
    func showNewProject(_ ids: [Int]) {
        guard let first = ids.first else { return }
        showPicker(first) { [model] popover in
            AnyView(NewProjectField { [weak popover] name in
                popover?.close()
                if let name { for id in ids { model.setProject(id, name) } }
            })
        }
    }

    /// A picker in a popover under a task's title, its row selected and brought into view.
    private func showPicker(_ id: Int, _ content: @escaping (NSPopover) -> AnyView) {
        guard let outline else { return }
        let row = outline.row(forItem: node(.task(id)))
        guard row >= 0 else { return }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        // The page scrolls, not the outline: the row comes into view clear of the toolbar, or the popover has nothing to show under.
        outline.scrollToVisible(outline.rect(ofRow: row).insetBy(dx: 0, dy: -Metric.outlineRow * 3))
        // Shown once the page has laid the row out where it scrolled, under the row the task has then.
        DispatchQueue.main.async { [weak self] in
            guard let self, let outline = self.outline else { return }
            let row = outline.row(forItem: self.node(.task(id)))
            guard row >= 0 else { return }
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = NSHostingController(rootView: content(popover))
            if let anchor = (outline.view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell)?.title, anchor.window != nil {
                popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
            } else {
                popover.show(relativeTo: outline.rect(ofRow: row), of: outline, preferredEdge: .maxY)
            }
        }
    }

    func node(_ kind: OutlineNode.Kind) -> OutlineNode {
        if let node = nodes[kind] { return node }
        let node = OutlineNode(kind)
        nodes[kind] = node
        return node
    }

    func kind(_ item: Any?) -> OutlineNode.Kind? { (item as? OutlineNode)?.kind }

    /// SwiftUI's updates in this turn of the main loop, during the window's layout: past a few, the layout feeds itself, and
    /// AppKit throws once it passes the window's view count (T-971).
    var updates = 0
    /// While several tasks are kept (⌘-click, ⇧-click, X): the one the arrows move and Return, Space and X act on, selected
    /// or not (2026-11-20, T-568). Nil: one task, the selected row.
    var focus: Int?
    /// A selection X changes: the focus stays where it is.
    var holdingFocus = false
    /// Folding a task whose subtask is selected selects the task.
    var foldingSelection = false
    var dragged: [Int] = []
    /// The card the last dragged task over the middle of was proposed onto, for the UI test.
    var proposedOnto: Int?
    /// A drop moved rows: the next update puts them in place without animating the move.
    var landing = false
    /// Row changes AppKit still animates: a refresh meanwhile waits for them to land (T-503, T-514).
    var sliding = 0
    var refreshAfterSlide = false
    var landingWatch: Task<Void, Never>?
    /// AppKit changes the rows now: a row view going out may still fade.
    var changingRows = false
    /// The model's count of key moves this outline has laid out; this refresh's change landed at once (a drop, a key move).
    var keyMovesSeen = 0
    var landedAtOnce = false
    /// This refresh started the rows sliding: its heights slide with them.
    var slideStarted = false
    /// Where the last move between cards was proposed: its parent and index.
    var proposedBetween: (item: Any?, index: Int)?
    /// What moved the rows since they last held still, for the log of a landing off their place.
    var slideChanges: [String] = []
    var dragWatch: Task<Void, Never>?
}
