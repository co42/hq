import AppKit
import HQKit
import SwiftUI

// MARK: Row

/// A row that knows when the pointer is over it, and draws a quiet selection that keeps text colors. A task's card stays
/// the same under the pointer: only the control under it shows its plate (DESIGN.md §7, §12 Hover).
final class OutlineRowView: NSTableRowView {
    static let id = NSUserInterfaceItemIdentifier("outline-row")
    var onHover: (Bool) -> Void = { _ in }
    /// A selected task row shows its key, as under the pointer.
    override var isSelected: Bool {
        didSet { if isSelected != oldValue { for case let cell as TaskCell in subviews { cell.needsLayout = true } } }
    }
    /// Space above a task's line, outside its highlight.
    var gap: CGFloat = 0 {
        didSet {
            guard gap != oldValue else { return }
            needsDisplay = true
            needsLayout = true
        }
    }
    /// The task's card, in this row's coordinates: its selection fills it.
    var card: NSRect? { didSet { if card != oldValue { needsDisplay = true } } }
    /// The task the keys act on: the hover fill while it isn't selected.
    var focused = false { didSet { if focused != oldValue { needsDisplay = true } } }
    private(set) var hovered = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        // One area for the row's life: it follows the visible rect on its own.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    private func setHovered(_ value: Bool) {
        guard hovered != value else { return }
        hovered = value
        onHover(value)
    }

    /// A selected card: a faint tint here, its accent ring on the card's own layer, whole (2026-11-10); gray while the rows
    /// don't have the keyboard.
    override func drawSelection(in dirtyRect: NSRect) {
        let active = (window?.firstResponder as? NSView).map { $0.isDescendant(of: superview ?? self) } ?? false
        guard card != nil else { return fill(active ? Ink.rowSelectionNS : Ink.rowSelectionInactiveNS) }
        fill(active ? Ink.cardSelectionNS : Ink.rowSelectionInactiveNS)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if focused, !isSelected, card != nil { fill(Ink.hoverFillNS) }
    }

    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) {
        fill(Ink.rowDropNS)
    }

    private func fill(_ color: NSColor) {
        color.setFill()
        if let card {
            NSBezierPath(roundedRect: card, xRadius: Radius.row, yRadius: Radius.row).fill()
            return
        }
        var rect = bounds
        rect.origin.y += gap
        rect.size.height -= gap
        // Inside the list's card, concentric with it.
        NSBezierPath(roundedRect: rect.insetBy(dx: Space.xs + 2, dy: 1), xRadius: Radius.row, yRadius: Radius.row).fill()
    }

    override func layout() {
        super.layout()
        spanCells()
    }

    /// Text keeps its colors on a selected row.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    /// Headers, the filter bar and empty lines take the whole row.
    private func spanCells() {
        for case let cell as HostCell in subviews where cell.frame != bounds { cell.frame = bounds }
    }
}

// MARK: Task row

/// A title that knows its task, and says when it takes the keyboard.
final class TitleField: NSTextField {
    var task: Int?
    /// The title when editing began: an untouched field writes nothing, so a rename made meanwhile stays.
    var base: String?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        // Scrolls while edited, truncates with an ellipsis otherwise.
        cell?.isScrollable = true
        let accepted = super.becomeFirstResponder()
        if accepted { base = stringValue }
        if accepted, let task { (delegate as? OutlineCoordinator)?.titleFocused(task) }
        if !accepted { cell?.isScrollable = false }
        // Edited, the field takes the row's width; at rest, its text's (T-351).
        superview?.needsLayout = true
        return accepted
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        cell?.isScrollable = false
        superview?.needsLayout = true
    }

    /// ⇧⌘B, ⌘I and the other chords come as key equivalents while the title is edited.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if currentEditor() != nil, let task, (delegate as? OutlineCoordinator)?.chord(self, task, event: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

extension NSTextView {
    /// The task title this field editor edits, if any.
    var editedTitle: TitleField? { (delegate as AnyObject?) as? TitleField }
}

/// A status glyph that opens the status menu on a click.
final class GlyphButton: TaskGlyphView {
    var onPick: (TaskStatus) -> Void = { _ in }
    /// A click: the next status, from Done back to Todo.
    var onNext: () -> Void = {}

    /// A click steps to the next status; ⌥-click picks one from the menu.
    override func mouseDown(with event: NSEvent) {
        HoverPlateView.pressing(self) {
            if event.modifierFlags.contains(.option) { showMenu() } else { onNext() }
            takeRelease()
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityHelp() -> String? { "Changes the task’s status" }
    override func accessibilityPerformPress() -> Bool { showMenu(); return true }

    /// The statuses with their glyphs, the current one checked, under the glyph.
    func showMenu() {
        let menu = NSMenu()
        for status in TaskStatus.allCases {
            let item = NSMenuItem(title: status.title, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = status.rawValue
            item.image = TaskGlyphView.image(status)
            item.state = status == self.status ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + Space.xs), in: self)
    }

    @objc private func pick(_ item: NSMenuItem) {
        if let raw = item.representedObject as? String, let status = TaskStatus(rawValue: raw) { onPick(status) }
    }
}

/// A block's progress, on its header's line or a folded task's: how many are blocked, a small bar of its subtasks by
/// state, and how many are done (2026-11-10).
final class BlockProgressView: NSView {
    private(set) var tally = TaskFlow.Tally()
    var started: Bool { tally.total > 0 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(lookChanged), name: Look.changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func lookChanged() { needsDisplay = true }

    nonisolated override var isFlipped: Bool { true }

    func show(_ tally: TaskFlow.Tally) {
        guard tally != self.tally else { return }
        self.tally = tally
        toolTip = tally.help
        setAccessibilityLabel(toolTip)
        needsDisplay = true
    }

    private var blockedText: NSAttributedString? {
        tally.blocked > 0 ? NSAttributedString(string: "\(tally.blocked) blocked", attributes: [.font: KitType.groupLabel.nsFont, .foregroundColor: Ink.blockedTextNS]) : nil
    }

    private var countText: NSAttributedString {
        NSAttributedString(string: "\(tally.done)/\(tally.total)", attributes: [.font: KitType.meta.nsFont, .foregroundColor: Ink.secondaryTextNS])
    }

    /// Its parts' width, whole.
    var naturalWidth: CGFloat {
        let blocked = blockedText.map { ceil($0.size().width) + Space.sm } ?? 0
        return blocked + Metric.blockBar + Space.sm + ceil(countText.size().width)
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        if let blocked = blockedText {
            let size = blocked.size()
            blocked.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
            x += ceil(size.width) + Space.sm
        }
        let height = Space.xs
        let bar = NSRect(x: x, y: (bounds.height - height) / 2, width: Metric.blockBar, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bar, xRadius: height / 2, yRadius: height / 2).addClip()
        Ink.labelFillNS.setFill()
        bar.fill()
        let total = CGFloat(max(tally.total, 1))
        var segment = bar.minX
        let rich = Look.shared.richMarks
        for (count, color) in [(tally.done, Ink.doneNS), (tally.doing, Ink.doingNS), (tally.blocked, Ink.blockedNS)] where count > 0 {
            let width = bar.width * CGFloat(count) / total
            let part = NSRect(x: segment, y: bar.minY, width: width, height: bar.height)
            // Richer marks (Settings › Appearance): lit from above, as the SwiftUI bar.
            if rich, let gradient = NSGradient(starting: color.markTop, ending: color) {
                gradient.draw(in: part, angle: 90)
            } else {
                color.setFill()
                part.fill()
            }
            segment += width
        }
        NSGraphicsContext.restoreGraphicsState()
        x += Metric.blockBar + Space.sm
        let count = countText
        count.draw(at: NSPoint(x: x, y: (bounds.height - count.size().height) / 2))
    }

    override func isAccessibilityElement() -> Bool { started }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The tasks a task is blocked by, still open: a red capsule each, "⊘ T-268", first at its card's end; three, then "+2"
/// (2026-11-10). A click on one selects that task and brings it into view; on "+2", a menu of the others.
final class BlockersView: NSView, NSViewToolTipOwner {
    struct Chip: Equatable {
        /// The blocking tasks it stands for: one, or the rest behind "+2".
        var ids: [Int]
        var text: String
        var help: String
    }

    static let shown = 3
    private(set) var chips: [Chip] = []
    private var frames: [NSRect] = []

    nonisolated override var isFlipped: Bool { true }

    /// The blocking tasks' keys, for the UI test: "T-268, T-269".
    var keys: String { chips.flatMap(\.ids).map { "T-\($0)" }.joined(separator: ", ") }

    func show(_ blockers: [(id: Int, title: String)]) {
        var chips = blockers.prefix(blockers.count > Self.shown ? Self.shown - 1 : Self.shown).map { Chip(ids: [$0.id], text: "T-\($0.id)", help: "Blocked by T-\($0.id) \($0.title): click to show it") }
        let rest = blockers.dropFirst(chips.count)
        if !rest.isEmpty {
            chips.append(Chip(ids: rest.map(\.id), text: "+\(rest.count)", help: "Also blocked by " + rest.map { "T-\($0.id) \($0.title)" }.joined(separator: ", ")))
        }
        guard chips != self.chips else { return }
        self.chips = chips
        needsDisplay = true
        refreshHints()
    }

    private var font: NSFont { KitType.meta.nsFont }
    private var markSide: CGFloat { Metric.glyphSlot - Space.xs }

    private func width(_ chip: Chip) -> CGFloat {
        let mark = chip.ids.count == 1 ? markSide + Space.xs : 0
        return Space.sm + mark + ceil((chip.text as NSString).size(withAttributes: [.font: font]).width) + Space.sm
    }

    /// The chips' width, side by side.
    var naturalWidth: CGFloat {
        chips.isEmpty ? 0 : chips.map(width).reduce(0, +) + Space.xs * CGFloat(chips.count - 1)
    }

    private func layoutFrames() -> [NSRect] {
        var x: CGFloat = 0
        return chips.map { chip in
            let width = width(chip)
            defer { x += width + Space.xs }
            return NSRect(x: x, y: 0, width: width, height: bounds.height)
        }
    }

    /// Each chip, in this view's coordinates: their hover plates.
    var chipFrames: [NSRect] { layoutFrames() }

    /// The blocking tasks under a point in this view.
    func ids(at point: NSPoint) -> [Int]? {
        for (frame, chip) in zip(layoutFrames(), chips) where frame.contains(point) { return chip.ids }
        return nil
    }

    /// The middle of the chip that stands for a task, in window coordinates, for the UI test.
    func windowPoint(of id: Int) -> NSPoint? {
        for (frame, chip) in zip(layoutFrames(), chips) where chip.ids.contains(id) { return convert(NSPoint(x: frame.midX, y: frame.midY), to: nil) }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        for (frame, chip) in zip(layoutFrames(), chips) {
            let capsule = NSBezierPath(roundedRect: frame, xRadius: frame.height / 2, yRadius: frame.height / 2)
            Ink.labelFillNS.setFill()
            capsule.fill()
            var x = frame.minX + Space.sm
            if chip.ids.count == 1, let mark = KitIcon.blocked.nsImage(.mark) {
                let rect = NSRect(x: x, y: frame.midY - markSide / 2, width: markSide, height: markSide)
                mark.tinted(Ink.blockedNS).drawCentered(in: rect)
                x += markSide + Space.xs
            }
            let text = NSAttributedString(string: chip.text, attributes: [.font: font, .foregroundColor: Ink.blockedTextNS])
            text.draw(at: NSPoint(x: x, y: frame.midY - text.size().height / 2))
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshHints()
    }

    private func refreshHints() {
        removeAllToolTips()
        frames = layoutFrames()
        for frame in frames { addToolTip(frame, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        for (frame, chip) in zip(frames, chips) where frame.contains(point) { return chip.help }
        return ""
    }

    override func isAccessibilityElement() -> Bool { !chips.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { "Blocked by " + keys }
}

/// The project and tags after a title: colored chips, whole, as many as fit.
class LabelStripView: NSView {
    /// A chip; no color and no text: the icon alone, quiet.
    struct Label: Equatable {
        let text: String
        let color: LabelColor?
        let icon: NSImage?
    }

    var labels: [Label] = [] { didSet { if labels != oldValue { needsDisplay = true } } }
    /// One image each, so labels compare equal from one refresh to the next.
    static let projectIcon = KitIcon.project.nsImage(.mark)
    static let tagIcon = KitIcon.tag.nsImage(.mark)

    nonisolated override var isFlipped: Bool { true }

    private let font = KitType.secondary.nsFont

    /// A tag shows its color as a dot; a project as its tinted symbol.
    private func isTag(_ label: Label) -> Bool { label.icon === Self.tagIcon && label.color != nil }

    private func width(_ label: Label) -> CGFloat {
        let text = textWidth(label.text)
        let mark = isTag(label) ? Metric.labelDot : Metric.pillIcon
        let icon = label.icon == nil ? 0 : mark + (label.text.isEmpty ? 0 : Space.xs + 1)
        return text + icon + (label.color == nil ? 0 : Metric.pillPadding * 2)
    }

    /// Text widths by font size, measured once: rows lay out and draw their chips on every update.
    private static var textWidths: [String: CGFloat] = [:]

    private func textWidth(_ text: String) -> CGFloat {
        let key = "\(font.pointSize) \(text)"
        if let width = Self.textWidths[key] { return width }
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        if Self.textWidths.count >= 2000 { Self.textWidths.removeAll() }
        Self.textWidths[key] = width
        return width
    }

    /// Every chip, side by side.
    var naturalWidth: CGFloat { labels.isEmpty ? 0 : labels.map(width).reduce(0, +) + CGFloat(labels.count - 1) * Space.xs }
    var firstWidth: CGFloat { labels.first.map(width) ?? 0 }

    /// How many chips its width shows whole, as drawn.
    var shownCount: Int {
        var x: CGFloat = 0
        for (index, label) in labels.enumerated() {
            x += width(label)
            if x > bounds.width + 0.5 { return index }
            x += Space.xs
        }
        return labels.count
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        for label in labels {
            let chip = width(label)
            guard x + chip <= bounds.width + 0.5 else { break }
            let rect = NSRect(x: x, y: 0, width: chip, height: bounds.height)
            // A neutral capsule; the label's color is only in its mark, so a row stays calm.
            if label.color != nil {
                Ink.labelFillNS.setFill()
                NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
            }
            var textX = x + (label.color == nil ? 0 : Metric.pillPadding)
            if isTag(label), let color = label.color {
                let side = Metric.labelDot
                color.baseNS.setFill()
                NSBezierPath(ovalIn: NSRect(x: textX, y: (bounds.height - side) / 2, width: side, height: side)).fill()
                textX += side + Space.xs + 1
            } else if let icon = label.icon {
                let side = Metric.pillIcon
                let iconRect = NSRect(x: textX, y: (bounds.height - side) / 2, width: side, height: side)
                icon.tinted(label.color?.textNS ?? Ink.quietMarkNS).drawCentered(in: iconRect)
                textX += side + Space.xs + 1
            }
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Ink.secondaryTextNS]
            let size = (label.text as NSString).size(withAttributes: attributes)
            (label.text as NSString).draw(at: NSPoint(x: textX, y: (bounds.height - size.height) / 2), withAttributes: attributes)
            x += chip + Space.xs
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { !labels.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { "Tags: " + labels.map(\.text).joined(separator: ", ") }
}

/// The task's project as its chip, or a quiet project icon when the task is in none: a click picks the project.
final class ProjectButton: LabelStripView {
    private(set) var project: String?
    var projects: () -> [String] = { [] }
    var onPick: (String?) -> Void = { _ in }
    private var popover: NSPopover?

    /// The project's chip; none, and none from a parent: the icon alone; else nothing.
    func show(_ project: String?, color: LabelColor?, inherited: Bool) {
        self.project = project
        labels = if let project { [LabelStripView.Label(text: project, color: color, icon: Self.projectIcon)] }
            else if inherited { [] } else { [LabelStripView.Label(text: "", color: nil, icon: Self.projectIcon)] }
        toolTip = project.map { "\($0): click to change the project" } ?? "Pick a project"
    }

    override func hitTest(_ point: NSPoint) -> NSView? { !labels.isEmpty && frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) {
        HoverPlateView.pressing(self) {
            showMenu()
            takeRelease()
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityLabel() -> String? { "Project: \(project ?? "none")" }
    override func accessibilityPerformPress() -> Bool { showMenu(); return true }

    /// None, the projects, the current one checked, then New Project…, under the chip.
    func showMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ value: String?, action: Selector = #selector(pick(_:))) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = value != nil && value == project ? .on : .off
            menu.addItem(item)
        }
        add("None", nil)
        menu.items.last?.isEnabled = project != nil
        menu.items.last?.state = project == nil ? .on : .off
        menu.addItem(.separator())
        for name in projects() { add(name, name) }
        menu.addItem(.separator())
        add("New Project…", nil, action: #selector(newProject))
        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + Space.xs), in: self)
    }

    @objc private func pick(_ item: NSMenuItem) { onPick(item.representedObject as? String) }

    @objc private func newProject() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: NewProjectField { [weak self] name in
            self?.popover?.close()
            self?.popover = nil
            if let name { self?.onPick(name) }
        })
        self.popover = popover
        popover.show(relativeTo: bounds, of: self, preferredEdge: .maxY)
    }
}

/// A task's key on its quiet pill, as `KeyLabel` draws it (T-874): a click copies its line ("Task T-12: Title"), as Copy
/// does, and it turns the accent color a moment. Its frame may be wider than its pill: the list's key column.
final class KeyField: NSTextField {
    var copied = "" { didSet { if copied != oldValue, flashes == shownFlash { toolTip = help } } }
    private var flashes = 0
    private var shownFlash = 0

    override class var cellClass: AnyClass? { get { KeyCell.self } set {} }

    /// The pill around its digits, in its own coordinates.
    var pill: NSRect {
        let width = Self.width(stringValue, font: font)
        return NSRect(x: 0, y: (bounds.height - Metric.chipHeight) / 2, width: min(width, bounds.width), height: Metric.chipHeight)
    }

    /// A pill's width for a key.
    static func width(_ key: String, font: NSFont?) -> CGFloat {
        ceil((key as NSString).size(withAttributes: [.font: font ?? KitType.key.nsFont]).width) + 2 * Metric.keyPad
    }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.width(stringValue, font: font), height: Metric.chipHeight) }

    override func draw(_ dirtyRect: NSRect) {
        let pill = pill
        Ink.labelFillNS.setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        super.draw(dirtyRect)
    }


    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard !copied.isEmpty else { return }
        HoverPlateView.pressing(self) { copyLine() }
    }

    private func copyLine() {
        Pasteboard.copy(copied)
        flashes += 1
        let flash = flashes
        textColor = Ink.accentNS
        toolTip = "Copied"
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: "Copied \(stringValue)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.copiedSeconds) { [weak self] in
            guard let self, self.flashes == flash else { return }
            self.textColor = Ink.secondaryTextNS
            self.shownFlash = flash
            self.toolTip = self.help
        }
        takeRelease()
    }

    var help: String { "Click to copy \u{201C}\(copied)\u{201D}" }
}

/// A key's digits inside its pill, centered on its height.
final class KeyCell: NSTextFieldCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        let text = NSAttributedString(string: stringValue, attributes: [.font: font ?? KitType.key.nsFont,
                                                                         .foregroundColor: textColor ?? Ink.secondaryTextNS])
        let size = text.size()
        text.draw(at: NSPoint(x: cellFrame.minX + Metric.keyPad, y: cellFrame.midY - size.height / 2))
    }
}

/// A task's card (2026-11-10, T-372): its first line (the face's slot, the outline's; status glyph, key, reminder, title,
/// project and tags, then at its end the tasks blocking it, its links, its block's progress and its fold chevron), then a
/// Blocked reason, and its description when shown. A story's header is one line, its title first; folded, or its filter on,
/// its progress under it (T-962).
final class TaskCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("task-cell")
    /// The face's slot at the line's start, every card's (2026-11-10).
    static var faceSlot: CGFloat { Metric.faceRow + Space.sm }
    /// Where the lines under the first start: after the face and the status glyph.
    static var titleX: CGFloat { faceSlot + Metric.glyphSlot + Space.sm }

    /// A card's size: a subtask's line, a top-level task's taller line, a story's header.
    enum Size { case line, root, big }

    /// Where a card's first line sits, from the card's top.
    static func lineTop(_ size: Size) -> CGFloat {
        switch size {
        case .line: (Metric.outlineRow - Metric.cardLine) / 2
        case .root: Metric.rootCardPadding
        // Its padding to the face, which stands out of the line by a point above and below.
        case .big: Metric.bigCardPadding + (Metric.faceRow - Metric.cardLine) / 2
        }
    }

    /// What a card shows, top to bottom.
    struct Stack: Equatable {
        var size = Size.line
        var reason = false
        var story = false
        var description = false

        var big: Bool { size == .big }

        /// The card's height, its description left out.
        var height: CGFloat { descriptionTop + bottom }

        /// Where the description starts, under the rest.
        var descriptionTop: CGFloat {
            var top = TaskCell.lineTop(size) + Metric.cardLine
            if reason { top += Metric.reasonLine }
            if story { top += TaskCell.progressGap + Metric.storyProgress }
            return top
        }

        /// Under the rest: a story header's padding under what's under its line, else as much as above its line.
        var bottom: CGFloat { big && (story || reason || description) ? Metric.bigCardPadding : TaskCell.lineTop(size) }
    }

    /// From the line to a folded story's progress: its padding, under the face that stands out of the line.
    static var progressGap: CGFloat { lineTop(.big) }

    /// `folded`: a story whose subtasks hide, or its filter on: its progress shows under its line (T-962).
    static func stack(_ model: AppModel, _ id: Int, size: Size, description: Bool, folded: Bool) -> Stack {
        Stack(size: size, reason: reason(model, id) != nil,
              story: size == .big && folded && !model.taskTree.children(of: id).isEmpty, description: description)
    }

    /// A Blocked task's reason, shown under its title; "Blocked" when no one said why.
    static func reason(_ model: AppModel, _ id: Int) -> String? {
        guard let task = model.task(id), task.blocked, task.status != .done else { return nil }
        let reason = task.blockedReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return reason.isEmpty ? "Blocked" : reason
    }

    let glyph = GlyphButton()
    let title = TitleField()
    /// The project after the key on a story's header, after the title on a subtask in another project: a click picks it.
    let project = ProjectButton()
    /// The tags, as colored chips.
    let labels = LabelStripView()
    /// A block's progress, or a folded task's, at its line's end.
    let progress = BlockProgressView()
    /// A reminder that links the task, after its key (T-311).
    let reminderMark = PlateButton()
    /// The fold chevron at the card's top right: its subtasks shown or hidden (2026-11-12).
    let fold = PlateButton()
    /// Beside the chevron, or a story's filter button: shows or hides the task's description in its card, on every card that has one.
    let note = PlateButton()
    /// Beside the chevron, on a story with subtasks: on, its tree shows only its Blocked and doing tasks (2026-11-12).
    let filter = PlateButton()
    private var reminderNotice: Notice?
    let key = KeyField(labelWithString: "")
    /// How many days a top-level task has been doing, before its end controls: hides first (T-934).
    let age = NSTextField(labelWithString: "")
    /// The tasks it's blocked by, still open: "T-268, T-269", first at the line's end.
    let blockers = BlockersView()
    /// A Blocked task's reason, under its title.
    let reason = NSTextField(labelWithString: "")
    private let reasonMark = NSImageView()
    /// A top-level task's progress, under its title.
    private(set) var storyHost: NSHostingView<HostedRow>?
    private(set) var descriptionHost: NSHostingView<HostedRow>?
    /// The task's PRs, issues, files, artifacts, Slack messages and web pages, at the line's end.
    let links = LinkTokensView()
    /// Under its controls: the plate under the pointer (DESIGN.md §12, Hover).
    let plate = HoverPlateView()
    private(set) var id: Int?
    private weak var coordinator: OutlineCoordinator?
    private weak var model: AppModel?
    private(set) var stack = Stack()
    private var shownDescription = false
    /// Its links hid for want of room, as last logged (T-377).
    private var linksDropped = false
    private var isSelectedRow: Bool { (superview as? NSTableRowView)?.isSelected ?? false }
    /// The card's end holds its chevron: the first line stops before it.
    var expandable = false { didSet { if expandable != oldValue { needsLayout = true } } }
    /// Its subtasks show: the chevron points down.
    var open = true
    /// A story with subtasks: its filter button shows.
    var filterable = false { didSet { if filterable != oldValue { needsLayout = true } } }
    /// Space above the card: from the one before, the trays that close and its own tray's padding.
    var gap: CGFloat = 0 { didSet { if gap != oldValue { needsLayout = true } } }

    nonisolated override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        glyph.toolTip = "Change the status"
        title.isBordered = false
        title.drawsBackground = false
        title.isEditable = true
        title.isSelectable = true
        title.focusRingType = .none
        title.lineBreakMode = .byTruncatingTail
        title.usesSingleLineMode = true
        title.cell?.isScrollable = false
        title.cell?.wraps = false
        title.allowsExpansionToolTips = true
        title.placeholderString = "New task"
        title.setAccessibilityLabel("Task title")
        textField = title
        reminderMark.isBordered = false
        reminderMark.image = KitIcon.reminder.nsImage(.mark)
        reminderMark.target = self
        reminderMark.action = #selector(showReminder)
        reminderMark.isHidden = true
        fold.isBordered = false
        fold.target = self
        fold.action = #selector(toggleFold)
        fold.contentTintColor = Ink.secondaryTextNS
        note.isBordered = false
        note.target = self
        note.action = #selector(toggleNote)
        note.image = KitIcon.description.nsImage(.mark)
        note.wantsLayer = true
        note.layer?.cornerRadius = Radius.chip
        filter.isBordered = false
        filter.target = self
        filter.action = #selector(toggleFilter)
        filter.wantsLayer = true
        filter.layer?.cornerRadius = Radius.chip
        key.font = KitType.key.nsFont
        key.textColor = Ink.secondaryTextNS
        key.setAccessibilityLabel("Copy the task's line")
        age.font = KitType.meta.nsFont
        age.textColor = Ink.secondaryTextNS
        reason.font = KitType.secondary.nsFont
        reason.textColor = Ink.blockedTextNS
        reason.lineBreakMode = .byTruncatingTail
        reasonMark.image = KitIcon.blocked.nsImage(.mark)
        reasonMark.contentTintColor = Ink.blockedNS
        reasonMark.imageScaling = .scaleProportionallyDown
        addSubview(plate)
        for view in [glyph, key, reminderMark, fold, note, filter, title, project, labels, blockers, links, progress, age, reasonMark, reason] as [NSView] {
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(model: AppModel, id: Int, coordinator: OutlineCoordinator, hovered: Bool) {
        PerfCount.count("row dress")
        guard let task = model.task(id) else { return }
        self.model = model
        self.coordinator = coordinator
        let changed = self.id == id && glyph.status != task.status
        self.id = id
        title.task = id
        title.delegate = coordinator
        let size = coordinator.size(of: id)
        let big = size == .big
        title.font = (big ? KitType.storyTitle : size == .root ? KitType.titleStrong : KitType.title).nsFont
        title.textColor = task.status == .done ? Ink.secondaryTextNS : Ink.textNS
        // A title being edited keeps what's typed.
        if title.currentEditor() == nil, title.stringValue != task.title { title.stringValue = task.title }
        glyph.status = task.status
        let flow = model.taskFlow
        let state = flow.state(id)
        // The glyph is always the status (2026-11-10): Blocked shows as the red edge and its reason, blocked by as its chips.
        glyph.hold = nil
        let open = flow.openBlockers(id)
        blockers.show(open.compactMap { other in model.task(other).map { (id: other, title: $0.title) } })
        let because = Self.reason(model, id)
        reason.stringValue = because ?? ""
        reason.toolTip = because
        shownDescription = coordinator.descriptionShown(id)
        stack = Self.stack(model, id, size: size, description: shownDescription, folded: coordinator.showsProgress(id))
        // Its hosted views observe the model themselves: made again only for another task (T-891).
        if stack.story {
            if let storyHost, storyHost.rootView.id == id {} else {
                let view = HostedRow(id: id, view: AnyView(StorySummary(id: id).environment(model)))
                PerfCount.count("row host")
                if let storyHost { storyHost.rootView = view } else {
                    let host = NSHostingView(rootView: view)
                    host.sizingOptions = []
                    addSubview(host)
                    storyHost = host
                }
            }
        } else if let storyHost {
            storyHost.removeFromSuperview()
            self.storyHost = nil
        }
        if changed { glyph.pop() }
        glyph.onPick = { [weak model] status in model?.setStatus(id, status) }
        glyph.onNext = { [weak model] in model?.nextStatus([id]) }
        glyph.toolTip = (state == .blocked ? "Blocked, " : state == .blockedBy ? "Blocked by \(blockers.keys), " : "")
            + "\(task.status.title): click for the next status (⌘Return), ⌥-click to pick one"
            // An open story's progress, which its card no longer shows (T-962).
            + (big && !stack.story ? "\n" + flow.tally(of: id).summary : "")
        // The project on a story's header; on a subtask only when it isn't its parent's: one mark per meaning.
        let parent = model.taskTree.parent(of: id)
        let own = task.project.flatMap { project in parent.map { model.project(ofTask: $0) != project } ?? true ? project : nil }
        project.show(own, color: own.map { model.labelColor(.project, $0) }, inherited: false)
        project.projects = { [weak model] in model?.allProjects ?? [] }
        project.onPick = { [weak model] choice in model?.setProject(id, choice) }
        labels.labels = task.tags.map { LabelStripView.Label(text: $0, color: model.labelColor(.tag, $0), icon: LabelStripView.tagIcon) }
        reminderNotice = model.reminder(for: .task(id))
        if let notice = reminderNotice {
            let mark = model.reminderMark(notice)
            reminderMark.contentTintColor = mark.due ? Ink.needsYouNS : Ink.secondaryTextNS
            reminderMark.toolTip = mark.help
            reminderMark.setAccessibilityLabel(mark.help)
        }
        reminderMark.isHidden = reminderNotice == nil
        fold.isHidden = !expandable
        // An image set again measures the button again: only when it changes.
        if foldShown != self.open {
            foldShown = self.open
            fold.image = (self.open ? KitIcon.disclosed : KitIcon.disclosure).nsImage(.mark)
        }
        fold.toolTip = self.open ? "Hide its subtasks (←)" : "Show its subtasks (→)"
        fold.setAccessibilityLabel(fold.toolTip ?? "")
        let filtered = model.storyFilter.contains(id)
        filter.isHidden = !filterable
        if filterShown != filtered {
            filterShown = filtered
            filter.image = (filtered ? KitIcon.storyFilterOn : KitIcon.storyFilter).nsImage(.mark)
        }
        filter.contentTintColor = filtered ? Ink.textNS : Ink.secondaryTextNS
        filter.layer?.backgroundColor = filtered ? Ink.onFillNS.cgColor : nil
        filter.toolTip = filtered ? "Showing only its Blocked and doing tasks: click to show all" : "Show only its Blocked and doing tasks"
        filter.setAccessibilityLabel(filter.toolTip ?? "")
        note.isHidden = task.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        note.contentTintColor = shownDescription ? Ink.textNS : Ink.secondaryTextNS
        note.layer?.backgroundColor = shownDescription ? Ink.onFillNS.cgColor : nil
        note.toolTip = shownDescription ? "Hide the description (⇧Return)" : "Show the description (⇧Return)"
        note.setAccessibilityLabel(note.toolTip ?? "")
        links.show(LinkTokensView.tokens(model.outputs(ofTask: id).filter { $0.taskID == nil }, model: model))
        // A block's progress, or a folded task's: every level under it.
        progress.show(!big && !model.taskTree.children(of: id).isEmpty ? flow.tally(of: id) : TaskFlow.Tally())
        let days = parent == nil ? task.daysDoing(at: model.today) ?? 0 : 0
        age.stringValue = days > 0 ? "\(days)d" : ""
        age.toolTip = days > 0 ? task.doing.map { "Doing since " + $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) } : nil
        age.setAccessibilityLabel(age.toolTip)
        key.stringValue = task.key
        key.copied = model.line(of: .task(id))
        if shownDescription {
            if let descriptionHost, descriptionHost.rootView.id == id {} else {
                let view = HostedRow(id: id, view: AnyView(DescriptionBlock(id: id, root: coordinator.root).environment(model)))
                PerfCount.count("row host")
                if let descriptionHost { descriptionHost.rootView = view } else {
                    let host = NSHostingView(rootView: view)
                    host.sizingOptions = []
                    addSubview(host)
                    descriptionHost = host
                }
            }
        } else if let descriptionHost {
            descriptionHost.removeFromSuperview()
            self.descriptionHost = nil
        }
        // Laid out again only when what the line places changed: most updates change nothing a row shows.
        let placed = Placed(title: task.title, stack: stack, reminder: reminderNotice == nil, expandable: expandable, filterable: filterable,
                            note: note.isHidden, age: age.stringValue, tally: progress.tally, links: links.tokens, blockers: open, project: project.labels,
                            tags: labels.labels, key: task.key, keyWidth: keyWidth)
        if placed != self.placed {
            self.placed = placed
            needsLayout = true
        }
    }

    /// What the first line places, as last laid out.
    private struct Placed: Equatable {
        var title: String
        var stack: Stack
        var reminder: Bool
        var expandable: Bool
        var filterable: Bool
        var note: Bool
        var age: String
        var tally: TaskFlow.Tally
        var links: [LinkTokensView.Token]
        var blockers: [Int]
        var project: [LabelStripView.Label]
        var tags: [LabelStripView.Label]
        var key: String
        var keyWidth: CGFloat
    }

    private var placed: Placed?
    private var foldShown: Bool?
    private var filterShown: Bool?

    /// What VoiceOver reads, made when it asks: its key and title, status, project, tags and subtasks done.
    override func accessibilityLabel() -> String? {
        guard let id, let model, let task = model.task(id) else { return nil }
        let below = model.taskTree.subtree(of: id).filter { $0 != id }.compactMap { model.task($0) }
        var spoken = ["\(task.key) \(task.title)", task.status.title]
        if let project = task.project ?? model.project(ofTask: id) { spoken.append("project \(project)") }
        if !task.tags.isEmpty { spoken.append("tags " + task.tags.joined(separator: ", ")) }
        if !below.isEmpty { spoken.append("\(below.filter { $0.status == .done }.count) of \(below.count) subtasks done") }
        return spoken.joined(separator: ", ")
    }

    /// The row's commands, for VoiceOver: what the menu has.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let id, let model else { return nil }
        let actions: [(String, () -> Void)] = [
            ("Open", { model.open(.task(id)) }),
            ("Next Status", { model.nextStatus([id]) }),
            ("Show or Hide Description", { model.toggleDescription(id) }),
            ("Add Subtask", { [weak self] in self?.addSubtask() }),
            ("Remind Me…", { model.beginReminder(about: .task(id)) }),
            (model.task(id)?.status == .backlog ? "Move Out of the Backlog" : "Move to Backlog", { model.toggleBacklog([id]) }),
            ("Archive", { model.archive([id]) }),
            ("Start Session…", { model.beginStart(task: id) }),
            ("Delete", { model.deleteTasks([id]) }),
        ]
        return actions.map { name, run in NSAccessibilityCustomAction(name: name) { run(); return true } }
    }

    /// A column as wide as the list's longest key, so sibling titles share their left edge (2026-11-11).
    var keyWidth: CGFloat {
        let longest = coordinator?.longestKey ?? key.stringValue
        let text = longest.count > key.stringValue.count ? longest : key.stringValue
        return KeyField.width(text, font: key.font)
    }

    /// Nothing shows or hides under the pointer (2026-11-10): the card reads the same.
    func setHovered(_ value: Bool) {}


    /// The links under a point in window coordinates, with their task, and whether a click picks among them ("+N", or several).
    func links(at point: NSPoint) -> (routes: [ModalRoute], task: Int, picks: Bool)? {
        guard let id, !links.isHidden else { return nil }
        let local = links.convert(point, from: nil)
        guard let token = links.token(at: local) else { return nil }
        return (token.routes, id, token.picks || token.routes.count > 1)
    }

    /// The blocking tasks under a point in window coordinates: one chip's, or the rest behind "+2".
    func blockers(at point: NSPoint) -> [Int]? {
        guard !blockers.isHidden else { return nil }
        return blockers.ids(at: blockers.convert(point, from: nil))
    }

    /// The status glyph, the project or the key under a click, in window coordinates.
    func button(at point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let hit = hitTest(superview.convert(point, from: nil))
        return hit === glyph || hit === project || hit === key || hit === fold || hit === note || hit === filter ? hit : nil
    }

    /// The room the chevron and the description button take at the first line's end: both, on every card, so they line up
    /// (2026-11-10); a story's filter button beside them.
    private var endReserve: CGFloat { (filterable ? 3 : 2) * Metric.cardEndControl + (filterable ? 2 : 1) * Space.xs + Space.sm }

    override func layout() {
        super.layout()
        PerfCount.count("row layout")
        let slot = Metric.glyphSlot
        let top = gap + Self.lineTop(stack.size)
        let line = Metric.cardLine
        func centered(_ height: CGFloat) -> CGFloat { top + (line - height) / 2 }
        glyph.frame = NSRect(x: Self.faceSlot, y: centered(slot), width: slot, height: slot)
        key.frame = NSRect(x: Self.titleX, y: centered(Metric.chipHeight), width: keyWidth, height: Metric.chipHeight)
        var x = key.frame.maxX + Space.sm
        if !reminderMark.isHidden {
            reminderMark.frame = NSRect(x: x - Space.xs, y: centered(slot), width: slot, height: slot)
            x += slot
        }
        if expandable { fold.frame = NSRect(x: bounds.width - Metric.cardEndControl, y: top, width: Metric.cardEndControl, height: line) }
        let side = Metric.cardEndControl
        // Right to left: the chevron, a story's filter button, the description button (2026-11-12).
        func endSlot(_ index: CGFloat) -> NSRect { NSRect(x: bounds.width - index * side - (index - 1) * Space.xs, y: centered(side), width: side, height: side) }
        if filterable { filter.frame = endSlot(2) }
        if !note.isHidden { note.frame = endSlot(filterable ? 3 : 2) }
        // The line's end, right to left; what doesn't fit hides, the title truncating first.
        var right = bounds.width - endReserve
        let minimumTitle = Metric.titleMinimum
        func place(_ view: NSView, width: CGFloat, height: CGFloat) {
            let fits = width > 0 && right - width - x >= minimumTitle
            view.isHidden = !fits
            guard fits else { return }
            right -= width
            view.frame = NSRect(x: right, y: centered(height), width: width, height: height)
            right -= Space.md
        }
        // The days in doing sit next to the end controls and hide first: they keep their room only while all else fits whole.
        let ageWidth = age.stringValue.isEmpty ? 0 : ceil(age.intrinsicContentSize.width)
        let others = [progress.started ? progress.naturalWidth : 0, links.tokens.isEmpty ? 0 : links.width(compact: false), blockers.naturalWidth]
            .filter { $0 > 0 }.reduce(0) { $0 + $1 + Space.md }
        if ageWidth > 0, right - ageWidth - Space.md - others - x >= minimumTitle {
            place(age, width: ageWidth, height: ceil(age.intrinsicContentSize.height))
        } else {
            age.isHidden = true
        }
        place(progress, width: progress.started ? progress.naturalWidth : 0, height: line)
        links.compact = right - links.width(compact: false) - x < minimumTitle
        place(links, width: links.tokens.isEmpty ? 0 : links.width(compact: links.compact), height: line)
        let dropped = links.isHidden && !links.tokens.isEmpty
        if dropped != linksDropped, let id {
            linksDropped = dropped
            if dropped { AppLog.write("T-\(id): its links hide, \(Int(right - x)) pt left on its line\(isSelectedRow ? ", selected" : "")", to: "outline.log") }
        }
        place(blockers, width: blockers.naturalWidth, height: Metric.chipHeight + 1)
        let chipY = centered(Metric.chipHeight)
        let projectWidth = project.project == nil ? 0 : project.naturalWidth
        let tagsWidth = labels.naturalWidth
        let available = max(right - x, 40)
        let labelsWidth = projectWidth + tagsWidth + (projectWidth > 0 && tagsWidth > 0 ? Space.xs : 0)
        let editing = title.currentEditor() != nil
        let text = title.stringValue.isEmpty ? (title.placeholderString ?? "") : title.stringValue
        let natural = ceil((text as NSString).size(withAttributes: [.font: title.font ?? KitType.title.nsFont]).width) + Space.sm
        // At rest the title keeps its whole width first: the tags hide, then the project (T-968); selected, or edited, the
        // chips keep their room down to the title's minimum, so their clicks stay reachable.
        let chipsFirst = editing || isSelectedRow
        let roomForLabels = chipsFirst && labelsWidth > 0 ? min(labelsWidth + Space.sm, max(available - minimumTitle, 0)) : 0
        let titleWidth = editing ? min(max(natural, available - roomForLabels), available) : min(natural, available - roomForLabels)
        let titleHeight = ceil(title.intrinsicContentSize.height)
        title.frame = NSRect(x: x, y: centered(titleHeight), width: max(titleWidth, 40), height: titleHeight)
        x = title.frame.maxX + Space.sm
        project.isHidden = projectWidth == 0 || right - x < projectWidth
        var tagsX = x
        if !project.isHidden {
            project.frame = NSRect(x: x, y: chipY, width: projectWidth, height: Metric.chipHeight)
            tagsX = project.frame.maxX + Space.xs
        }
        labels.isHidden = tagsWidth == 0 || (projectWidth > 0 && project.isHidden) || right - tagsX < labels.firstWidth
        if !labels.isHidden { labels.frame = NSRect(x: tagsX, y: chipY, width: min(tagsWidth, right - tagsX), height: Metric.chipHeight) }
        title.toolTip = hiddenChipsTip(tagsShown: labels.isHidden ? 0 : labels.shownCount)
        // Under the first line: a Blocked reason, a folded story's progress.
        var below = top + line
        let underX = Self.titleX
        reason.isHidden = !stack.reason
        reasonMark.isHidden = reason.isHidden
        if stack.reason {
            let height = ceil(reason.intrinsicContentSize.height)
            let mark = slot - Space.xs
            reasonMark.frame = NSRect(x: underX, y: below + (Metric.reasonLine - mark) / 2, width: mark, height: mark)
            reason.frame = NSRect(x: underX + mark + Space.xs, y: below + (Metric.reasonLine - height) / 2,
                                  width: max(bounds.width - underX - mark - Space.xs, 0), height: height)
            below += Metric.reasonLine
        }
        if let storyHost {
            below += Self.progressGap
            storyHost.frame = NSRect(x: underX, y: below, width: max(bounds.width - underX, 0), height: Metric.storyProgress)
        }
        if let descriptionHost {
            let start = gap + stack.descriptionTop
            descriptionHost.frame = NSRect(x: underX, y: start, width: max(bounds.width - underX, 0),
                                           height: max(bounds.height - start - stack.bottom, 0))
        }
        plate.frame = bounds
        plate.spots = plateSpots()
    }

    /// The whole title and the project and tags its line has no room for; none when all show.
    private func hiddenChipsTip(tagsShown: Int) -> String? {
        var hidden = project.isHidden ? [project.project].compactMap(\.self) : []
        hidden += labels.labels.dropFirst(tagsShown).map { "#" + $0.text }
        return hidden.isEmpty ? nil : title.stringValue + "\n" + hidden.joined(separator: " · ")
    }

    /// A spot per control on the first line, in its own shape (DESIGN.md §12, Hover).
    private func plateSpots() -> [HoverPlateView.Spot] {
        let around = CGSize(width: Metric.plateOutset, height: Metric.plateOutset)
        var spots: [HoverPlateView.Spot?] = [HoverPlateView.Spot.around(glyph, in: plate, .circle, outset: around)]
        if !key.isHidden, !key.copied.isEmpty {
            // Its pill, deeper under the pointer.
            spots.append(HoverPlateView.Spot(rect: plate.convert(key.pill, from: key), shape: .capsule))
        }
        spots.append(HoverPlateView.Spot.around(reminderMark, in: plate, .chip))
        if !project.labels.isEmpty { spots.append(HoverPlateView.Spot.around(project, in: plate, project.project == nil ? .chip : .capsule)) }
        if !blockers.isHidden {
            for frame in blockers.chipFrames { spots.append(HoverPlateView.Spot(rect: plate.convert(frame, from: blockers), shape: .capsule)) }
        }
        if !links.isHidden {
            let height = Metric.rowAction
            for frame in links.tokenFrames {
                let rect = NSRect(x: frame.minX, y: frame.midY - height / 2, width: frame.width, height: height)
                spots.append(HoverPlateView.Spot(rect: plate.convert(rect, from: links), shape: .chip))
            }
        }
        let side = Metric.cardEndControl
        for button in [note, filter, fold] where !button.isHidden && button.frame.width > 0 {
            let rect = NSRect(x: button.frame.midX - side / 2, y: button.frame.midY - side / 2, width: side, height: side)
            spots.append(HoverPlateView.Spot(rect: plate.convert(rect, from: self), shape: .chip))
        }
        return spots.compactMap(\.self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The status glyph takes clicks over the line's height and the padding around it.
        let local = convert(point, from: superview)
        let area = NSRect(x: glyph.frame.minX - Space.xs / 2, y: glyph.frame.midY - Metric.outlineRow / 2, width: glyph.frame.width + Space.xs, height: Metric.outlineRow)
        if area.contains(local) { return glyph }
        // The empty part of the card drags it; the title selects on a click and edits on a double-click.
        let hit = super.hitTest(point)
        return hit === self || hit === links || hit === blockers ? nil : hit
    }

    @objc private func toggleFold() { if let id { coordinator?.toggleFold(id) } }
    /// Turns the story's filter on or off, the task selected as the click on its card does.
    @objc private func toggleFilter() {
        guard let id else { return }
        coordinator?.select(id)
        coordinator?.toggleFilter(id)
    }
    /// Shows or hides the description, the task selected as the click on its card does.
    @objc private func toggleNote() {
        guard let id else { return }
        coordinator?.select(id)
        model?.toggleDescription(id)
    }
    @objc private func showReminder() { if let reminderNotice { model?.showReminder(reminderNotice) } }
    private func addSubtask() {
        guard let id, let added = model?.addSubtask(to: id) else { return }
        coordinator?.beginEditing(added.id)
    }
}

/// A task's links at its card's line end, in one family (2026-11-10): a PR or an issue its state's icon, its number and,
/// for a PR, where it stands as a symbol (approved, changes requested, a draft); files, artifacts, Slack messages and web pages an icon
/// each, with a count when several. Same size, same weight, secondary: only a PR's or an issue's state colors it.
final class LinkTokensView: NSView, NSViewToolTipOwner {
    struct Token: Equatable {
        var routes: [ModalRoute]
        var icon: KitIcon?
        var tint: NSColor
        var text: String
        /// A PR's status as a symbol after its number, in its color (2026-11-10): dropped when the line is short.
        var mark: KitIcon?
        var markColor: NSColor?
        /// A line per link, whole.
        var help: String
        /// A PR's checks and review, under its title in the tooltip (T-945).
        var detail: String? = nil
        /// "+3": a click shows the menu to pick from, even for one (T-888).
        var picks = false

        /// Its tooltip, in lines read at a glance (T-429): one link's whole text wrapped, several links a cut line each.
        var tip: String {
            let lines = help.split(separator: "\n").map(String.init)
            guard lines.count > 1 else { return LineCut.wrap(help) + (detail.map { "\n" + $0 } ?? "") }
            return lines.map { LineCut.line($0, middle: routes.allSatisfy(\.isWeb)) }.joined(separator: "\n")
        }
    }

    /// A PR or an issue each, two of them, then "+3"; then a token per kind.
    static func tokens(_ routes: [ModalRoute], model: AppModel) -> [Token] {
        var tokens: [Token] = []
        let github = routes.filter { if case .github = $0 { true } else { false } }
        for route in github.prefix(2) {
            guard case .github(let url) = route else { continue }
            let item = model.githubItem(url)
            let mark = item.flatMap { PRMark.mark($0, waits: model.waitsForReview($0)) }
            tokens.append(Token(routes: [route], icon: GitHubStateIcon.icon(url, item),
                                tint: item.map(GitHubStateIcon.nsColor) ?? Ink.secondaryTextNS, text: model.shortTitle(of: route),
                                mark: mark?.icon, markColor: mark?.color,
                                help: model.title(of: route), detail: item.map(model.prDetails)))
        }
        if github.count > 2 {
            let rest = Array(github.dropFirst(2))
            tokens.append(Token(routes: rest, icon: nil, tint: Ink.secondaryTextNS, text: "+\(rest.count)",
                                help: rest.map(model.title(of:)).joined(separator: "\n"), picks: true))
        }
        let kinds: [(KitIcon, String, (ModalRoute) -> Bool)] = [
            (.file, "File", { if case .file = $0 { true } else { false } }),
            (.artifact, "Artifact", { if case .artifact = $0 { true } else { false } }),
            (.slack, "Slack", { if case .slack = $0 { true } else { false } }),
            (.link, "Web page", { if case .web = $0 { true } else { false } }),
        ]
        for (icon, kind, matches) in kinds {
            let group = routes.filter(matches)
            guard !group.isEmpty else { continue }
            tokens.append(Token(routes: group, icon: icon, tint: Ink.secondaryTextNS, text: group.count > 1 ? "\(group.count)" : "",
                                help: group.map { "\(kind): \(model.title(of: $0))" }.joined(separator: "\n")))
        }
        return tokens
    }

    private(set) var tokens: [Token] = []
    /// Without the PRs' status: the line is short.
    var compact = false { didSet { if compact != oldValue { needsDisplay = true; refreshHints() } } }
    private var frames: [NSRect] = []

    nonisolated override var isFlipped: Bool { true }

    func show(_ tokens: [Token]) {
        guard tokens != self.tokens else { return }
        self.tokens = tokens
        needsDisplay = true
        refreshHints()
    }

    private var font: NSFont { KitType.meta.nsFont }
    private var iconSide: CGFloat { Metric.glyphSlot - Space.xs }

    private func parts(_ token: Token, compact: Bool) -> (text: String, mark: KitIcon?) {
        (token.text, compact ? nil : token.mark)
    }

    private func width(_ token: Token, compact: Bool) -> CGFloat {
        let (text, mark) = parts(token, compact: compact)
        var width: CGFloat = token.icon == nil ? 0 : iconSide
        if !text.isEmpty { width += (token.icon == nil ? 0 : Space.xs - 1) + ceil((text as NSString).size(withAttributes: [.font: font]).width) }
        if mark != nil { width += Space.xs - 1 + iconSide }
        return width
    }

    /// The tokens' width, side by side.
    func width(compact: Bool) -> CGFloat {
        guard !tokens.isEmpty else { return 0 }
        return tokens.map { width($0, compact: compact) }.reduce(0, +) + Space.md * CGFloat(tokens.count - 1)
    }

    private func layoutFrames() -> [NSRect] {
        var x: CGFloat = 0
        return tokens.map { token in
            let width = width(token, compact: compact)
            defer { x += width + Space.md }
            return NSRect(x: x, y: 0, width: width, height: bounds.height)
        }
    }

    /// The middle of the token that holds a link, in window coordinates, for the UI test.
    func windowPoint(of route: ModalRoute) -> NSPoint? {
        for (frame, token) in zip(layoutFrames(), tokens) where token.routes.contains(route) {
            return convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        }
        return nil
    }

    /// Each token as its click takes it, in this view's coordinates: their hover plates.
    var tokenFrames: [NSRect] { layoutFrames().map { $0.insetBy(dx: -Space.xs / 2, dy: 0) } }

    /// The token under a point in this view.
    func token(at point: NSPoint) -> Token? {
        for (frame, token) in zip(layoutFrames(), tokens) where frame.insetBy(dx: -Space.xs / 2, dy: 0).contains(point) { return token }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        for (frame, token) in zip(layoutFrames(), tokens) {
            var x = frame.minX
            if let icon = token.icon, let image = icon.nsImage(.row) {
                // Its box centered on its slot, in its tint.
                image.tinted(token.tint).drawCentered(in: NSRect(x: x, y: 0, width: iconSide, height: bounds.height))
                x += iconSide + Space.xs - 1
            }
            let (text, mark) = parts(token, compact: compact)
            if !text.isEmpty {
                let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Ink.secondaryTextNS])
                let size = string.size()
                string.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
                x += ceil(size.width) + Space.xs
            }
            if let mark, let image = mark.nsImage(.row) {
                image.tinted(token.markColor ?? Ink.secondaryTextNS).drawCentered(in: NSRect(x: x - 1, y: 0, width: iconSide, height: bounds.height))
            }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshHints()
    }

    /// A tooltip over each token.
    private func refreshHints() {
        removeAllToolTips()
        frames = layoutFrames()
        for frame in frames { addToolTip(frame, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        for (frame, token) in zip(frames, tokens) where frame.contains(point) {
            return token.tip + (token.routes.count > 1 || token.picks ? "\nClick to pick one" : "\nClick to open")
        }
        return ""
    }

    override func isAccessibilityElement() -> Bool { !tokens.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { "Links: " + tokens.map(\.help).joined(separator: "; ") }
}

extension NSMenuItem {
    /// An item named by a link's or a task's title: one line, cut at a word (an address in the middle), the whole title in its tooltip (T-429).
    convenience init(cutting title: String, middle: Bool = false, action: Selector?) {
        let line = LineCut.line(title, middle: middle)
        self.init(title: line, action: action, keyEquivalent: "")
        if line != title { toolTip = LineCut.wrap(title) }
    }
}

extension ModalRoute {
    /// A web page, named by its address: cut in the middle.
    var isWeb: Bool { if case .web = self { true } else { false } }
}

// MARK: Faces column

/// The face of the session that matters most on the task, in its slot at the card's left (2026-11-10), its parent's
/// session too (T-452); a plain avatar when no session works on it. A click shows its
/// session's menu, or offers to start one.
final class FacesCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("faces-cell")
    private let faces = FaceStackView()
    let noSession = NoSessionFace()
    /// The face's plate under the pointer (DESIGN.md §12, Hover).
    let plate = HoverPlateView()
    private var start: () -> Void = {}
    /// The session whose face shows.
    var shownSession: String? { faces.faces.first?.session }
    /// Space above the task's card, and from its top to its first line.
    var gap: CGFloat = 0 { didSet { if gap != oldValue { needsLayout = true } } }
    var lineTop: CGFloat = 0 { didSet { if lineTop != oldValue { needsLayout = true } } }

    nonisolated override var isFlipped: Bool { true }

    /// The sessions a task's face stands for, the one that matters most first, its parent's too (T-452).
    static func sessions(_ model: AppModel, _ id: Int) -> [SessionItem] {
        model.byImportance(model.sessions(on: id, includeEnded: true))
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        // One face, the session that matters most: the tooltip names them all.
        faces.limit = OutlineCoordinator.faces
        faces.showsMore = false
        faces.clickable = true
        addSubview(plate)
        addSubview(faces)
        noSession.toolTip = "No session on this task: click to start one"
        noSession.setAccessibilityLabel("No session")
        noSession.isHidden = true
        addSubview(noSession)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(model: AppModel, id: Int) {
        let sessions = Self.sessions(model, id)
        faces.faces = sessions.map { session in
            FaceStackView.Face(spec: session.face, badge: session.waitsOnUser ? (session.isRunning && session.status.state == .failed ? .failed : .needsYou) : nil,
                               label: "\(session.name), \(session.isRunning ? session.status.title.lowercased() : "ended")" + (session.status.isNew ? ", new" : ""),
                               working: session.isWorking, ended: !session.isRunning, session: session.id)
        }
        onMenu = { [weak model] session, point, view in
            if let menu = model?.faceMenu(session, task: id) { FaceMenu.show(menu, session, point, view) }
        }
        faces.toolTip = sessions.isEmpty ? nil : (faces.toolTip.map { $0 + "\n" } ?? "") + "Click a face for its session's menu"
        let menuPoint = { [weak self] in self.map { NSPoint(x: $0.faces.frame.minX, y: $0.faces.frame.maxY + Space.xs) } ?? .zero }
        faces.press = { [weak self] in
            guard let self, let first = sessions.first else { return }
            self.onMenu(first.id, menuPoint(), self)
        }
        faces.faceActions = sessions.map { session in
            (name: "Menu for \(session.name)", run: { [weak self] in if let self { self.onMenu(session.id, menuPoint(), self) } })
        }
        faces.isHidden = faces.faces.isEmpty
        noSession.isHidden = !model.sessions(on: id, includeEnded: true).isEmpty
        start = { [weak model] in model?.beginStart(task: id) }
        needsLayout = true
    }

    /// Nothing shows under the pointer (2026-11-10): Start Session… is in the menu.
    func setHovered(_ value: Bool) {}

    /// A click on a face: its session's menu, at a point in this cell.
    var onMenu: (String, NSPoint, NSView) -> Void = { _, _, _ in }

    override func layout() {
        super.layout()
        let side = Metric.faceRow
        faces.frame = NSRect(x: 0, y: gap + lineTop + (Metric.cardLine - side) / 2, width: faces.contentWidth, height: side)
        noSession.frame = NSRect(x: 0, y: faces.frame.minY, width: side, height: side)
        let outset = Metric.plateOutset
        plate.frame = bounds.insetBy(dx: -outset, dy: -outset)
        let face = noSession.isHidden ? faces : noSession
        plate.spots = face.isHidden ? [] : [HoverPlateView.Spot(rect: plate.convert(face.frame, from: self).insetBy(dx: -outset, dy: -outset), shape: .face(side))]
    }

    /// The face shown, a session's or the plain avatar, in this cell.
    var faceFrame: NSRect { (noSession.isHidden ? faces : noSession).frame }

    /// The face takes the hit; the rest of the cell drags the card.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if !noSession.isHidden, noSession.frame.contains(local) { return noSession }
        return !faces.isHidden && faces.frame.insetBy(dx: -Space.xs, dy: 0).contains(local) ? faces : nil
    }

    override func mouseDown(with event: NSEvent) {
        HoverPlateView.pressing(self) { if click(event) { takeRelease() } }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A click on a face shows its session's menu at once. False when the click misses.
    func click(_ event: NSEvent) -> Bool {
        let local = convert(event.locationInWindow, from: nil)
        if !noSession.isHidden, noSession.frame.contains(local) {
            let menu = NSMenu()
            let item = NSMenuItem(title: "Start Session…", action: #selector(startSession), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            FaceMenu.show(menu, "no-session", NSPoint(x: noSession.frame.minX, y: noSession.frame.maxY + Space.xs), self)
            return true
        }
        guard !faces.isHidden, faces.frame.insetBy(dx: -Space.xs, dy: 0).contains(local),
              let session = faces.session(at: faces.convert(event.locationInWindow, from: nil)) ?? faces.faces.first?.session else { return false }
        onMenu(session, NSPoint(x: faces.frame.minX, y: faces.frame.maxY + Space.xs), self)
        return true
    }

    @objc private func startSession() { start() }
}

// MARK: Fields

/// A field that says when it takes the keyboard: its delegate hears of an edit only from the first key typed.
class FocusField: NSTextField {
    var onFocus: () -> Void = {}

    override func becomeFirstResponder() -> Bool {
        let taken = super.becomeFirstResponder()
        // Once its field editor has the keyboard.
        if taken { DispatchQueue.main.async { [weak self] in self?.onFocus() } }
        return taken
    }
}

// MARK: Hosted rows

/// SwiftUI in a row (headers, the filter bar, an empty line), with its clicks.
final class HostCell: NSTableCellView {
    private let host = NSHostingView(rootView: AnyView(EmptyView()))

    init() {
        super.init(frame: .zero)
        host.sizingOptions = []
        addSubview(host)
    }

    required init?(coder: NSCoder) { fatalError() }

    // The SwiftUI fills the cell whatever its row did: a header with no size shows nothing.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if host.frame != bounds { host.frame = bounds }
    }

    override func layout() {
        super.layout()
        if host.frame != bounds { host.frame = bounds }
    }

    private var shown: HostedKey?

    /// A root set again invalidates the window's constraints, mid-layout when the outline refreshes: only when `key` or the zoom changed.
    func show(_ key: AnyHashable, _ view: () -> AnyView) {
        let key = HostedKey(key)
        guard key != shown else { return }
        shown = key
        PerfCount.count("hosted root")
        host.rootView = AnyView(view().uiTestAnchors())
    }
}

/// "Tasks · 14 open" with its search and toggles, over the outline's first row.
struct OutlineHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = OutlineSnapshot.projectKept(model)
        let tops = model.taskTree.top().filter { kept?.contains($0) != false }
        let open = tops.filter { model.task($0)?.status.isOpen == true }.count
        let searching = !OutlineSnapshot.searchWords(model).isEmpty
        // An open top-level task always shows: only a search or none open can leave the list empty.
        let shown = searching || open == 0 ? OutlineSnapshot.matches(model).count : open
        let count = searching ? "\(shown) of \(tops.count)" : "\(open) open"
        SectionHeader(title: PageSection.tasks.title, count: count, open: model.sectionOpen(.tasks), tile: PageSection.tasks.icon,
                      note: shown == 0 && !model.vaultLoading ? emptyNote : nil) {
            TaskSearch()
            TaskToggles()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    /// An empty list is its header's line (T-902): what the search found, or nothing open and a link to the backlog.
    private var emptyNote: SectionNote {
        let words = OutlineSnapshot.searchWords(model)
        if !words.isEmpty { return SectionNote(text: "No match for “\(words.joined(separator: " "))”") }
        if model.projectFilter.isFiltering, OutlineSnapshot.projectKept(model)?.isEmpty == true, !model.tasks.isEmpty {
            return SectionNote(text: "Their projects are hidden", link: "Show All") { model.showAllProjects() }
        }
        let backlog = model.tasks.count { $0.status == .backlog }
        guard backlog > 0, !model.showBacklog else { return SectionNote(text: "Nothing open") }
        return SectionNote(text: "Nothing open", link: "Show the backlog (\(backlog))") { model.showBacklog = true }
    }
}

/// Tasks' header icons (2026-11-16, T-471): Backlog and Done show those tasks where they sit, each with its count at
/// every level; the Archive; New Task (T-772).
private struct TaskToggles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let backlog = model.tasks.filter { $0.status == .backlog }.count
        let done = model.tasks.filter { $0.status == .done }.count
        Toggle(isOn: $model.showBacklog) { HeaderIcon(icon: .showBacklog, count: backlog) }
            .help("Backlog: show the \(backlog) backlog tasks where they sit (⌃⌘B)")
            .accessibilityLabel("Show Backlog")
            .uiTestAnchor("toggle:backlog")
        Toggle(isOn: $model.showDone) { HeaderIcon(icon: .showDone, count: done) }
            .help("Done: show the \(done) done tasks where they sit")
            .accessibilityLabel("Show Done")
            .uiTestAnchor("toggle:done")
        // The Archive (T-471): no count, it only grows. A menu on a click: show it, or archive every done story (T-537).
        Menu {
            Button("Show Archive") { model.openArchive() }
            Button("Archive All Done…") { model.archiveAllDone() }
        } label: { HeaderIcon(icon: .archive) }
            .help("Archive: show the stories done and put away (⇧⌘A), or archive every done one")
            .accessibilityLabel("Archive")
            .uiTestAnchor("archive-button")
        Button { model.beginTask(.todo) } label: { HeaderIcon(icon: .new) }
            .help("New Task: add a task at the top of the list (⌘N)")
            .accessibilityLabel("New Task")
            .uiTestAnchor("new-task-button")
    }
}

/// The list's own search: the tasks whose title, key, project or #tags have it, whatever their status, and their parents.
private struct TaskSearch: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HeaderSearch(prompt: "Search Tasks", text: $model.taskSearch)
            .help("Show the tasks whose title, key, project or tag has this, backlog and done ones too, and their parents (Escape clears)")
            .uiTestAnchor("search:tasks")
    }
}

/// A task's description under its row: rendered (a double-click edits it), or the editor; then its outputs as chips.
struct DescriptionBlock: View {
    let id: Int
    /// The task whose window its outline is in; nil on the page.
    var root: Int?
    /// Its outline is the one in front: the page behind a task's window shows the text while the window edits it.
    private var editable: Bool {
        if let root { return model.modal == .task(root) }
        if case .task = model.modal { return false }
        return true
    }
    /// A long description shows its first lines only; the task's modal has it all.
    static let maxLines = 20
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if let task = model.task(id) {
                let editing = editable && model.editingDescription == id
                // Whole blocks up to the 20th line: the block that crosses it is left for the window (T-368 item 7).
                let preview = editing ? (text: task.body, hidden: 0) : Markdown.preview(task.body, lines: Self.maxLines)
                // The outline catches its own double-click: it edits at the spot (T-368).
                MarkdownSurface(text: preview.text, selectable: false,
                                placeholder: "No description yet. Double-click to write one.",
                                toggle: { index in model.toggleCheckbox(id, at: index) },
                                editing: editable ? editor(editing) : nil, catchesDoubleClick: false,
                                anchors: MarkdownAnchors(editor: "description-editor:\(id)"))
                if preview.hidden > 0 {
                    Text("\(preview.hidden) more \(preview.hidden == 1 ? "line" : "lines"): open the task to read them all.")
                        .kitType(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, Space.xs)
        .padding(.bottom, Space.md)
        .padding(.trailing, Self.trailing)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private static let trailing = Space.md

    /// The editor's box for `text` in a block `width` wide, before the editor measures its own (T-1045).
    @MainActor static func editorHeight(_ text: String, width: CGFloat) -> CGFloat {
        MarkdownEditor.height(of: text, width: width - trailing)
    }

    /// The block's height at a width, for the row.
    @MainActor static func measure(model: AppModel, id: Int, width: CGFloat) -> CGFloat {
        PerfCount.time("description measure") {
            let controller = NSHostingController(rootView: DescriptionBlock(id: id).environment(model).frame(width: width))
            return ceil(controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
    }

    /// The description's editor in the outline, in place of its text with an accent outline as in the task's window.
    /// Escape and ⌘Return save and select the row; Tab saves and edits the next task's title, ⇧Tab this one's; leaving saves.
    /// The model keeps the draft and the text it started from: a quit or another editor saves it (TextDraft).
    private func editor(_ on: Bool) -> MarkdownEditing {
        MarkdownEditing(isOn: on,
                        draft: Binding(get: { model.outlineDraft?.text ?? "" }, set: { if model.outlineDraft?.id == id { model.outlineDraft?.text = $0 } }),
                        label: "Description", begin: { _ in },
                        commit: { save(then: .row(id)) }, cancel: { save(then: .row(id)) }, end: { save(then: .left(id)) },
                        tab: { backward in save(then: .title(id, by: backward ? 0 : 1)) },
                        box: Binding(get: { model.descriptionEditorHeight }, set: { model.descriptionEditorHeight = $0 }))
    }

    /// An empty description hides again.
    private func save(then focus: OutlineFocus) {
        guard model.editingDescription == id else { return }
        // Leaving the editor saves its draft (`editingDescription`).
        model.editingDescription = nil
        if model.task(id)?.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true { model.shownDescriptions.remove(id) }
        model.outlineFocus = focus
    }
}

extension AppModel {
    /// The outline's description editor: as tall as its text, then it scrolls.
    var descriptionEditorBox: CGFloat { MarkdownEditor.box(descriptionEditorHeight) }
}

/// Outputs as chips that wrap: kind or PR state, the maker's face, the title; blue while new.
struct FlowChips: View {
    let routes: [ModalRoute]
    @Environment(AppModel.self) private var model

    var body: some View {
        FlowLayout(spacing: Metric.chipGap) {
            ForEach(routes, id: \.self) { route in
                OutputChip(route: route)
            }
        }
    }
}

/// One output: a file, an artifact, a PR, an issue or a linked task. Compact under a task's row.
struct OutputChip: View {
    let route: ModalRoute
    var compact = false
    /// Only what names it: T-34, #418, a file's first letters.
    var short = false
    /// Only drawn: what holds it acts on clicks (the notification center).
    var plain = false
    /// Plain, but its holder is a button: it shows the plate.
    var plated = false
    /// Under a task's row on the page: that task.
    var task: Int?
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: compact ? Space.xs : Metric.chipGap) {
                icon
                if !compact, let maker = model.maker(of: route) { SessionFace(maker, size: Metric.faceChip) }
                Text(short ? model.shortTitle(of: route) : model.title(of: route))
                    .lineLimit(1)
                    .foregroundStyle(compact ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                if case .github(let url) = route, let item = model.githubItem(url) { PRMark(item: item) }
            }
            .kitType(compact ? .secondary : .callout)
            .padding(.horizontal, compact ? Space.xs + 2 : Space.sm)
            .frame(height: compact ? Metric.chipHeight : Metric.rowAction)
            .hoverPlate(.rounded(Radius.control), shown: !plain || plated)
            .background(compact ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Ink.chipFill),
                        in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .modifier(ChipClick(route: route, task: task, active: !plain))
            .help(help)
    }

    /// Its title, wrapped; a PR's checks and review under it (T-945).
    private var help: String {
        let title = LineCut.wrap(model.title(of: route))
        guard case .github(let url) = route, let item = model.githubItem(url) else { return title }
        return title + "\n" + model.prDetails(item)
    }

    @ViewBuilder
    private var icon: some View {
        switch route {
        case .github(let url):
            GitHubStateIcon(url: url, item: model.githubItem(url))
        // Kinds are quiet: color is for state (T-1005).
        case .file: KitIcon.fileTile.image.foregroundStyle(.secondary).accessibilityLabel("File")
        case .artifact: KitIcon.artifact.image.foregroundStyle(.secondary).accessibilityLabel("Artifact")
        case .web: KitIcon.link.image.foregroundStyle(.secondary).accessibilityLabel("Web page")
        case .slack: KitIcon.slack.image.foregroundStyle(.secondary).accessibilityLabel("Slack")
        case .task(let id): if let task = model.task(id) { TaskGlyph(status: task.status).scaleEffect(compact ? 0.86 : 1) }
        default: EmptyView()
        }
    }
}

/// A click selects a chip and a double-click opens it; under a task's row the outline shows its menu on a right-click.
private struct ChipClick: ViewModifier {
    let route: ModalRoute
    let task: Int?
    var active = true
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if !active {
            content
        } else if let task {
            content
                .selectOpen(route.chipKey(task: task), in: .tasks) { model.open(route, push: model.modal != nil) }
                .accessibilityAction(named: "Show Menu") { FaceMenu.show(model.linkMenu(route, task: task), route.chipKey(task: task), .zero, nil) }
                .onDrag { DragItem.provider(route, line: model.line(of: route)) }
                .uiTestAnchor(route.chipKey(task: task))
        } else {
            content.selectOpen(route.selectionKey) { model.open(route, push: model.modal != nil) }
                .onDrag { DragItem.provider(route, line: model.line(of: route)) }
                .uiTestAnchor("chip:\(route.selectionKey)")
        }
    }
}

extension AppModel {
    /// A task's link as a menu, for a click on its chip.
    func linkMenu(_ route: ModalRoute, task: Int) -> NSMenu {
        NSHostingMenu(rootView: LinkMenu(route: route, task: task).environment(self))
    }
}

/// Lays out views left to right, wrapping to the next line.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = Self.lines(subviews.map { Self.size(of: $0, within: width) }, width: width, spacing: spacing)
        return CGSize(width: min(frames.map(\.maxX).max() ?? 0, width), height: frames.map(\.maxY).max() ?? 0)
    }

    /// The lines it was measured with, from the width proposed: SwiftUI rounds the bounds to the pixel, and the widest
    /// line's last chip would drop onto a line under it that its height doesn't count (T-451).
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = proposal.width ?? bounds.width
        let frames = Self.lines(subviews.map { Self.size(of: $0, within: width) }, width: width, spacing: spacing)
        // What follows it would sit over its last line.
        if let bottom = frames.map(\.maxY).max(), bottom > bounds.height + 1 {
            let line = "flow: \(frames.count) chips placed \(Int(bottom)) pt tall in \(Int(bounds.height)) pt, \(Int(width)) wide"
            MainActor.assumeIsolated { AppLog.write(line, to: "outline.log") }
        }
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    /// Each view's frame, left to right, a new line when the next doesn't fit.
    static func lines(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return sizes.map { size in
            if x > 0 && x + size.width > width { x = 0; y += line + spacing; line = 0 }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            line = max(line, size.height)
            return frame
        }
    }

    /// A chip's own width, or the row's when it's wider: then it truncates.
    private static func size(of view: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
    }
}

extension AppModel {
    /// The session that made an output.
    func maker(of route: ModalRoute) -> SessionItem? {
        switch route {
        case .file(let id): session(file(id)?.sessions.last)
        case .artifact(let url): session(artifacts.first { $0.id == url }?.session)
        case .github(let url): githubItem(url).flatMap { sessions(onPullRequest: $0).first }
        default: nil
        }
    }

    /// An item's title, for chips, rows and the modal.
    func title(of route: ModalRoute) -> String {
        switch route {
        case .task(let id): task(id)?.title ?? "T-\(id)"
        case .session(let id): session(id)?.name ?? "Session"
        case .file(let id): file(id)?.title ?? id
        case .artifact(let url): artifacts.first { $0.id == url }?.title ?? url.lastPathComponent
        case .github(let url): githubItem(url).map { "#\($0.number) \($0.title)" } ?? ItemLine.github(url)?.key ?? url
        case .web(let url): Self.webName(url)
        case .slack(let url): slackMessages[url]?.title ?? (SlackLink(url)?.ts == nil ? "Slack channel" : "Slack message")
        case .start: "Start a session"
        case .closedSessions: "Closed Sessions"
        case .roles: "Roles"
        case .newTask: "New Task"
        case .newReminder: "New Reminder"
        case .newFile: "New File"
        case .importArtifact: "Import an Artifact"
        case .archive: "Archive"
        case .archivedTask(let id): archiveShown?.index.entry(id)?.title ?? "T-\(id)"
        case .block(let block): block.title
        }
    }

    /// What names a link in a few characters, for the links line at rest: T-34, #418, a file's or an artifact's first letters.
    func shortTitle(of route: ModalRoute) -> String {
        switch route {
        case .task(let id): return task(id)?.key ?? "T-\(id)"
        case .github(let url):
            if let item = githubItem(url) { return "#\(item.number)" }
            return ItemLine.github(url)?.key.split(separator: "#").last.map { "#\($0)" } ?? url
        case .web(let url): return URL(string: url)?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url
        // Where it was said: #infra, or who wrote it in a direct message.
        case .slack(let url):
            let message = slackMessages[url]
            return message?.channel.map { "#\($0)" } ?? message?.author ?? "Slack"
        case .file, .artifact:
            let title = title(of: route)
            guard title.count > Self.shortTitleLength else { return title }
            return title.prefix(Self.shortTitleLength).trimmingCharacters(in: .whitespaces) + "…"
        default: return title(of: route)
        }
    }

    static let shortTitleLength = 12

    /// A web page by its address, without the scheme or a trailing slash: "slack.com/archives/C05/p17".
    static func webName(_ url: String) -> String {
        guard let address = URL(string: url), let host = address.host() else { return url }
        let path = address.path().hasSuffix("/") ? String(address.path().dropLast()) : address.path()
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + path
    }
}
