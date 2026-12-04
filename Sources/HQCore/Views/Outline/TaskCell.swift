import AppKit
import HQKit
import SwiftUI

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
        case .root: Metric.cardPadding
        // Its padding to the face, which stands out of the line by a point above and below.
        case .big: Metric.cardPadding + (Metric.faceRow - Metric.cardLine) / 2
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
        var bottom: CGFloat { big && (story || reason || description) ? Metric.cardPadding : TaskCell.lineTop(size) }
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
    /// A folded story's progress, under its title.
    let story = BlockProgressView(.story)
    private(set) var descriptionHost: HostedRoot?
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
        key.font = KitType.key.nsFont
        key.textColor = Ink.secondaryText.ns
        age.font = KitType.meta.nsFont
        age.textColor = Ink.secondaryText.ns
        reason.font = KitType.secondary.nsFont
        reason.textColor = Ink.secondaryText.ns
        reason.lineBreakMode = .byTruncatingTail
        reasonMark.image = KitIcon.blocked.nsImage(.mark)
        reasonMark.contentTintColor = Ink.danger.mark.ns
        reasonMark.imageScaling = .scaleProportionallyDown
        addSubview(plate)
        for view in [glyph, key, reminderMark, fold, note, filter, title, project, labels, blockers, links, progress, story, age, reasonMark, reason] as [NSView] {
            addSubview(view)
        }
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
        showUnder(task, model: model, coordinator: coordinator, size: size, flow: flow)
        let open = showEnd(task, model: model, size: size, flow: flow)
        showLine(task, model: model, coordinator: coordinator, size: size, flow: flow, changed: changed)
        // Laid out again only when what the line places changed: most updates change nothing a row shows.
        let placed = Placed(title: task.title, stack: stack, reminder: reminderNotice == nil, expandable: expandable, filterable: filterable,
                            note: note.isHidden, age: age.stringValue, tally: progress.tally, links: links.tokens, blockers: open, project: project.labels,
                            tags: labels.labels, key: task.key, keyWidth: keyWidth)
        if placed != self.placed {
            self.placed = placed
            needsLayout = true
        }
    }

    /// Under the first line: a Blocked reason, a folded story's progress, the description.
    private func showUnder(_ task: TaskItem, model: AppModel, coordinator: OutlineCoordinator, size: Size, flow: TaskFlow) {
        let id = task.id
        let because = Self.reason(model, id)
        reason.stringValue = because ?? ""
        reason.toolTip = because
        shownDescription = coordinator.descriptionShown(id)
        stack = Self.stack(model, id, size: size, description: shownDescription, folded: coordinator.showsProgress(id))
        story.isHidden = !stack.story
        story.show(stack.story ? flow.tally(of: id) : TaskFlow.Tally())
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

    /// The first line's end: the tasks blocking it, its links, a block's progress, its days in doing and its controls. The
    /// open blockers.
    private func showEnd(_ task: TaskItem, model: AppModel, size: Size, flow: TaskFlow) -> [Int] {
        let id = task.id
        let open = flow.openBlockers(id)
        blockers.show(open.compactMap { other in model.task(other).map { (id: other, title: $0.title) } })
        links.show(LinkTokensView.tokens(model.outputs(ofTask: id).filter { $0.taskID == nil }, model: model))
        // A block's progress, or a folded task's: every level under it.
        progress.show(size != .big && !model.taskTree.children(of: id).isEmpty ? flow.tally(of: id) : TaskFlow.Tally())
        let days = model.taskTree.parent(of: id) == nil ? task.daysDoing(at: model.today) ?? 0 : 0
        age.stringValue = days > 0 ? "\(days)d" : ""
        age.toolTip = days > 0 ? task.doing.map { "Doing since " + $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) } : nil
        fold.isHidden = !expandable
        // An image set again measures the button again: only when it changes.
        if foldShown != self.open {
            foldShown = self.open
            fold.image = (self.open ? KitIcon.disclosed : KitIcon.disclosure).nsImage(.mark)
        }
        fold.toolTip = self.open ? "Hide its subtasks (←)" : "Show its subtasks (→)"
        let filtered = model.storyFilter.contains(id)
        filter.isHidden = !filterable
        if filterShown != filtered {
            filterShown = filtered
            filter.image = (filtered ? KitIcon.storyFilterOn : KitIcon.storyFilter).nsImage(.mark)
        }
        filter.contentTintColor = filtered ? Ink.primaryText.ns : Ink.secondaryText.ns
        filter.layer?.backgroundColor = filtered ? Ink.onFill.ns.cgColor : nil
        filter.toolTip = filtered ? "Showing only its Blocked and doing tasks: click to show all" : "Show only its Blocked and doing tasks"
        note.isHidden = task.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        note.contentTintColor = shownDescription ? Ink.primaryText.ns : Ink.secondaryText.ns
        note.layer?.backgroundColor = shownDescription ? Ink.onFill.ns.cgColor : nil
        note.toolTip = shownDescription ? "Hide the description (⇧Return)" : "Show the description (⇧Return)"
        return open
    }

    /// The first line's start: the status glyph, the key, a reminder, the title, then the project and tags.
    private func showLine(_ task: TaskItem, model: AppModel, coordinator: OutlineCoordinator, size: Size, flow: TaskFlow, changed: Bool) {
        let id = task.id
        title.task = id
        title.delegate = coordinator
        title.font = (size == .big ? KitType.storyTitle : size == .root ? KitType.titleStrong : KitType.title).nsFont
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
            // An open story's progress, which its card no longer shows (T-962).
            + (size == .big && !stack.story ? "\n" + flow.tally(of: id).summary : "")
        key.stringValue = task.key
        key.copied = model.line(of: .task(id))
        reminderNotice = model.reminder(for: .task(id))
        if let notice = reminderNotice {
            let mark = model.reminderMark(notice)
            reminderMark.contentTintColor = mark.due ? Ink.attention.mark.ns : Ink.secondaryText.ns
            reminderMark.toolTip = mark.help
        }
        reminderMark.isHidden = reminderNotice == nil
        // The project on a story's header; on a subtask only when it isn't its parent's: one mark per meaning.
        let parent = model.taskTree.parent(of: id)
        let own = task.project.flatMap { project in parent.map { model.project(ofTask: $0) != project } ?? true ? project : nil }
        project.show(own, color: own.map { model.labelColor(.project, $0) })
        project.projects = { [weak model] in model?.allProjects ?? [] }
        project.onPick = { [weak model] choice in model?.setProject(id, choice) }
        labels.labels = task.tags.map { LabelStripView.Label(text: $0, color: model.labelColor(.tag, $0), icon: LabelStripView.tagIcon) }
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

    /// A column as wide as the list's longest key, so sibling titles share their left edge (2026-11-11).
    var keyWidth: CGFloat {
        let longest = coordinator?.longestKey ?? key.stringValue
        let text = longest.count > key.stringValue.count ? longest : key.stringValue
        return KeyField.width(text, font: key.font)
    }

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
        let top = gap + Self.lineTop(stack.size)
        let start = layoutStart(top)
        let right = layoutEnd(top, from: start)
        layoutTitle(top, from: start, to: right)
        layoutUnder(top + Metric.cardLine)
        plate.frame = bounds
        plate.spots = plateSpots()
    }

    /// A height centered on the first line, whose top is `top`.
    private func centered(_ height: CGFloat, _ top: CGFloat) -> CGFloat { top + (Metric.cardLine - height) / 2 }

    /// The status glyph, the key and a reminder; where the title starts.
    private func layoutStart(_ top: CGFloat) -> CGFloat {
        let slot = Metric.glyphSlot
        glyph.frame = NSRect(x: Self.faceSlot, y: centered(slot, top), width: slot, height: slot)
        key.frame = NSRect(x: Self.titleX, y: centered(Metric.chipHeight, top), width: keyWidth, height: Metric.chipHeight)
        var x = key.frame.maxX + Space.sm
        if !reminderMark.isHidden {
            reminderMark.frame = NSRect(x: x - Space.xs, y: centered(slot, top), width: slot, height: slot)
            x += slot
        }
        return x
    }

    /// The line's end, right to left: its controls, then the days in doing, a block's progress, the links and the blockers;
    /// what doesn't fit beside the title's minimum from `x` hides. Where the end starts.
    private func layoutEnd(_ top: CGFloat, from x: CGFloat) -> CGFloat {
        let side = Metric.cardEndControl
        if expandable { fold.frame = NSRect(x: bounds.width - side, y: top, width: side, height: Metric.cardLine) }
        // Right to left: the chevron, a story's filter button, the description button (2026-11-12).
        func endSlot(_ index: CGFloat) -> NSRect { NSRect(x: bounds.width - index * side - (index - 1) * Space.xs, y: centered(side, top), width: side, height: side) }
        if filterable { filter.frame = endSlot(2) }
        if !note.isHidden { note.frame = endSlot(filterable ? 3 : 2) }
        var right = bounds.width - endReserve
        let minimumTitle = Metric.titleMinimum
        func place(_ view: NSView, width: CGFloat, height: CGFloat) {
            let fits = width > 0 && right - width - x >= minimumTitle
            view.isHidden = !fits
            guard fits else { return }
            right -= width
            view.frame = NSRect(x: right, y: centered(height, top), width: width, height: height)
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
        place(progress, width: progress.started ? progress.naturalWidth : 0, height: Metric.cardLine)
        links.compact = right - links.width(compact: false) - x < minimumTitle
        place(links, width: links.tokens.isEmpty ? 0 : links.width(compact: links.compact), height: Metric.cardLine)
        let dropped = links.isHidden && !links.tokens.isEmpty
        if dropped != linksDropped, let id {
            linksDropped = dropped
            if dropped { AppLog.write("T-\(id): its links hide, \(Int(right - x)) pt left on its line\(isSelectedRow ? ", selected" : "")", to: "outline.log") }
        }
        place(blockers, width: blockers.naturalWidth, height: Metric.chipHeight + 1)
        return right
    }

    /// The title from `x`, then the project and tags as far as `right`.
    private func layoutTitle(_ top: CGFloat, from x: CGFloat, to right: CGFloat) {
        let minimumTitle = Metric.titleMinimum
        let chipY = centered(Metric.chipHeight, top)
        let projectWidth = project.project == nil ? 0 : project.naturalWidth
        let tagsWidth = labels.naturalWidth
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
        let after = title.frame.maxX + Space.sm
        project.isHidden = projectWidth == 0 || right - after < projectWidth
        var tagsX = after
        if !project.isHidden {
            project.frame = NSRect(x: after, y: chipY, width: projectWidth, height: Metric.chipHeight)
            tagsX = project.frame.maxX + Space.xs
        }
        labels.isHidden = tagsWidth == 0 || (projectWidth > 0 && project.isHidden) || right - tagsX < labels.firstWidth
        if !labels.isHidden { labels.frame = NSRect(x: tagsX, y: chipY, width: min(tagsWidth, right - tagsX), height: Metric.chipHeight) }
        title.toolTip = hiddenChipsTip(tagsShown: labels.isHidden ? 0 : labels.shownCount)
    }

    /// Under the first line, from `below`: a Blocked reason, a folded story's progress, the description.
    private func layoutUnder(_ below: CGFloat) {
        var below = below
        let underX = Self.titleX
        reason.isHidden = !stack.reason
        reasonMark.isHidden = reason.isHidden
        if stack.reason {
            let height = ceil(reason.intrinsicContentSize.height)
            let mark = Metric.glyphSlot - Space.xs
            reasonMark.frame = NSRect(x: underX, y: below + (Metric.reasonLine - mark) / 2, width: mark, height: mark)
            reason.frame = NSRect(x: underX + mark + Space.xs, y: below + (Metric.reasonLine - height) / 2,
                                  width: max(bounds.width - underX - mark - Space.xs, 0), height: height)
            below += Metric.reasonLine
        }
        if stack.story {
            below += Self.progressGap
            story.frame = NSRect(x: underX, y: below, width: max(bounds.width - underX, 0), height: Metric.storyProgress)
        }
        if let descriptionHost {
            let start = gap + stack.descriptionTop
            descriptionHost.frame = NSRect(x: underX, y: start, width: max(bounds.width - underX, 0),
                                           height: max(bounds.height - start - stack.bottom, 0))
        }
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
            for frame in blockers.hitFrames { spots.append(HoverPlateView.Spot(rect: plate.convert(frame, from: blockers), shape: .capsule)) }
        }
        if !links.isHidden {
            let height = Metric.rowAction
            for frame in links.hitFrames {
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
