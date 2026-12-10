import AppKit
import HQKit
import SwiftUI

/// A task's card (2026-11-10). A subtask is one line: the face's slot, the status glyph, key, reminder, title, project and
/// tags, then at its end, right to left, its chevron, its time in its status, its progress, what's blocked, its PRs; its
/// time, links and buttons show under the pointer or selected, the links and buttons before what tells its story, over the
/// title's end; a Blocked reason
/// under it. A top-level task is a two-line header (2026-12-07, Co): its glyph and its end centered on it; its key, reminder
/// and title on the first line; on the second, from its key up to its PRs, its progress, what's blocked under it, its
/// Blocked reason, project and tags. Its description under it when shown.
final class TaskCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("task-cell")

    let glyph = GlyphButton()
    let title = TitleField()
    /// The project, after the title or on a header's second line; on a subtask only in another project than its parent's.
    let project = ProjectButton()
    /// The tags, as colored chips.
    let labels = LabelStripView()
    /// Its progress, every level under it: a subtask's column, or a header's bar on its second line.
    let progress = BlockProgressView()
    /// How many tasks under it are blocked themselves: a click lists them.
    let blockedCount = BlockedCountView()
    /// A reminder that links the task, after its key (T-311).
    let reminderMark = PlateButton()
    /// The fold chevron at the line's end: folded always, open only under the pointer.
    let fold = PlateButton()
    /// Shows or hides the task's description in its card, on every card that has one.
    let note = PlateButton()
    /// On a story with subtasks: on, its tree shows only its Blocked and doing tasks (2026-11-12).
    let filter = PlateButton()
    private var reminderNotice: Notice?
    let key = KeyField(labelWithString: "")
    /// Its time in its status, on its pill in its column.
    let age = TimePill()
    /// The tasks it's blocked by, still open, in its blocked column.
    let blockers = BlockersView()
    /// A Blocked task's reason: under a subtask's title, on a header's second line.
    let reason = LineField(labelWithString: "")
    private let reasonMark = NSImageView()
    private(set) var descriptionHost: HostedRoot?
    /// Its PRs and issues: shown at rest (2026-12-07, Co).
    let prs = LinkTokensView()
    /// Its files, artifacts, Slack messages and web pages, in the zone that shows under the pointer or selected.
    let links = LinkTokensView()
    /// Its time, links and buttons, under the pointer or selected: the time in its column, the rest over the line's end
    /// (2026-12-07, Co).
    let zone = RevealZone()
    /// Under its controls: the plate under the pointer (DESIGN.md §12, Hover).
    let plate = HoverPlateView()
    private(set) var id: Int?
    private weak var coordinator: OutlineCoordinator?
    private weak var model: AppModel?
    private(set) var stack = Stack()
    private var shownDescription = false
    /// Its PRs hid for want of room, as last logged (T-377).
    private var linksDropped = false
    private var row: OutlineRowView? { superview as? OutlineRowView }
    private var isSelectedRow: Bool { row?.isSelected ?? false }
    /// The card's end holds its chevron.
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
        textField = title
        reminderMark.isBordered = false
        reminderMark.image = KitIcon.reminder.nsImage(.mark)
        reminderMark.target = self
        reminderMark.action = #selector(showReminder)
        reminderMark.isHidden = true
        fold.isBordered = false
        fold.target = self
        fold.action = #selector(toggleFold)
        fold.contentTintColor = Ink.secondaryText.ns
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
        key.kitType = .key
        key.textColor = Ink.secondaryText.ns
        reason.kitType = .secondary
        reason.textColor = Ink.secondaryText.ns
        reason.lineBreakMode = .byTruncatingTail
        reasonMark.image = KitIcon.blocked.nsImage(.mark)
        reasonMark.contentTintColor = Ink.danger.mark.ns
        reasonMark.imageScaling = .scaleProportionallyDown
        addSubview(plate)
        for view in [glyph, key, reminderMark, fold, title, project, labels, blockers, blockedCount, prs, progress, reasonMark, reason] as [NSView] {
            addSubview(view)
        }
        for view in covered { view.wantsLayer = true }
        for view in [age, links, note, filter] as [NSView] { zone.addSubview(view) }
        addSubview(zone)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(model: AppModel, id: Int, coordinator: OutlineCoordinator) {
        PerfCount.count("row dress")
        guard let task = model.task(id) else { return }
        self.model = model
        self.coordinator = coordinator
        let changed = self.id == id && glyph.status != task.status
        self.id = id
        let flow = model.taskFlow
        let size = coordinator.size(of: id)
        showUnder(task, model: model, coordinator: coordinator, size: size)
        let open = showEnd(task, model: model, size: size, flow: flow)
        showLine(task, model: model, coordinator: coordinator, size: size, flow: flow, changed: changed)
        reveal()
        // Laid out again only when what the line places changed: most updates change nothing a row shows.
        let placed = Placed(title: task.title, stack: stack, reminder: reminderNotice == nil, expandable: expandable,
                            filterable: filterable, note: hasNote, age: age.text, tally: progress.tally, blocked: blockedCount.count,
                            reason: reason.stringValue, prs: prs.tokens, links: links.tokens, blockers: open, project: project.labels,
                            tags: labels.labels, key: task.key, keyWidth: keyWidth)
        if placed != self.placed {
            self.placed = placed
            needsLayout = true
        }
    }

    /// A Blocked reason and the description.
    private func showUnder(_ task: TaskItem, model: AppModel, coordinator: OutlineCoordinator, size: Size) {
        let id = task.id
        let because = Self.reason(model, id)
        reason.stringValue = because ?? ""
        reason.toolTip = because
        shownDescription = coordinator.descriptionShown(id)
        stack = Self.stack(model, id, size: size, description: shownDescription)
        // Its hosted view observes the model itself: made again only for another task (T-891).
        if shownDescription {
            let host = descriptionHost ?? HostedRoot(counter: "row host")
            if descriptionHost == nil {
                addSubview(host)
                descriptionHost = host
            }
            host.show(id) { AnyView(DescriptionBlock(id: id, root: coordinator.root).environment(model)) }
        } else if let descriptionHost {
            descriptionHost.removeFromSuperview()
            self.descriptionHost = nil
        }
    }

    /// The line's end: the tasks blocking it, what's blocked under it, its links, its progress, its time in its status and its
    /// controls. The open blockers.
    private func showEnd(_ task: TaskItem, model: AppModel, size: Size, flow: TaskFlow) -> [Int] {
        let id = task.id
        let open = flow.openBlockers(id)
        blockers.show(open.compactMap { other in model.task(other).map { (id: other, title: $0.title) } })
        let blocked = flow.blocked(under: id)
        blockedCount.show(blocked.count, help: blocked.isEmpty ? nil : Self.blockedHelp(blocked, model: model))
        let routes = model.outputs(ofTask: id).filter { $0.taskID == nil }
        prs.show(LinkTokensView.tokens(routes.filter(\.isGitHub), model: model))
        links.show(LinkTokensView.tokens(routes.filter { !$0.isGitHub }, model: model))
        progress.style = size == .root ? .root : .meter
        progress.show(model.taskTree.children(of: id).isEmpty ? TaskFlow.Tally() : flow.tally(of: id))
        let since = TaskAge(task, now: model.ageNow)
        age.text = since?.short ?? ""
        age.toolTip = since?.help
        // An image set again measures the button again: only when it changes.
        if foldShown != self.open {
            foldShown = self.open
            fold.image = (self.open ? KitIcon.disclosed : KitIcon.disclosure).nsImage(.mark)
        }
        fold.toolTip = self.open ? "Hide its subtasks (←)" : "Show its subtasks (→)"
        let filtered = model.settings.storyFilter.contains(id)
        if filterShown != filtered {
            filterShown = filtered
            filter.image = (filtered ? KitIcon.storyFilterOn : KitIcon.storyFilter).nsImage(.mark)
        }
        filter.contentTintColor = filtered ? Ink.primaryText.ns : Ink.secondaryText.ns
        filter.fill = filtered ? Ink.onFill.ns : nil
        filter.toolTip = filtered ? "Showing only its Blocked and doing tasks: click to show all" : "Show only its Blocked and doing tasks"
        hasNote = !task.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        note.contentTintColor = shownDescription ? Ink.primaryText.ns : Ink.secondaryText.ns
        note.fill = shownDescription ? Ink.onFill.ns : nil
        note.toolTip = shownDescription ? "Hide the description (⇧Return)" : "Show the description (⇧Return)"
        return open
    }

    /// "T-51 Universal auth: Waiting for the CDN freeze", a line per blocked task.
    private static func blockedHelp(_ ids: [Int], model: AppModel) -> String {
        ids.map { id in "T-\(id) \(model.task(id)?.title ?? "")" + (model.whyBlocked(id).map { ": " + $0 } ?? "") }.joined(separator: "\n")
            + "\nClick to pick one"
    }

    /// The first line's start: the status glyph, the key, a reminder, the title, then the project and tags.
    private func showLine(_ task: TaskItem, model: AppModel, coordinator: OutlineCoordinator, size: Size, flow: TaskFlow, changed: Bool) {
        let id = task.id
        title.task = id
        title.delegate = coordinator
        title.kitType = size == .root ? .rootTitle : .title
        title.textColor = task.status == .done ? Ink.secondaryText.ns : Ink.primaryText.ns
        // A title being edited keeps what's typed.
        if title.currentEditor() == nil, title.stringValue != task.title { title.stringValue = task.title }
        glyph.status = task.status
        if changed { glyph.pop() }
        glyph.onPick = { [weak model] status in model?.setStatus(id, status) }
        glyph.onNext = { [weak model] in model?.nextStatus([id]) }
        let state = flow.state(id)
        glyph.toolTip = (state == .blocked ? "Blocked, " : state == .blockedBy ? "Blocked by \(blockers.keys), " : "")
            + "\(task.status.title): click for the next status (⌘Return), ⌥-click to pick one"
        key.stringValue = task.key
        key.copied = model.line(of: .task(id))
        reminderNotice = model.reminder(for: .task(id))
        if let notice = reminderNotice {
            let mark = model.reminderMark(notice)
            reminderMark.contentTintColor = mark.due ? Ink.attention.mark.ns : Ink.secondaryText.ns
            reminderMark.toolTip = mark.help
        }
        reminderMark.isHidden = reminderNotice == nil
        // The project on a header; on a subtask only when it isn't its parent's: one mark per meaning.
        let parent = model.taskTree.parent(of: id)
        let own = task.project.flatMap { project in parent.map { model.project(ofTask: $0) != project } ?? true ? project : nil }
        project.show(own, color: own.map { model.labelColor(.project, $0) })
        project.projects = { [weak model] in model?.allProjects ?? [] }
        project.onPick = { [weak model] choice in model?.setProject(id, choice) }
        labels.labels = task.tags.map { LabelStripView.Label(text: $0, color: model.labelColor(.tag, $0), icon: LabelStripView.tagIcon) }
    }

    /// What the card places, as last laid out.
    private struct Placed: Equatable {
        var title: String
        var stack: Stack
        var reminder: Bool
        var expandable: Bool
        var filterable: Bool
        var note: Bool
        var age: String
        var tally: TaskFlow.Tally
        var blocked: Int
        var reason: String
        var prs: [LinkTokensView.Token]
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
    /// It has a description: its button goes in the zone.
    private var hasNote = false

    /// A column as wide as the list's longest key, so sibling titles share their left edge (2026-11-11).
    var keyWidth: CGFloat {
        let longest = coordinator?.longestKey ?? key.stringValue
        let text = longest.count > key.stringValue.count ? longest : key.stringValue
        return KeyField.width(text, font: key.font)
    }

    // MARK: Under the pointer

    /// Its links, buttons and time show: under the pointer, or selected (one of several too); not over a title being edited.
    var revealed: Bool { (row.map { $0.hovered || $0.isSelected } ?? false) && title.currentEditor() == nil }

    /// The zone fades in or out on its layer, what it covers fades out under it: nothing redraws (2026-12-07, Co).
    func reveal() {
        zone.shown = revealed
        cover(animated: true)
        plate.spots = plateSpots()
    }

    /// What the zone's links and buttons may sit over: the title and chips, and a header's second line after its progress and
    /// what's blocked, which they never cover (2026-12-10, Co).
    private var covered: [NSView] { [title, project, labels, reasonMark, reason] }

    /// Where the zone covers the line while it shows: from its fade's start to its last button, as high as its buttons, in its
    /// own coordinates.
    private var coveredRect: NSRect? {
        let shown = [links, note, filter].filter { !$0.isHidden }
        guard zone.shown, let left = shown.map(\.frame.minX).min() else { return nil }
        let start = left - Space.sm - Metric.zoneFade
        let right = shown.map(\.frame.maxX).max() ?? left
        let top = shown.map(\.frame.minY).min() ?? 0, bottom = shown.map(\.frame.maxY).max() ?? bounds.height
        return NSRect(x: start, y: top, width: right - start, height: bottom - top)
    }

    /// While the zone shows, what it covers fades out over `Metric.zoneFade` before its buttons: the row's own fill shows
    /// through, frosted, lit or flat as it is (2026-12-07, Leader).
    private func cover(animated: Bool) {
        let rect = coveredRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for view in covered {
            guard let layer = view.layer else { continue }
            guard let rect, !view.isHidden, view.frame.intersects(rect) else {
                Self.unmask(layer, animated: animated)
                continue
            }
            let width = max(view.frame.width, 1)
            let fade = (rect.minX - view.frame.minX) / width, gone = (rect.minX + Metric.zoneFade - view.frame.minX) / width
            let mask = (layer.mask as? CAGradientLayer) ?? Self.mask()
            let from = mask.presentation()?.colors ?? mask.colors
            mask.frame = layer.bounds
            mask.locations = [0, fade, gone, 1].map { NSNumber(value: Double(min(max($0, 0), 1))) }
            mask.colors = Self.maskColors(covered: true)
            layer.mask = mask
            if animated { Self.animate(mask, from: from) }
        }
    }

    private static func mask() -> CAGradientLayer {
        let mask = CAGradientLayer()
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = maskColors(covered: false)
        return mask
    }

    private static func maskColors(covered: Bool) -> [CGColor] {
        let shown = NSColor.black.cgColor, gone = NSColor.clear.cgColor
        return covered ? [shown, shown, gone, gone] : [shown, shown, shown, shown]
    }

    /// Fades a mask back to showing everything, then drops it.
    private static func unmask(_ layer: CALayer, animated: Bool) {
        guard let mask = layer.mask as? CAGradientLayer else { return }
        guard animated, Motion.revealSeconds > 0 else { layer.mask = nil; return }
        let from = mask.presentation()?.colors ?? mask.colors
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak layer, weak mask] in
            if let layer, let mask, layer.mask === mask, (mask.colors as? [CGColor]) == maskColors(covered: false) { layer.mask = nil }
        }
        mask.colors = maskColors(covered: false)
        animate(mask, from: from)
        CATransaction.commit()
    }

    private static func animate(_ mask: CAGradientLayer, from: [Any]?) {
        guard Motion.revealSeconds > 0, let from else { return }
        let fade = CABasicAnimation(keyPath: "colors")
        fade.fromValue = from
        fade.toValue = mask.colors
        fade.duration = Motion.revealSeconds
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        mask.add(fade, forKey: "colors")
    }

    /// The links under a point in window coordinates, with their task, and whether a click picks among them ("+N", or several).
    func links(at point: NSPoint) -> (routes: [ModalRoute], task: Int, picks: Bool)? {
        guard let id else { return nil }
        for strip in [prs, links] where !strip.isHidden && (strip === prs || zone.shown) {
            if let token = strip.token(at: strip.convert(point, from: nil)) { return (token.routes, id, token.picks || token.routes.count > 1) }
        }
        return nil
    }

    /// The blocking tasks under a point in window coordinates: one chip's, or the rest behind "+2".
    func blockers(at point: NSPoint) -> [Int]? {
        guard !blockers.isHidden else { return nil }
        return blockers.ids(at: blockers.convert(point, from: nil))
    }

    /// Its task, when the blocked count is under a point in window coordinates.
    func blockedTask(at point: NSPoint) -> Int? {
        guard let id, !blockedCount.isHidden, blockedCount.count > 0 else { return nil }
        return blockedCount.bounds.insetBy(dx: -Space.xs / 2, dy: 0).contains(blockedCount.convert(point, from: nil)) ? id : nil
    }

    /// The status glyph, the project, the key or a button under a click, in window coordinates.
    func button(at point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let hit = hitTest(superview.convert(point, from: nil))
        return hit === glyph || hit === project || hit === key || hit === fold || hit === note || hit === filter ? hit : nil
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        PerfCount.count("row layout")
        let size = stack.size
        let top = gap + Self.lineTop(size)
        // A header's glyph and end sit on its middle, a subtask's on its line (2026-12-07, Co).
        let mid = size == .root ? gap + Metric.rootHeader / 2 : top + Metric.cardLine / 2
        let start = layoutStart(top, mid: mid, size: size)
        let right = layoutEnd(mid, from: start)
        // A header's progress and what's blocked under it come first: the zone stops before them.
        let story = size == .root ? layoutStory(gap + Self.secondLineTop, from: key.frame.minX, to: right) : start
        layoutZone(mid, from: max(start, story), to: right)
        layoutTitle(top, from: start, to: right, chips: size == .line)
        if size == .root {
            layoutSecondLine(gap + Self.secondLineTop, from: story, to: right)
        } else {
            layoutReason(below: top + Metric.cardLine)
        }
        if let descriptionHost {
            let start = gap + stack.descriptionTop
            let x = Self.titleX(size)
            descriptionHost.frame = NSRect(x: x, y: start, width: max(bounds.width - x, 0), height: max(bounds.height - start - stack.bottom, 0))
        }
        zone.frame = bounds
        cover(animated: false)
        plate.frame = bounds
        plate.spots = plateSpots()
    }

    /// A height centered on a line whose top is `top`.
    private func centered(_ height: CGFloat, _ top: CGFloat) -> CGFloat { top + (Metric.cardLine - height) / 2 }

    /// The status glyph on `mid`, then the key and a reminder on the first line; where the title starts.
    private func layoutStart(_ top: CGFloat, mid: CGFloat, size: Size) -> CGFloat {
        let slot = Metric.glyphSlot
        glyph.frame = NSRect(x: Self.faceSlot(size), y: (mid - slot / 2).rounded(), width: slot, height: slot)
        key.frame = NSRect(x: Self.titleX(size), y: centered(Metric.chipHeight, top), width: keyWidth, height: Metric.chipHeight)
        var x = key.frame.maxX + Space.sm
        if !reminderMark.isHidden {
            reminderMark.frame = NSRect(x: x - Space.xs, y: centered(slot, top), width: slot, height: slot)
            x += slot
        }
        return x
    }

    /// A frame centered on `mid`, ending at `right`.
    private func endFrame(_ width: CGFloat, _ height: CGFloat, right: CGFloat, mid: CGFloat) -> NSRect {
        NSRect(x: right - width, y: (mid - height / 2).rounded(), width: width, height: height)
    }

    /// The end, centered on `mid`, right to left: the chevron and the time in its status, each in its column so siblings line
    /// up, then a subtask's progress and what's blocked where there are some, then its PRs, which shorten and hide when the
    /// title would go under its minimum from `x`. Where the end starts.
    private func layoutEnd(_ mid: CGFloat, from x: CGFloat) -> CGFloat {
        let side = Metric.cardEndControl
        func frame(_ width: CGFloat, _ height: CGFloat, right: CGFloat) -> NSRect { endFrame(width, height, right: right, mid: mid) }
        var right = bounds.width
        fold.isHidden = !expandable
        fold.frame = frame(side, side, right: right)
        right -= side + Space.sm
        age.frame = frame(TimePill.width, ChipStyle.height, right: right)
        right -= TimePill.width + Space.sm
        // A subtask's progress keeps room only when it has one (2026-12-10, Co: a kept column left a gap under the pointer).
        if stack.size == .line {
            progress.isHidden = !progress.started
            if progress.started {
                progress.frame = frame(Metric.meterBar, Metric.cardLine, right: right)
                right -= Metric.meterBar + Space.sm
            }
        }
        // What's blocked, only where there is some: a subtask's count at its right, then the chips of the tasks blocking it.
        let count = stack.size == .line && blockedCount.count > 0 ? blockedCount.naturalWidth : 0
        let chips = blockers.naturalWidth
        let used = count + chips + (count > 0 && chips > 0 ? Space.xs : 0)
        blockedCount.isHidden = stack.size == .line && count == 0
        blockers.isHidden = chips == 0
        if used > 0 {
            if count > 0 { blockedCount.frame = frame(count, Metric.cardLine, right: right) }
            if chips > 0 { blockers.frame = frame(chips, Metric.chipHeight + 1, right: right - count - (count > 0 ? Space.xs : 0)) }
            right -= used + Space.sm
        }
        let minimumTitle = Metric.titleMinimum
        prs.compact = right - prs.width(compact: false) - x < minimumTitle
        let prsWidth = prs.tokens.isEmpty ? 0 : prs.width(compact: prs.compact)
        prs.isHidden = prsWidth == 0 || right - prsWidth - x < minimumTitle
        if !prs.isHidden {
            prs.frame = frame(prsWidth, Metric.cardLine, right: right)
            right -= prsWidth + Space.md
        }
        let dropped = prs.isHidden && !prs.tokens.isEmpty
        if dropped != linksDropped, let id {
            linksDropped = dropped
            if dropped { AppLog.write("T-\(id): its PRs hide, \(Int(right - x)) pt left on its line\(isSelectedRow ? ", selected" : "")", to: "outline.log") }
        }
        return right
    }

    /// The zone's links and buttons, right to left from `right`, before what's blocked, the progress and the PRs, over the
    /// title's end, keeping no room (2026-12-10, Co): a story's filter, the description button, the links; one that would
    /// reach `x` hides.
    private func layoutZone(_ mid: CGFloat, from x: CGFloat, to right: CGFloat) {
        let side = Metric.cardEndControl
        var zoneRight = right
        func place(_ view: NSView, width: CGFloat, height: CGFloat) {
            view.isHidden = width == 0 || zoneRight - width < x
            guard !view.isHidden else { return }
            view.frame = endFrame(width, height, right: zoneRight, mid: mid)
            zoneRight -= width + Space.md
        }
        place(filter, width: filterable ? side : 0, height: side)
        place(note, width: hasNote ? side : 0, height: side)
        place(links, width: links.tokens.isEmpty ? 0 : links.width(compact: false), height: Metric.cardLine)
    }

    /// The title from `x`; on a subtask's line, then the project and tags as far as `right`.
    private func layoutTitle(_ top: CGFloat, from x: CGFloat, to right: CGFloat, chips: Bool) {
        let minimumTitle = Metric.titleMinimum
        let projectWidth = !chips || project.project == nil ? 0 : project.naturalWidth
        let tagsWidth = chips ? labels.naturalWidth : 0
        let available = max(right - x, 40)
        let labelsWidth = projectWidth + tagsWidth + (projectWidth > 0 && tagsWidth > 0 ? Space.xs : 0)
        let editing = title.currentEditor() != nil
        let text = title.stringValue.isEmpty ? (title.placeholderString ?? "") : title.stringValue
        let natural = TextMeasure.width(text, font: title.font ?? KitType.title.nsFont) + Space.sm
        // At rest the title keeps its whole width first: the tags hide, then the project (T-968); selected, or edited, the
        // chips keep their room down to the title's minimum, so their clicks stay reachable.
        let chipsFirst = editing || isSelectedRow
        let roomForLabels = chipsFirst && labelsWidth > 0 ? min(labelsWidth + Space.sm, max(available - minimumTitle, 0)) : 0
        let titleWidth = editing ? min(max(natural, available - roomForLabels), available) : min(natural, available - roomForLabels)
        let titleHeight = ceil(title.intrinsicContentSize.height)
        title.frame = NSRect(x: x, y: centered(titleHeight, top), width: max(titleWidth, 40), height: titleHeight)
        guard chips else { return }
        layoutChips(y: centered(Metric.chipHeight, top), from: title.frame.maxX + Space.sm, to: right)
        title.toolTip = hiddenChipsTip(tagsShown: labels.isHidden ? 0 : labels.shownCount)
    }

    /// The project, then the tags, from `x`, as far as `right`: the tags hide first.
    private func layoutChips(y: CGFloat, from x: CGFloat, to right: CGFloat) {
        let projectWidth = project.project == nil ? 0 : project.naturalWidth
        let tagsWidth = labels.naturalWidth
        project.isHidden = projectWidth == 0 || right - x < projectWidth
        var tagsX = x
        if !project.isHidden {
            project.frame = NSRect(x: x, y: y, width: projectWidth, height: Metric.chipHeight)
            tagsX = project.frame.maxX + Space.xs
        }
        labels.isHidden = tagsWidth == 0 || (projectWidth > 0 && project.isHidden) || right - tagsX < labels.firstWidth
        if !labels.isHidden { labels.frame = NSRect(x: tagsX, y: y, width: min(tagsWidth, right - tagsX), height: Metric.chipHeight) }
    }

    /// A header's progress and what's blocked under it, at its second line's start from `start`, as far as `right`. Where the
    /// rest of the line starts.
    private func layoutStory(_ top: CGFloat, from start: CGFloat, to right: CGFloat) -> CGFloat {
        let height = Metric.chipHeight
        var x = start
        progress.isHidden = !progress.started
        if progress.started {
            let width = min(progress.naturalWidth, max(right - x, 0))
            progress.frame = NSRect(x: x, y: top, width: width, height: height)
            x += width + Space.md
        }
        blockedCount.isHidden = blockedCount.count == 0
        if blockedCount.count > 0 {
            blockedCount.frame = NSRect(x: x, y: top, width: blockedCount.naturalWidth, height: height)
            x += blockedCount.naturalWidth + Space.md
        }
        return x
    }

    /// The rest of a header's second line, from `x` to `right`: its Blocked reason (cut first), then its project and tags.
    private func layoutSecondLine(_ top: CGFloat, from start: CGFloat, to right: CGFloat) {
        let height = Metric.chipHeight
        var x = start
        let mark = Metric.glyphSlot - Space.xs
        let reasonShown = stack.size == .root && !reason.stringValue.isEmpty
        let projectWidth = project.project == nil ? 0 : project.naturalWidth
        let tagsWidth = labels.naturalWidth
        let chips = projectWidth + tagsWidth + (projectWidth > 0 && tagsWidth > 0 ? Space.xs : 0)
        var reasonWidth: CGFloat = 0
        if reasonShown {
            let natural = mark + Space.xs + ceil(reason.intrinsicContentSize.width)
            // The reason keeps the title's minimum before the chips take their room: it's cut first, then they hide.
            reasonWidth = min(natural, max(right - x - chips - (chips > 0 ? Space.md : 0), min(natural, Metric.titleMinimum)))
            reasonWidth = max(min(reasonWidth, right - x), 0)
        }
        reason.isHidden = !reasonShown || reasonWidth <= mark + Space.xs
        reasonMark.isHidden = reason.isHidden
        if !reason.isHidden {
            reasonMark.frame = NSRect(x: x, y: top + (height - mark) / 2, width: mark, height: mark)
            let textHeight = ceil(reason.intrinsicContentSize.height)
            reason.frame = NSRect(x: x + mark + Space.xs, y: top + (height - textHeight) / 2, width: reasonWidth - mark - Space.xs, height: textHeight)
            x += reasonWidth + Space.md
        }
        layoutChips(y: top, from: x, to: right)
        title.toolTip = hiddenChipsTip(tagsShown: labels.isHidden ? 0 : labels.shownCount)
    }

    /// A subtask's Blocked reason, under its title.
    private func layoutReason(below: CGFloat) {
        reason.isHidden = !stack.reason
        reasonMark.isHidden = reason.isHidden
        guard stack.reason else { return }
        let x = Self.titleX(.line)
        let height = ceil(reason.intrinsicContentSize.height)
        let mark = Metric.glyphSlot - Space.xs
        reasonMark.frame = NSRect(x: x, y: below + (Metric.reasonLine - mark) / 2, width: mark, height: mark)
        reason.frame = NSRect(x: x + mark + Space.xs, y: below + (Metric.reasonLine - height) / 2,
                              width: max(bounds.width - x - mark - Space.xs, 0), height: height)
    }

    /// The whole title and the project and tags its line has no room for; none when all show.
    private func hiddenChipsTip(tagsShown: Int) -> String? {
        var hidden = project.isHidden ? [project.project].compactMap(\.self) : []
        hidden += labels.labels.dropFirst(tagsShown).map { "#" + $0.text }
        return hidden.isEmpty ? nil : title.stringValue + "\n" + hidden.joined(separator: " · ")
    }

    /// A spot per control, in its own shape (DESIGN.md §12, Hover).
    private func plateSpots() -> [HoverPlateView.Spot] {
        let around = CGSize(width: Metric.plateOutset, height: Metric.plateOutset)
        var spots: [HoverPlateView.Spot?] = [HoverPlateView.Spot.around(glyph, in: plate, .circle, outset: around)]
        if !key.isHidden, !key.copied.isEmpty {
            // Its pill, deeper under the pointer.
            spots.append(HoverPlateView.Spot(rect: plate.convert(key.pill, from: key), shape: .capsule))
        }
        spots.append(HoverPlateView.Spot.around(reminderMark, in: plate, .chip))
        // A chip under the zone shows no plate: the zone's button over it does.
        let under = coveredRect
        func open(_ view: NSView) -> Bool { under.map { view.frame.maxX <= $0.minX } ?? true }
        if !project.labels.isEmpty, !project.isHidden, open(project) { spots.append(HoverPlateView.Spot.around(project, in: plate, project.project == nil ? .chip : .capsule)) }
        if !blockers.isHidden {
            for frame in blockers.hitFrames { spots.append(HoverPlateView.Spot(rect: plate.convert(frame, from: blockers), shape: .capsule)) }
        }
        if !blockedCount.isHidden, blockedCount.count > 0 {
            let frame = blockedCount.frame
            let rect = NSRect(x: frame.minX - Space.xs / 2, y: frame.midY - Metric.chipHeight / 2, width: frame.width + Space.xs, height: Metric.chipHeight)
            spots.append(HoverPlateView.Spot(rect: plate.convert(rect, from: self), shape: .chip))
        }
        for strip in [prs, links] where !strip.isHidden {
            let height = Metric.rowAction
            for frame in strip.hitFrames {
                let rect = NSRect(x: frame.minX, y: frame.midY - height / 2, width: frame.width, height: height)
                spots.append(HoverPlateView.Spot(rect: plate.convert(rect, from: strip), shape: .chip))
            }
        }
        let side = Metric.cardEndControl
        for button in [note, filter, fold] where !button.isHidden && button.frame.width > 0 {
            let rect = NSRect(x: button.frame.midX - side / 2, y: button.frame.midY - side / 2, width: side, height: side)
            spots.append(HoverPlateView.Spot(rect: plate.convert(rect, from: button.superview ?? self), shape: .chip))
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
        // Under the zone, what it covers takes no click: the card does, or the zone's button.
        if let rect = coveredRect, rect.contains(local), let hit, covered.contains(where: { hit.isDescendant(of: $0) }) { return nil }
        return hit === self || hit === zone || hit === links || hit === prs || hit === blockers ? nil : hit
    }

    @objc private func toggleFold() { if let id { coordinator?.toggleFold(id) } }
    /// Turns the story's filter on or off, the task selected as the click on its card does.
    @objc private func toggleFilter() {
        guard let id else { return }
        coordinator?.select([id])
        coordinator?.toggleFilter(id)
    }
    /// Shows or hides the description, the task selected as the click on its card does.
    @objc private func toggleNote() {
        guard let id else { return }
        coordinator?.select([id])
        model?.toggleDescription(id)
    }
    @objc private func showReminder() { if let reminderNotice { model?.showReminder(reminderNotice) } }
}

/// A row's time, links and buttons that show under the pointer or selected, over the whole cell: its opacity fades on its layer,
/// so a hover redraws nothing, and while hidden it takes no click.
final class RevealZone: NSView {
    nonisolated override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.opacity = 0
    }

    required init?(coder: NSCoder) { fatalError() }

    var shown = false {
        didSet { if shown != oldValue { Self.fade(self, to: shown) } }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard shown else { return nil }
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    /// Fades a layer-backed view in or out.
    static func fade(_ view: NSView, to shown: Bool) {
        guard let layer = view.layer else { return }
        let target: Float = shown ? 1 : 0
        guard layer.opacity != target else { return }
        let from = layer.presentation()?.opacity ?? layer.opacity
        layer.opacity = target
        guard Motion.revealSeconds > 0 else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = target
        fade.duration = Motion.revealSeconds
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "reveal")
    }
}
