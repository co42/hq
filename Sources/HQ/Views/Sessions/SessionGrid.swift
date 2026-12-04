import AppKit
import HQKit
import SwiftUI

/// What a dragged session would do where it is (DESIGN.md §5): drop onto a session, whose ring shows and whose menu asks;
/// or land at a place, which a line shows.
enum SessionDrop: Equatable {
    case onto(String)
    case place(SessionPlace, line: DropLine)
}

/// The session cards (DESIGN.md §5): an `NSCollectionView` with no scroll view of its own, inside the page's. Cards reorder
/// by drag, an accent bar where one lands; a session dropped on a card asks Move Under or Make Root; a task dropped on a card
/// links it.
struct SessionGrid: NSViewRepresentable {
    let sessions: [SessionItem]
    let width: CGFloat
    var link = GridLink()
    @Environment(AppModel.self) private var model

    /// As many columns as cards of at least 340 pt fit with their gaps, 4 at most (2026-12-01, T-901, Co).
    static func columns(for width: CGFloat) -> Int {
        min(Metric.cardColumns, max(1, Int((width + Metric.cardGap) / (Metric.cardMin + Metric.cardGap))))
    }

    static func itemWidth(_ width: CGFloat) -> CGFloat {
        let columns = CGFloat(columns(for: width))
        return max(((width - Metric.cardGap * (columns - 1)) / columns).rounded(.down), 1)
    }

    /// Where the card at `index` sits, as the flow layout places it: a full row's last card against the right edge.
    static func frame(of index: Int, width: CGFloat) -> CGRect {
        let columns = columns(for: width), item = itemWidth(width)
        let column = index % columns, row = index / columns
        let x = columns > 1 && column == columns - 1 ? width - item : CGFloat(column) * (item + Metric.cardGap)
        return CGRect(x: x, y: CGFloat(row) * (Metric.card + Metric.cardGap), width: item, height: Metric.card)
    }

    static func height(count: Int, width: CGFloat) -> CGFloat {
        let rows = (count + columns(for: width) - 1) / columns(for: width)
        return CGFloat(rows) * Metric.card + CGFloat(max(rows - 1, 0)) * Metric.cardGap
    }

    /// The UI test picks from the drop menu instead of opening it.
    static var pickDropChoice: ((NSMenu) -> NSMenuItem?)?

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> GridView {
        let grid = GridView()
        grid.coordinator = context.coordinator
        context.coordinator.grid = grid
        context.coordinator.link = link
        link.coordinator = context.coordinator
        context.coordinator.apply(sessions, width: width, now: model.now, selected: model.selectedSession, open: model.openTeam)
        return grid
    }

    func updateNSView(_ grid: GridView, context: Context) {
        context.coordinator.model = model
        context.coordinator.link = link
        link.coordinator = context.coordinator
        // Blinking follows what the user acknowledged.
        _ = model.seen
        context.coordinator.apply(sessions, width: width, now: model.now, selected: model.selectedSession, open: model.openTeam)
        if model.sectionFocus == .sessions {
            model.sectionFocus = nil
            DispatchQueue.main.async { context.coordinator.takeKeyboard() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GridView, context: Context) -> CGSize? {
        CGSize(width: width, height: Self.height(count: sessions.count, width: width))
    }

    // MARK: Views

    /// The collection view in a plain view that reports its height to SwiftUI.
    final class GridView: NSView {
        let collection = CardCollection()
        private let flow = NSCollectionViewFlowLayout()
        weak var coordinator: Coordinator? {
            didSet {
                collection.dataSource = coordinator
                collection.delegate = coordinator
            }
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            flow.minimumInteritemSpacing = Metric.cardGap
            flow.minimumLineSpacing = Metric.cardGap
            flow.sectionInset = NSEdgeInsetsZero
            collection.collectionViewLayout = flow
            collection.backgroundColors = [.clear]
            collection.isSelectable = true
            collection.allowsEmptySelection = true
            collection.register(CardItem.self, forItemWithIdentifier: CardItem.id)
            collection.registerForDraggedTypes([DragItem.sessionType, DragItem.taskType])
            collection.setDraggingSourceOperationMask(.move, forLocal: true)
            collection.setDraggingSourceOperationMask(.copy, forLocal: false)  // Into another app (Ghostty): its line, as a task gives (T-348)
            collection.register(NoGap.self, forSupplementaryViewOfKind: NSCollectionView.elementKindInterItemGapIndicator, withIdentifier: NoGap.id)
            collection.onKey = { [weak self] event in self?.coordinator?.key(event) ?? false }
            collection.onMenu = { [weak self] point in self?.coordinator?.menu(at: point) }
            collection.onDoubleClick = { [weak self] path in self?.coordinator?.doubleClicked(at: path) }
            collection.onFaceClick = { [weak self] path in self?.coordinator?.faceClicked(at: path) }
            collection.onSpot = { [weak self] path, spot in self?.coordinator?.spotClicked(at: path, spot) }
            collection.onEmptyClick = { [weak self] in self?.coordinator?.model.selectSection(nil) }
            collection.onDragLeft = { [weak self] in self?.coordinator?.dragEnded() }
            collection.onCopy = { [weak self] in self?.coordinator?.copySelection() }
            collection.onKeyboard = { [weak self] has in self?.coordinator?.model.cardsKeyboard = has }
            addSubview(collection)
            addSubview(lineView)
        }

        /// Where a dragged session lands between cards, over them.
        let lineView = DropLineView()

        required init?(coder: NSCoder) { fatalError() }

        // The cards fill the view whatever size their layout gave them: cards outside its frame take no clicks.
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            if collection.frame != bounds { collection.frame = bounds }
            if lineView.frame != bounds { lineView.frame = bounds }
        }

        override func layout() {
            super.layout()
            if collection.frame != bounds { collection.frame = bounds }
            if lineView.frame != bounds { lineView.frame = bounds }
        }

        func layout(width: CGFloat) {
            flow.itemSize = NSSize(width: SessionGrid.itemWidth(width), height: Metric.card)
            flow.invalidateLayout()
        }

        /// After cards came or went: each card shows whole, and a view AppKit faded out but left behind goes, so nothing
        /// unseen takes a click.
        func settleCards() {
            let items = (0..<collection.numberOfItems(inSection: 0)).compactMap { collection.item(at: IndexPath(item: $0, section: 0))?.view }
            for view in items where view.alphaValue < 1 { view.alphaValue = 1 }
            for case let card as CardView in collection.subviews where !items.contains(card) && card.alphaValue == 0 {
                card.removeFromSuperview()
            }
        }
    }

    /// Takes the first click, Return and Space, double-clicks, and asks for each card's menu.
    final class CardCollection: NSCollectionView {
        var onKey: ((NSEvent) -> Bool)?
        var onMenu: ((NSPoint) -> NSMenu?)?
        var onDoubleClick: ((IndexPath) -> Void)?
        var onFaceClick: ((IndexPath) -> Void)?
        /// A team's toggle, one of its faces or the state capsule, pressed.
        var onSpot: ((IndexPath, CardView.Spot) -> Void)?
        var onEmptyClick: (() -> Void)?
        /// The cards took or gave up the keyboard.
        var onKeyboard: ((Bool) -> Void)?
        /// A press on a face: its card and where it started.
        private var facePress: (path: IndexPath, at: NSPoint)?
        /// A drag left the grid or ended, wherever it started.
        var onDragLeft: (() -> Void)?
        /// ⌘C, Edit › Copy: the selected card's session line (T-358).
        var onCopy: (() -> Void)?

        @objc func copy(_ sender: Any?) { onCopy?() }

        /// AppKit sizes a collection view and lays out its cards to its enclosing scroll view, the page's, wider than the
        /// grid: cards past the grid's edge show but take no clicks. The grid has no scroll view, and stays its own size.
        override var enclosingScrollView: NSScrollView? { nil }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(superview?.bounds.size ?? newSize)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func becomeFirstResponder() -> Bool {
            let took = super.becomeFirstResponder()
            if took { onKeyboard?(true) }
            return took
        }

        override func resignFirstResponder() -> Bool {
            let gave = super.resignFirstResponder()
            if gave { onKeyboard?(false) }
            return gave
        }

        override func draggingExited(_ sender: NSDraggingInfo?) {
            super.draggingExited(sender)
            onDragLeft?()
        }

        override func draggingEnded(_ sender: NSDraggingInfo) {
            super.draggingEnded(sender)
            onDragLeft?()
        }

        override func keyDown(with event: NSEvent) {
            if onKey?(event) != true { super.keyDown(with: event) }
        }

        /// The cards' keys come before the menu bar's, as the outline's rows' do: a held ⇧ arrow stays among siblings.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if window?.firstResponder === self, onKey?(event) == true { return true }
            return super.performKeyEquivalent(with: event)
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            let path = indexPathForItem(at: point)
            window?.makeFirstResponder(self)
            facePress = nil
            guard let path else {
                // A click between cards: nothing on the page stays selected.
                onEmptyClick?()
                return super.mouseDown(with: event)
            }
            // A team's toggle, its faces and the state capsule act on the press, and select nothing; the toggle on every
            // click, a face and the capsule on the first.
            if let card = item(at: path)?.view as? CardView, let spot = card.spot(at: card.convert(event.locationInWindow, from: nil)) {
                if spot == .toggle || event.clickCount == 1 { onSpot?(path, spot) }
                return
            }
            let face = onFace(path, event)
            if event.clickCount == 2, !face {
                onDoubleClick?(path)
                return
            }
            // A face acts on its first click only: a double-click focuses once.
            facePress = face && event.clickCount == 1 ? (path, event.locationInWindow) : nil
            if face { AppLog.write("face press on card \(path.item)", to: "clicks.log") }
            super.mouseDown(with: event)
            // The collection view may track the press itself, up to its release.
            if let up = NSApp.currentEvent, up.type == .leftMouseUp, up.timestamp >= event.timestamp { faceReleased(up) }
        }

        override func mouseUp(with event: NSEvent) {
            super.mouseUp(with: event)
            faceReleased(event)
        }

        /// A click, not a drag, on a face: its session's terminal, at once.
        private func faceReleased(_ event: NSEvent) {
            guard let press = facePress else { return }
            facePress = nil
            guard hypot(event.locationInWindow.x - press.at.x, event.locationInWindow.y - press.at.y) < 4 else {
                return AppLog.write("face press on card \(press.path.item) moved: a drag, not a click", to: "clicks.log")
            }
            onFaceClick?(press.path)
        }

        private func onFace(_ path: IndexPath, _ event: NSEvent) -> Bool {
            guard let card = item(at: path)?.view else { return false }
            let local = card.convert(event.locationInWindow, from: nil)
            return CardView.face.contains(card.isFlipped ? local : NSPoint(x: local.x, y: card.bounds.height - local.y))
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            onMenu?(convert(event.locationInWindow, from: nil))
        }
    }

    /// One card: SwiftUI in an AppKit item. Clicks land on the collection view.
    final class CardItem: NSCollectionViewItem {
        static let id = NSUserInterfaceItemIdentifier("session-card")
        private let host = HostedRoot(counter: "card root")

        override func loadView() {
            let root = CardView()
            host.autoresizingMask = [.width, .height]
            root.addSubview(host)
            view = root
        }

        /// Cards drawn again since launch: a hook event redraws its own card only.
        static var renders = 0

        func show(_ content: CardContent, now: Date, model: AppModel) {
            guard let card = view as? CardView else { return }
            let id = content.session.id
            // Open, the team's card floats over this one, which shows nothing.
            var resting = content
            resting.open = false
            // An update that changes nothing the card shows leaves it alone.
            guard host.show(CardKey(content: content, now: now), {
                AnyView(SessionCard(resting, now: now) { [weak card] in card?.parts[$0] = $1 }
                    .uiTestAnchor("card:\(id)"))
            }) else { return }
            Self.renders += 1
            card.content = content
            host.isHidden = content.open
        }
    }

    /// What a card's root is drawn from.
    struct CardKey: Equatable {
        let content: CardContent
        let now: Date
    }

    /// AppKit's gap between cards, empty: the cards hold still and a line shows where a session lands.
    final class NoGap: NSView, NSCollectionViewElement {
        static let id = NSUserInterfaceItemIdentifier("no-gap")
    }

    /// A SwiftUI view drawn once at a size, in a view's window and appearance: a drag image.
    static func image(of view: some View, size: CGSize, in parent: NSView) -> NSImage {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)) // lint: ok drawn once to an image
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        parent.addSubview(host, positioned: .below, relativeTo: nil)
        defer { host.removeFromSuperview() }
        host.layoutSubtreeIfNeeded()
        let image = NSImage(size: size)
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            image.addRepresentation(bitmap)
        }
        return image
    }

    /// The card's root: clicks go to the collection view.
    final class CardView: NSView {
        /// What a press on the card's own controls reaches: its team's tray, its state capsule.
        enum Spot: Equatable, CustomStringConvertible {
            case toggle
            case face(String)
            case state(String)

            var description: String {
                switch self {
                case .toggle: "team toggle"
                case .face(let id): "team face \(id.prefix(8))"
                case .state(let id): "state capsule \(id.prefix(8))"
                }
            }
        }

        var content: CardContent?
        /// Where its tray and state capsule sit in the card, as SwiftUI laid them out.
        var parts: [SessionCard.Part: CGRect] = [:]
        var tray: CGRect { parts[.tray] ?? .zero }

        /// Its session's state capsule, as SwiftUI laid it out.
        var stateCapsule: CGRect? { content.flatMap { parts[.state($0.session.id)] } }

        nonisolated override var isFlipped: Bool { true }

        /// The face, at the card's top left inside its padding.
        static var face: NSRect { NSRect(x: Space.md, y: Space.md, width: Metric.faceCard, height: Metric.faceCard) }

        /// The state capsule, the team's toggle or one of its faces under a point of the card.
        func spot(at point: NSPoint) -> Spot? {
            if let content, stateCapsule?.contains(point) == true { return .state(content.session.id) }
            guard let content, !content.team.isEmpty, tray.insetBy(dx: -Metric.lineGap, dy: -Metric.lineGap).contains(point) else { return nil }
            let spots = SessionCard.traySpots(content, in: tray)
            if spots.toggle.insetBy(dx: -Metric.lineGap, dy: -Metric.lineGap).contains(point) { return .toggle }
            return spots.faces.first { $0.rect.contains(point) }.map { .face($0.id) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

extension AppModel {
    /// The cards the grid shows: the top-level sessions; while the search filters, those with a match in their team.
    var shownRoots: [SessionItem] {
        let roots = projectFilter.isFiltering ? gridRoots.filter(shows) : gridRoots
        guard !search.isEmpty else { return roots }
        let matches = Set(filteredGrid.map(\.id))
        let tree = sessionTree
        return roots.filter { root in matches.contains(root.id) || tree.rows(under: root.id).contains { matches.contains($0.id) } }
    }

    /// What a card shows: its session and role, its team, and the selection, the open team and blinking among them.
    func cardContent(_ session: SessionItem, tree: SessionTree? = nil, open: SessionItem.ID?, selected: SessionItem.ID?, width: CGFloat) -> CardContent {
        let tree = tree ?? sessionTree
        let team = self.team(of: session.id, in: tree).map { TeamMember(session: $0.session, depth: $0.depth, role: role(named: $0.session.role)) }
        let everyone = [session] + team.map(\.session)
        return CardContent(session: session, role: role(named: session.role), team: team, open: open == session.id && !team.isEmpty,
                           selected: everyone.contains { $0.id == selected } ? selected : nil,
                           blinking: everyone.contains(where: blinks), trayRoom: SessionCard.trayRoom(width))
    }

    /// Show or hide a team's sessions in its card: one team open at a time.
    func toggleTeam(_ id: SessionItem.ID) {
        if openTeam == id { return foldTeam() }
        guard !team(of: id).isEmpty else { return }
        foldTeam()
        openTeam = id
    }

    /// The open team folds; one of its sessions that was selected hands the selection to its top card.
    func foldTeam() {
        guard let open = openTeam else { return }
        if let selected = selectedSession, selected != open, sessionTree.root(of: selected) == open { selectedSession = open }
        openTeam = nil
    }

    /// A session in drags.log: its id's start and its name.
    func dragLabel(_ id: SessionItem.ID) -> String {
        "\(id.prefix(8)) “\(session(id).map { MenuAction.short($0.name) } ?? "gone")”"
    }

    /// A session's place in drags.log: under its parent, or at the top level.
    func dragPlace(_ parent: SessionItem.ID?) -> String {
        parent.map { "under \(dragLabel($0))" } ?? "at the top level"
    }

    /// A session's drop or drop menu choice, with what it changed (T-716).
    func logDrop(_ line: String) {
        AppLog.write(line, to: "drags.log")
    }

    /// A session can go under `target`: another running one, not of its own team below it. Both as their cards show them now.
    func canDrop(_ id: SessionItem.ID, on target: SessionItem.ID) -> Bool {
        let (id, target) = (currentID(of: id), currentID(of: target))
        return id != target && session(target)?.isRunning == true && sessionTree.canMove(id, under: target)
    }

    /// A team's open sessions: its top card's, then the ones under it, depth first.
    func openSessions(ofTeam id: SessionItem.ID) -> [SessionItem] {
        ([session(id)].compactMap { $0 } + team(of: id).map(\.session)).filter(\.isRunning)
    }

    /// Close Team (N sessions)…: asks with the count, then closes each one as Close Session does. One that waits on the
    /// user is left for them to answer, and the alert says so; the ones with background tasks are named, and the one
    /// answer stops them too (T-830).
    func closeTeam(_ id: SessionItem.ID) {
        let open = openSessions(ofTeam: id)
        guard let top = session(id), !open.isEmpty else { return }
        let waiting = open.filter { if case .waiting = $0.status.state { true } else { false } }
        let closing = open.filter { item in !waiting.contains { $0.id == item.id } }
        let tasks = backgroundSentence(closing, "closing")
        let close = { [weak self] in
            for item in closing.reversed() { self?.closeSession(item.id, force: true) }
        }
        if Store.isOverridden {
            ghosttyLog.append("confirm close team \(id), \(open.count) sessions" + tasks)
            return close()
        }
        let alert = NSAlert()
        alert.messageText = "Close “\(top.name)” and its team, \(open.count) session\(open.count == 1 ? "" : "s")?"
        alert.informativeText = "Each one quits its Claude and closes its terminal; they go to Closed Sessions, where Resume brings each back."
            + (waiting.isEmpty ? "" : " \(waiting.count == 1 ? "One waits" : "\(waiting.count) wait") on you and stay\(waiting.count == 1 ? "s" : "") open: answer \(waiting.count == 1 ? "it" : "them") first.") + tasks
        alert.addButton(withTitle: "Close \(open.count) Session\(open.count == 1 ? "" : "s")")
        alert.addButton(withTitle: "Cancel")
        let finish = { (response: NSApplication.ModalResponse) in
            if response == .alertFirstButtonReturn { close() }
        }
        if let window = window.map({ $0.attachedSheet ?? $0 }) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// A session's menu; from a task's or a PR's faces, with a new session on it too.
    func faceMenu(_ id: String, task: Int? = nil, pullRequest: GitHubItem? = nil) -> NSMenu? {
        guard let session = session(id) else { return nil }
        return NSHostingMenu(rootView: SessionMenu(session: session, task: task, pullRequest: pullRequest).environment(self))
    }
}
