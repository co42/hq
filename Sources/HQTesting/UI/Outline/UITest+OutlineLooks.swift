import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    // MARK: Modal

    /// The row's look: group gaps, a hidden description's first line, the status menu, the modal's tags.
    /// Every top-level task is a two-line header of the same height, story or not, open, folded or blocked (2026-12-07, Co).
    static func storyCards(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, _ coordinator: OutlineCoordinator) async {
        guard let loose = model.addTask(status: .todo, title: "Loose task with a title long enough to need the card's whole width, and more") else {
            return fail("a loose top-level task")
        }
        let id = loose.id
        func row() -> Int { ui.row(id, in: outline) }
        /// Its row on screen: a row scrolled away has no views but those made for the check.
        func shown() -> Int { ui.show(row: row(), in: outline); return row() }
        func cardHeight() -> CGFloat { row() < 0 ? 0 : outline.rect(ofRow: row()).height - coordinator.gap(of: id) }
        func shape() -> CardShape? { outline.cardsView.shapes.first { $0.key == "card:\(id)" } }
        func cell() -> TaskCell? { shown() < 0 ? nil : ui.taskCell(id, in: outline, make: false) }
        func titleOnFirstLine() -> Bool {
            guard let cell = cell() else { return false }
            cell.layoutSubtreeIfNeeded()
            return abs(cell.title.frame.midY - cell.key.frame.midY) < 1 && cell.title.frame.minX > cell.key.frame.maxX
        }
        /// On the second line, under the title, from the key's left (2026-12-07, Co).
        func onSecondLine(_ view: (TaskCell) -> NSView) -> Bool {
            guard let cell = cell() else { return false }
            cell.layoutSubtreeIfNeeded()
            let part = view(cell)
            return !part.isHidden && abs(part.frame.midY - (cell.gap + TaskCell.secondLineTop + Metric.chipHeight / 2)) < 1
                && part.frame.minY >= cell.title.frame.maxY - 1 && part.frame.minX >= cell.key.frame.minX - 0.5
        }
        // Its face beside both lines, its card as round as a tray, its content a card's padding in on each side (T-991).
        func face() -> NSRect? {
            guard shown() >= 0, let faces = outline.view(atColumn: 0, row: row(), makeIfNecessary: false) as? FacesCell else { return nil }
            faces.layoutSubtreeIfNeeded()
            return outline.convert(faces.faceFrame, from: faces)
        }
        func header() -> Bool {
            guard row() >= 0, let card = outline.cardFrame(ofRow: row()), let face = face() else { return false }
            let top = card.minY
            return abs(face.height - Metric.faceRoot) < 0.5 && abs(face.midY - top - Metric.rootHeader / 2) < 1 && titleOnFirstLine()
                && cell().map { abs($0.glyph.frame.midY - $0.gap - Metric.rootHeader / 2) < 1 } == true
                && cell()?.title.font == KitType.rootTitle.nsFont
        }
        func padded() -> Bool {
            guard shown() >= 0, let card = outline.cardFrame(ofRow: row()), let content = outline.contentFrame(ofRow: row()) else { return false }
            return abs(content.minX - card.minX - Metric.cardPadding) < 0.5 && card.maxX - content.maxX >= Metric.cardPadding - 0.5
        }
        func looks() -> String {
            "height \(cardHeight()) face \(String(describing: face())) card \(String(describing: row() < 0 ? nil : outline.cardFrame(ofRow: row()))) content \(String(describing: row() < 0 ? nil : outline.contentFrame(ofRow: row()))) first line \(titleOnFirstLine()) radius \(String(describing: shape()?.radius)) font \(String(describing: cell()?.title.font))"
        }
        await check("a top-level task with no subtasks: a header's height, its face and glyph centered on it, its title on the key's line, a tray's radius, a card's padding",
                    abs(cardHeight() - Metric.rootHeader) < 0.5 && header() && shape()?.radius == Radius.card && padded(), looks())
        model.block(id, reason: "Waiting on the storage team")
        await check("blocked: the same height, its reason on its second line",
                    abs(cardHeight() - Metric.rootHeader) < 0.5 && onSecondLine { $0.reason }, "\(looks()) reason \(String(describing: cell()?.reason.frame))")
        model.unblock(id)
        model.setDescription(id, "Why it matters, in a line.")
        model.toggleDescription(id)
        func underHeader() -> Bool {
            guard let cell = cell(), let host = cell.descriptionHost else { return false }
            cell.layoutSubtreeIfNeeded()
            return host.frame.minY >= cell.gap + Metric.rootHeader - 0.5 && host.frame.maxY <= cell.bounds.height - Metric.cardPadding + 0.5
                && host.frame.minX == TaskCell.titleX(.root)
        }
        await check("its description shown: under its header, its padding kept below", underHeader() && cardHeight() > Metric.rootHeader,
                    "height \(cardHeight()) description \(String(describing: cell()?.descriptionHost?.frame))")
        model.toggleDescription(id)
        await check("and hidden: a header's height again", abs(cardHeight() - Metric.rootHeader) < 0.5, looks())
        let looseGlyph = cell().map { outline.convert($0.glyph.frame, from: $0).minX }
        guard let step = model.addSubtask(to: id, title: "Its first step") else { return fail("a first subtask") }
        // One card, its tray: its header bare on it, no card of its own but its selection over the tray (T-991).
        func bare() -> Bool { outline.cardsView.shapes.contains { $0.key == "tray:\(id)" } && shape().map { $0.kind == .selection } ?? true }
        func progress() -> Bool {
            onSecondLine { $0.progress } && cell().map { $0.progress.style == .root && $0.progress.tally.total == 1 && abs($0.progress.frame.minX - $0.key.frame.minX) < 0.5 } == true
        }
        await check("its first subtask makes it a story, bare on its tray: the same height, its progress on its second line, from under its key",
                    coordinator.isBig(id) && abs(cardHeight() - Metric.rootHeader) < 0.5 && header() && progress() && padded() && bare(),
                    "\(looks()) progress \(String(describing: cell()?.progress.frame)) shape \(String(describing: shape()))")
        await check("its header on its tray's edges, its glyph where the loose task's was",
                    outline.cardsView.shapes.first { $0.key == "tray:\(id)" }?.rect.minX == outline.cardFrame(ofRow: row())?.minX
                    && looseGlyph.flatMap { was in cell().map { abs(outline.convert($0.glyph.frame, from: $0).minX - was) < 0.5 } } == true)
        coordinator.toggleFold(id)
        await check("folded: the same height and progress, one tray and no card in it",
                    abs(cardHeight() - Metric.rootHeader) < 0.5 && progress() && bare(), "\(looks()) shape \(String(describing: shape()))")
        coordinator.toggleFold(id)
        await check("open again: the same height", abs(cardHeight() - Metric.rootHeader) < 0.5 && progress(), looks())
        func stepHeight() -> CGFloat {
            let row = ui.row(step.id, in: outline)
            return row < 0 ? 0 : outline.rect(ofRow: row).height - coordinator.gap(of: step.id)
        }
        await check("its subtask keeps a line's height", abs(stepHeight() - Metric.outlineRow) < 0.5, "height \(stepHeight())")
        // Its tray's foot: its subtask's row and the tray's padding.
        func trayFoot() -> CGFloat? {
            let last = ui.row(step.id, in: outline)
            return last < 0 ? nil : outline.rect(ofRow: last).maxY + Metric.storyTrayPadding
        }
        await check("its tray takes its new size with its rows", outline.brokenRows().isEmpty && outline.cardsView.shapes.first { $0.key == "tray:\(id)" }
                        .map { tray in trayFoot().map { abs(tray.rect.maxY - $0) < 0.5 } ?? false } == true,
                    within: 3)
        model.settings.showDone = false
        model.setStatus(step.id, .done)
        await check("its only subtask done and hidden by the Done toggle: a card again, the same height, its progress still on its second line",
                    !coordinator.isBig(id) && abs(cardHeight() - Metric.rootHeader) < 0.5 && onSecondLine { $0.progress }, looks())
        model.settings.showDone = true
        await check("Done shown: a story again", coordinator.isBig(id))
        _ = model.deleteTasks([step.id], tell: false)
        await check("its last subtask deleted: no progress, the same height", abs(cardHeight() - Metric.rootHeader) < 0.5 && cell()?.progress.isHidden == true, looks())
        _ = model.deleteTasks([id], tell: false)
        await ui.settle(0.4)
    }

    static func outlineLooks(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        model.shownDescriptions = []
        // Its checks step a card through Done and keep reading it: done tasks show.
        model.settings.showDone = true
        // The seed has no tasks: a story with a step, and a task beside it.
        _ = model.addTask(status: .todo, title: "Looks after")
        if let parent = require("a story", model.addTask(status: .todo, title: "Looks parent")) { _ = model.addSubtask(to: parent.id, title: "Looks child") }
        await ui.settle(0.5)
        let top = tops(model)
        guard top.count >= 2, let parent = top.first(where: { !model.taskTree.children(of: $0).isEmpty }),
              let child = model.taskTree.children(of: parent).first else { return fail("tasks with subtasks on the overview") }
        await ui.settle(0.4)
        func height(_ id: Int) -> CGFloat { outline.rect(ofRow: ui.row(id, in: outline)).height }
        // A task with a link: the last top-level task gets one of the seed's PRs.
        var lent: (task: Int, route: ModalRoute)?
        if let last = top.last, let pr = require("a seed pull request", model.github?.items.first) {
            lent = (last, .github(pr.url))
            model.link(.github(pr.url), to: last)
            await ui.settle(0.5)
        }
        // Its PRs at its header's end, at rest, centered on it (2026-12-07, Co).
        if let linkedTask = require("a task with a link on the overview", top.first { model.tasksWithOutputs.contains($0) }),
           !model.descriptionShownInOutline(linkedTask), let linkedCell = require("the linked task's cell", ui.taskCell(linkedTask, in: outline)) {
            linkedCell.layoutSubtreeIfNeeded()
            await check("its PRs show at rest at its header's end", !linkedCell.prs.isHidden && !linkedCell.prs.tokens.isEmpty
                  && abs(linkedCell.prs.frame.midY - linkedCell.gap - Metric.rootHeader / 2) < 1 && linkedCell.prs.frame.minX > linkedCell.title.frame.minX,
                  "\(linkedCell.prs.frame) glyph \(linkedCell.glyph.frame)")
        }
        if let lent { model.unlink(lent.route, from: lent.task); await ui.settle(0.4) }
        // Every card a card's gap from the one before, stories too, after the tray that closes above it. A header sits at its
        // tray's top, no padding above it.
        let topGap = coordinator.gap(of: top[1])
        await check("the first task sits at the list's top, the next and a first subtask a card's gap from the card before",
              coordinator.gap(of: top[0]) == 0 && topGap >= Metric.taskGap && topGap <= Metric.taskGap + Metric.storyTrayPadding
              && coordinator.gap(of: child) == Metric.taskGap,
              "\(height(top[0])) \(height(top[1])) \(height(child))")
        await storyCards(model, ui, outline, coordinator)
        // Every top-level task's header the same height, story or not, open, folded or blocked (2026-12-07, Co).
        let loose = top.first { model.taskTree.children(of: $0).isEmpty }
        if let loose { model.block(loose, reason: "Waiting on the headers") }
        await ui.settle(0.3)
        func headers() -> [String] {
            (0..<outline.numberOfRows).compactMap { coordinator.task(atRow: $0) }
                .filter { coordinator.size(of: $0) == .root && !coordinator.descriptionShown($0) }
                .compactMap { id in
                    let height = outline.rect(ofRow: coordinator.row(of: id)).height - coordinator.gap(of: id)
                    return abs(height - Metric.rootHeader) > 0.5 ? "T-\(id): \(height)" : nil
                }
        }
        let open = headers()
        coordinator.toggleFold(parent)
        await ui.settle(0.4)
        await check("every top-level task's header is \(Metric.rootHeader) pt: a card, an open story, a folded one, a blocked one",
                    loose != nil && open.isEmpty && headers().isEmpty, (open + headers()).joined(separator: ", "))
        coordinator.toggleFold(parent)
        if let loose { model.unblock(loose) }
        await ui.settle(0.3)
        await narrowChips(model, ui, outline, coordinator)

        // A subtask with a description: its cell for the checks below.
        model.setDescription(child, "**Why**: the canary flaps.\n\nMore below.")
        await ui.settle(0.5)
        guard let first = ui.taskCell(child, in: outline) else { return fail("the subtask's row") }
        // The edits below reload the row: always its current cell.
        var cell: TaskCell { ui.taskCell(child, in: outline) ?? first }

        // The status glyph picks any status; ⌘-click steps to the next. A click reaching it is outlineKeys'.
        cell.glyph.onPick(.doing)
        await ui.settle(0.3)
        await check("the status menu sets the status it picks", model.task(child)?.status == .doing)
        cell.glyph.onNext()
        await ui.settle(0.3)
        await check("Command-click on the status moves to the next one", model.task(child)?.status == .done)

        // The task's key shows whole, three digits too.
        cell.key.stringValue = "T-1066"
        cell.needsLayout = true
        cell.layoutSubtreeIfNeeded()
        let keyText = ceil(("T-1066" as NSString).size(withAttributes: [.font: KitType.key.nsFont]).width)
        await check("a task's key fits its label", cell.key.frame.width >= keyText + 2 && cell.key.frame.maxX <= cell.bounds.width, "\(cell.key.frame) for \(keyText)")
        coordinator.refresh()

        // Clicks reach the status glyph, not only the row's selection.
        func middle(_ view: NSView) -> NSPoint {
            let frame = view.convert(view.bounds, to: nil)
            return NSPoint(x: frame.midX, y: frame.midY)
        }
        await check("a click on the status glyph reaches it", cell.button(at: middle(cell.glyph)) === cell.glyph)
        await check("a click on the title doesn't", cell.button(at: middle(cell.title)) == nil)

        // The project sits after the title, a button; a task in no project shows its icon alone.
        model.setProject(child, "Registry")
        await ui.settle(0.4)
        cell.layoutSubtreeIfNeeded()
        await check("a task's project shows after its title, and a click reaches it", !cell.project.isHidden && cell.project.project == "Registry"
              && cell.project.frame.minX >= cell.title.frame.maxX && cell.button(at: middle(cell.project)) === cell.project,
              "\(cell.project.frame) \(cell.title.frame)")
        cell.project.onPick(nil)
        await ui.settle(0.4)
        cell.layoutSubtreeIfNeeded()
        await check("with none, nothing: no icon on a card (2026-11-10)", model.task(child)?.project == nil && (cell.project.isHidden || cell.project.project == nil),
              "\(cell.project.labels)")

        // A block's progress, on its header's line: every level under it, by state.
        if let grandchild = model.addSubtask(to: child, title: "Grandchild"), model.addSubtask(to: grandchild.id, title: "Great-grandchild") != nil {
            func childCell() -> TaskCell? { ui.taskCell(child, in: outline) }
            let leaves = model.taskFlow.tally(of: child).total
            await check("a block's progress counts what's under it, every level", childCell()?.progress.tally.total == leaves && leaves >= 1,
                  "\(childCell()?.progress.tally.total ?? -1) of \(leaves)")
            model.setStatus(model.taskTree.children(of: grandchild.id).first ?? grandchild.id, .doing)
            await ui.settle(0.4)
            let bar = childCell()?.progress
            await check("by state: what's doing shows as doing", bar?.tally.doing == 1 && bar?.toolTip?.contains("1 doing") == true, bar?.toolTip ?? "no bar")
            model.deleteTasks([grandchild.id])
            await ui.settle(0.3)
        } else {
            fail("a grandchild and a great-grandchild")
        }

        // A click on a row's key copies its key and title, through the outline as AppKit delivers it.
        // The edits above reload rows: the row's cell now may be another view.
        let keyRow = ui.row(child, in: outline)
        ui.show(row: keyRow, in: outline)
        if let task = model.task(child), let cell = ui.taskCell(child, in: outline) {
            cell.scrollToVisible(cell.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
            ui.window.layoutIfNeeded()
            cell.layoutSubtreeIfNeeded()
            let point = cell.key.convert(NSPoint(x: cell.key.bounds.midX, y: cell.key.bounds.midY), to: nil)
            Pasteboard.copied = nil
            ui.press(outline, at: point, on: .control)
            await ui.settle(0.2)
            let copied = Pasteboard.copied
            await check("a click on a task's key copies its line, as Copy does (T-358)", copied == "Task \(task.key): \(task.title)",
                  "\(copied ?? "nothing"), hits \(cell.button(at: point).map { String(describing: type(of: $0)) } ?? "none"), row \(outline.row(at: outline.convert(point, from: nil))) of \(keyRow), in outline \(cell.superview != nil), key \(cell.key.frame) hidden \(cell.key.isHidden), copies \(cell.key.copied)")
            await check("and the key turns the accent color", cell.key.textColor == Ink.accent.ns)
            // Its project's chip shows the project menu as every card menu does, which a check captures: a menu opened for real
            // never returns in a test copy (T-1152).
            let chip = cell.project.convert(NSPoint(x: cell.project.bounds.midX, y: cell.project.bounds.midY), to: nil)
            let menu = await ui.capturingFaceMenu { ui.press(outline, at: chip, on: .control) }
            await check("a click on a card's project shows its project menu", menu?.id == "project", menu?.id ?? "no menu")
        } else {
            fail("the subtask's row")
        }

        // The face sits in its slot at the card's start; with nobody on the task, the plain avatar, a click offering Start Session….
        if let faces = ui.facesCell(child, in: outline) {
            faces.layoutSubtreeIfNeeded()
            let nobody = model.sessions(on: child, includeEnded: true).isEmpty
            await check("the plain avatar when nobody is on the task, before its status", nobody ? !faces.noSession.isHidden
                  && faces.convert(faces.noSession.frame, to: outline).maxX <= cell.convert(cell.glyph.frame, to: outline).minX : faces.noSession.isHidden)
            if nobody {
                let avatar = faces.noSession.convert(NSPoint(x: faces.noSession.bounds.midX, y: faces.noSession.bounds.midY), to: nil)
                let shown = await ui.capturingFaceMenu {
                    ui.press(outline, at: avatar, on: .face)
                }
                let offered = shown.map { $0.id + ": " + $0.menu.items.map(\.title).joined(separator: ", ") }
                await check("a click on it offers Start Session…", offered == "no-session: Start Session…", offered ?? "nothing")
            }
            model.beginStart(task: child)
            await ui.settle(0.6)
            // Closing keeps the sheet's size and content while it animates out: no jump, no flash.
            let open = ui.window.attachedSheet?.frame.size
            model.closeModal()
            await ui.settle(0.05)
            let closing = ui.window.attachedSheet?.frame.size
            await check("a closing sheet keeps its size", closing == nil || closing == open, "\(String(describing: open)) → \(String(describing: closing))")
            await ui.settle(0.5)
            // With a session on it, a click on its face shows that session's menu, once no double-click can come.
            if let session = require("a session to put on the subtask", model.gridSessions.first) {
                model.link(task: child, session: session.id)
                await ui.settle(0.4)
                faces.layoutSubtreeIfNeeded()
                func face() -> NSView? { faces.subviews.first { $0 is FaceView } }
                func facePoint() -> NSPoint { face().map { $0.convert(NSPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) } ?? .zero }
                await check("the face shows at the card's start, before its status, and takes the click", ui.hitView(facePoint()) is FaceView
                      && (face().map { faces.convert($0.frame, to: outline).maxX <= cell.convert(cell.glyph.frame, to: outline).minX } ?? false),
                      String(describing: ui.hitView(facePoint()).map { type(of: $0) }))
                let point = facePoint()
                let shown = await ui.capturingFaceMenu {
                    ui.press(outline, at: point, on: .face)
                }
                await ui.settle(0.3)
                await check("a click on a task's face shows its session's menu at once, not Start Session", shown?.id == session.id && model.modal == nil,
                      "\(shown?.id ?? "-") \(String(describing: model.modal))")
                model.unlink(task: child, session: session.id)
                await ui.settle(0.3)
            }
        } else {
            fail("the subtask's faces")
        }

        // The modal's tags: + adds one.
        await ui.open(.task(child))
        await check("+ shows after the tags in the modal", ui.anchor("tag-adder") != nil)
        if let plus = require("the modal's tag adder", ui.anchor("tag-adder")) {
            await ui.click(plus, inSheet: true)
            await ui.settle(0.5)
            await ui.type("fresh")
            await ui.key(.return)
            await check("+ after the tags adds one", model.task(child)?.tags.contains("fresh") == true, "\(model.task(child)?.tags ?? [])")
            await ui.key(.escape)
        }
        await ui.closeModal()
        model.shownDescriptions = []
    }
}

extension UITest {
    /// A story's filter button and a card's description button keep their fill in the window's look: a light and dark
    /// switch with nothing else changing draws them in the new one (T-1069). Settings › Appearance switches it, as the system's does.
    static func plateFills(_ model: AppModel, _ ui: Driver) async {
        guard let story = require("a story with subtasks", tops(model).first { !model.taskTree.children(of: $0).isEmpty }) else { return }
        let (filter, shown) = (model.settings.storyFilter, model.shownDescriptions)
        defer { Look.shared.appearance = .system; model.settings.storyFilter = filter; model.shownDescriptions = shown }
        if model.task(story)?.body.isEmpty != false { model.setDescription(story, "Why it matters.") }
        model.settings.storyFilter.insert(story)
        model.shownDescriptions.insert(story)
        await ui.settle(0.4)
        let dark = ui.window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let other = NSAppearance(named: dark ? .aqua : .darkAqua) else { return fail("the other look") }
        var wanted: CGColor?
        other.performAsCurrentDrawingAppearance { wanted = Ink.onFill.ns.cgColor }
        Look.shared.appearance = dark ? .light : .dark
        await check("Settings › Appearance sets the app's look", NSApp.appearance?.name == other.name, "\(String(describing: NSApp.appearance?.name))")
        await ui.settle(0.3)
        func fills() -> [CGColor?] { ui.taskCell(story).map { [$0.filter.layer?.backgroundColor, $0.note.layer?.backgroundColor] } ?? [] }
        await check("a story's filter and description buttons, on, take the new look's fill after a light and dark switch",
                    fills().count == 2 && fills().allSatisfy { $0 == wanted }, "\(fills()) for \(String(describing: wanted)), \(dark ? "dark" : "light") to the other")
        Look.shared.appearance = .system
        await check("System gives the look back to macOS", NSApp.appearance == nil)
        await ui.until { TestReset.otherLook(in: ui.window) == nil }
    }
}
