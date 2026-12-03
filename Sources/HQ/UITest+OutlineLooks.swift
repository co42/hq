import AppKit
import SwiftUI
import HQKit

extension UITest {
    // MARK: Modal

    /// The row's look: group gaps, a hidden description's first line, the status menu, # completion, the modal's tags.
    /// A top-level task is a one-line card until it has subtasks to show, then a story (2026-12-01, T-864).
    static func storyCards(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, _ coordinator: OutlineCoordinator) async {
        guard let loose = model.addTask(status: .todo, title: "Loose task with a title long enough to need the card's whole width, and more") else {
            return await check("a loose top-level task", false)
        }
        let id = loose.id
        func row() -> Int { outline.row(forItem: coordinator.node(.task(id))) }
        func cardHeight() -> CGFloat { row() < 0 ? 0 : outline.rect(ofRow: row()).height - coordinator.gap(of: id) }
        func shape() -> CardShape? { outline.cardsView.shapes.first { $0.key == "card:\(id)" } }
        func cell() -> TaskCell? { row() < 0 ? nil : outline.view(atColumn: 1, row: row(), makeIfNecessary: true) as? TaskCell }
        func titleOnFirstLine() -> Bool {
            guard let cell = cell() else { return false }
            cell.layoutSubtreeIfNeeded()
            return abs(cell.title.frame.midY - cell.glyph.frame.midY) < 1 && cell.title.frame.minX > cell.key.frame.maxX
        }
        // Taller than a subtask's line, its title semibold (2026-12-01, T-864).
        let rootHeight = 2 * Metric.rootCardPadding + Metric.cardLine
        func oneLine() -> Bool {
            !coordinator.isBig(id) && abs(cardHeight() - rootHeight) < 0.5 && shape()?.radius == Radius.row && titleOnFirstLine()
                && cell()?.title.font == KitType.titleStrong.nsFont
        }
        // Its content a card's padding in, as every card's on the page (2026-12-03, T-991).
        func glyphX() -> CGFloat? { cell().map { outline.convert($0.glyph.frame, from: $0).minX } }
        func padded() -> Bool {
            guard row() >= 0, let card = outline.cardFrame(ofRow: row()), let x = outline.contentFrame(ofRow: row())?.minX else { return false }
            return abs(x - card.minX - Metric.cardPadding) < 0.5
        }
        await check("a top-level task with no subtasks is a one-line card: its title semibold on the glyph's line, a root card's height, a card's radius, a card's padding",
                    oneLine() && padded(), "big \(coordinator.isBig(id)) height \(cardHeight()) radius \(String(describing: shape()?.radius)) font \(String(describing: cell()?.title.font))")
        // What shows under its line keeps the root card's padding below it.
        func under(_ view: (TaskCell) -> NSView?) -> Bool {
            guard let cell = cell() else { return false }
            cell.layoutSubtreeIfNeeded()
            guard let frame = view(cell)?.frame, view(cell)?.isHidden == false else { return false }
            return frame.minY >= cell.glyph.frame.maxY && frame.maxY <= cell.bounds.height - Metric.rootCardPadding + 0.5
        }
        model.block(id, reason: "Waiting on the storage team")
        await check("blocked: its reason under its line, a reason line taller, its padding kept below",
                    under { $0.reason } && abs(cardHeight() - rootHeight - Metric.reasonLine) < 0.5,
                    "height \(cardHeight()) reason \(String(describing: cell()?.reason.frame))")
        model.unblock(id)
        model.setDescription(id, "Why it matters, in a line.")
        model.toggleDescription(id)
        await check("its description shown: under its line, its padding kept below", under { $0.descriptionHost } && cardHeight() > rootHeight,
                    "height \(cardHeight()) description \(String(describing: cell()?.descriptionHost?.frame))")
        model.toggleDescription(id)
        await check("and hidden: a root card's height again", oneLine(), "height \(cardHeight())")
        // A drag over the top edge of the root card under it: the line in the gap between the two.
        if let next = model.addTask(after: id, title: "Loose neighbour") {
            await ui.settle(0.3)
            let kids = coordinator.snapshot.children(of: .header).filter { if case .task = $0 { true } else { false } }
            let nextRow = outline.row(forItem: coordinator.node(.task(next.id)))
            if let index = kids.firstIndex(of: .task(next.id)), let above = outline.cardFrame(ofRow: row()), let below = outline.cardFrame(ofRow: nextRow) {
                let probe = FakeDrag(tasks: [id], source: outline, at: outline.convert(NSPoint(x: below.midX, y: below.minY + 2), to: nil))
                let operation = coordinator.outlineView(outline, validateDrop: probe, proposedItem: coordinator.node(.header), proposedChildIndex: index)
                let line = outline.cardsView.dropLine
                await check("over the top edge of the next root card, a line in the gap between them", operation == .move
                            && line.map { $0.minY >= above.maxY - 0.5 && $0.maxY <= below.minY + 0.5 && abs($0.minX - below.minX) < 1 } == true,
                            "line \(String(describing: line)) above \(above) below \(below)")
                coordinator.dragEnded()
            } else {
                await check("two root cards one under the other", false, "\(kids)")
            }
            _ = model.deleteTasks([next.id], tell: false)
            await ui.settle(0.3)
        }
        let looseGlyph = glyphX()
        guard let step = model.addSubtask(to: id, title: "Its first step") else { return await check("a first subtask", false) }
        // A story's card: one line open, its progress under it folded, its padding the same on its four sides (T-962).
        func padding() -> [CGFloat] {
            guard row() >= 0, let card = outline.cardFrame(ofRow: row()), let content = outline.contentFrame(ofRow: row()) else { return [] }
            return [content.minY - card.minY, content.minX - card.minX, card.maxX - content.maxX, card.maxY - content.maxY]
        }
        func even() -> Bool { let sides = padding(); return sides.count == 4 && sides.allSatisfy { abs($0 - Metric.bigCardPadding) < 0.5 } }
        let openHeight = 2 * TaskCell.lineTop(.big) + Metric.cardLine
        let foldedHeight = TaskCell.lineTop(.big) + Metric.cardLine + TaskCell.progressGap + Metric.storyProgress + Metric.bigCardPadding
        // One card, its tray: its header bare on it, no card of its own but a selection's or Blocked ring (T-991).
        func bare() -> Bool { outline.cardsView.shapes.contains { $0.key == "tray:\(id)" } && shape().map { $0.kind == .flat && $0.ring != nil } ?? true }
        await check("its first subtask makes it a story, one line open bare on its tray: its title on the glyph's line, no progress, its padding even",
                    coordinator.isBig(id) && abs(cardHeight() - openHeight) < 0.5 && titleOnFirstLine() && cell()?.storyHost == nil
                    && cell()?.title.font == KitType.storyTitle.nsFont && even() && bare(),
                    "height \(cardHeight()) padding \(padding()) progress \(String(describing: cell()?.storyHost?.frame)) shape \(String(describing: shape()))")
        await check("its header on its tray's edges, its glyph where the one-line card's was",
                    outline.cardsView.shapes.first { $0.key == "tray:\(id)" }?.rect.minX == outline.cardFrame(ofRow: row())?.minX
                    && looseGlyph.flatMap { was in glyphX().map { abs($0 - was) < 0.5 } } == true, "glyph \(String(describing: glyphX())) was \(String(describing: looseGlyph))")
        await check("open, its glyph's tooltip says its progress", cell()?.glyph.toolTip?.hasSuffix("0 of 1 done") == true, "\(String(describing: cell()?.glyph.toolTip))")
        coordinator.toggleFold(id)
        await check("folded: its progress under its line, its padding even on its four sides, one tray and no card in it",
                    coordinator.isBig(id) && cell()?.storyHost != nil && bare() && abs(cardHeight() - foldedHeight) < 0.5 && even(),
                    "height \(cardHeight()) padding \(padding()) shape \(String(describing: shape()))")
        coordinator.toggleFold(id)
        await check("open again: one line", abs(cardHeight() - openHeight) < 0.5 && cell()?.storyHost == nil && even(), "height \(cardHeight()) padding \(padding())")
        func stepHeight() -> CGFloat {
            let row = outline.row(forItem: coordinator.node(.task(step.id)))
            return row < 0 ? 0 : outline.rect(ofRow: row).height - coordinator.gap(of: step.id)
        }
        await check("its subtask keeps a line's height", abs(stepHeight() - Metric.outlineRow) < 0.5, "height \(stepHeight())")
        // Its tray's foot: its subtask's row and the tray's padding.
        func trayFoot() -> CGFloat? {
            let last = outline.row(forItem: coordinator.node(.task(step.id)))
            return last < 0 ? nil : outline.rect(ofRow: last).maxY + Metric.storyTrayPadding
        }
        await check("its tray slides to its new size with its rows", outline.rowsInPlace && outline.cardsView.shapes.first { $0.key == "tray:\(id)" }
                        .map { tray in trayFoot().map { abs(tray.rect.maxY - $0) < 0.5 } ?? false } == true,
                    within: 3)
        model.showDone = false
        model.setStatus(step.id, .done)
        await check("its only subtask done and hidden by the Done toggle: a one-line card again, its progress at the line's end",
                    oneLine() && cell().map { !$0.progress.isHidden } == true, "height \(cardHeight())")
        model.showDone = true
        await check("Done shown: a story again", coordinator.isBig(id))
        _ = model.deleteTasks([step.id], tell: false)
        await check("its last subtask deleted: a one-line card again", oneLine(), "height \(cardHeight())")
        _ = model.deleteTasks([id], tell: false)
        await ui.settle(0.4)
    }

    static func outlineLooks(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else { return await check("the outline is on the page", false) }
        model.shownDescriptions = []
        // Its checks step a card through Done and keep reading it: done tasks show.
        model.showDone = true
        // Run alone, the overview has none of the earlier groups' tasks.
        if !tops(model).contains(where: { !model.taskTree.children(of: $0).isEmpty }),
           model.addTask(status: .todo, title: "Looks after") != nil, let parent = model.addTask(status: .todo, title: "Looks parent") {
            _ = model.addSubtask(to: parent.id, title: "Looks child")
            await ui.settle(0.5)
        }
        let top = tops(model)
        guard top.count >= 2, let parent = top.first(where: { !model.taskTree.children(of: $0).isEmpty }),
              let child = model.taskTree.children(of: parent).first else { return await check("tasks with subtasks on the overview", false) }
        await ui.settle(0.4)
        func height(_ id: Int) -> CGFloat { outline.rect(ofRow: outline.row(forItem: coordinator.node(.task(id)))).height }
        func lineHeight(_ id: Int) -> CGFloat { height(id) - (model.tasksWithOutputs.contains(id) ? Metric.linksLine : 0) }
        await check("the Files and Artifacts section lists files", model.listedFiles.first.map { ui.anchor("item:file:\($0.id)") != nil } ?? true)
        // A task with a link: one of the seed's, else the last top-level task gets a PR for these checks.
        var lent: (task: Int, route: ModalRoute)?
        if !top.contains(where: { model.tasksWithOutputs.contains($0) }), let last = top.last, let pr = model.github?.items.first {
            lent = (last, .github(pr.url))
            model.link(.github(pr.url), to: last)
            await ui.settle(0.5)
        }
        let linkedTask = top.first { model.tasksWithOutputs.contains($0) }
        await check("a task with a link on the overview", linkedTask != nil)
        if let linkedTask, !model.descriptionShownInOutline(linkedTask) {
            // On the card's first line, at its end: no line of their own (2026-11-10).
            let stack = TaskCell.stack(model, linkedTask, size: coordinator.size(of: linkedTask), description: false, folded: coordinator.showsProgress(linkedTask))
            await check("a task's links take no line of their own", height(linkedTask) == coordinator.gap(of: linkedTask) + stack.height, "\(height(linkedTask))")
            let linkedRow = outline.row(forItem: coordinator.node(.task(linkedTask)))
            if let linkedCell = require("the linked task's cell", outline.view(atColumn: 1, row: linkedRow, makeIfNecessary: true) as? TaskCell) {
                linkedCell.layoutSubtreeIfNeeded()
                await check("they sit at the end of its first line", !linkedCell.links.isHidden && !linkedCell.links.tokens.isEmpty
                      && abs(linkedCell.links.frame.midY - linkedCell.glyph.frame.midY) < 1 && linkedCell.links.frame.minX > linkedCell.key.frame.maxX,
                      "\(linkedCell.links.frame) glyph \(linkedCell.glyph.frame)")
            }
        }
        if let lent { model.unlink(lent.route, from: lent.task); await ui.settle(0.4) }
        // Stories stand apart; one-line top-level cards follow each other a card's gap apart (2026-12-01, T-864). A header
        // sits at its tray's top, no padding above it (T-991).
        let topGap = coordinator.isBig(top[0]) || coordinator.isBig(top[1]) ? Metric.storyGap : Metric.taskGap
        await check("the first task sits at the list's top, a story a story's gap from the task before, a subtask a card's gap",
              coordinator.gap(of: top[0]) == 0 && coordinator.gap(of: top[1]) >= topGap
              && coordinator.gap(of: child) >= Metric.taskGap && coordinator.gap(of: child) < Metric.storyGap,
              "\(height(top[0])) \(height(top[1])) \(height(child))")
        await storyCards(model, ui, outline, coordinator)
        await narrowChips(model, ui, outline, coordinator)

        // A description, hidden: the card's button says it has one; Show Description shows it.
        model.setDescription(child, "**Why**: the canary flaps.\n\nMore below.")
        await ui.settle(0.5)
        let row = outline.row(forItem: coordinator.node(.task(child)))
        guard let first = outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell else { return await check("the subtask's row", false) }
        // The edits below reload the row: always its current cell.
        var cell: TaskCell {
            outline.view(atColumn: 1, row: outline.row(forItem: coordinator.node(.task(child))), makeIfNecessary: true) as? TaskCell ?? first
        }
        cell.layoutSubtreeIfNeeded()
        // A subtask's card: its description button in the corner, nothing on the title's line (2026-11-10); Show Description
        // shows it in the card, under its line.
        await check("a hidden description shows as the card's description button, no other mark", !cell.note.isHidden
              && !cell.subviews.contains { $0 is NSButton && !$0.isHidden && $0 !== cell.note })
        model.toggleDescription(child)
        await ui.settle(0.5)
        await check("Show Description shows it", model.descriptionShownInOutline(child))
        if let shownHost = require("the shown description's host", cell.descriptionHost) {
            await check("under the card's first line, from where the lines under it start", shownHost.frame.minY >= cell.glyph.frame.maxY
                  && shownHost.frame.minX == TaskCell.titleX, "\(shownHost.frame)")
        }
        model.toggleDescription(child)
        await ui.settle(0.5)
        await check("and hides it", !model.descriptionShownInOutline(child))

        // A click on the status glyph steps to the next status, through the outline as AppKit delivers it.
        if let before = model.task(child)?.status {
            cell.layoutSubtreeIfNeeded()
            let glyphFrame = cell.glyph.convert(cell.glyph.bounds, to: nil)
            if let click = ui.mouseDown(NSPoint(x: glyphFrame.midX, y: glyphFrame.midY), clicks: 1) { outline.mouseDown(with: click) }
            await ui.settle(0.3)
            let all = TaskStatus.allCases
            let next = all[((all.firstIndex(of: before) ?? 0) + 1) % all.count]
            await check("a click on the status glyph steps to the next status", model.task(child)?.status == next,
                  "\(before) → \(String(describing: model.task(child)?.status))")
            model.setStatus(child, before)
            await ui.settle(0.3)
        } else {
            await check("the subtask's status", false)
        }

        // The status glyph picks any status; ⌘-click steps to the next.
        cell.glyph.onPick(.doing)
        await ui.settle(0.3)
        await check("the status menu sets the status it picks", model.task(child)?.status == .doing)
        cell.glyph.onNext()
        await ui.settle(0.3)
        await check("Command-click on the status moves to the next one", model.task(child)?.status == .done)

        // The task's key shows whole, three digits too.
        cell.key.stringValue = "T-1066"
        cell.setHovered(true)
        cell.needsLayout = true
        cell.layoutSubtreeIfNeeded()
        let keyText = ceil(("T-1066" as NSString).size(withAttributes: [.font: KitType.key.nsFont]).width)
        await check("a task's key fits its label", cell.key.frame.width >= keyText + 2 && cell.key.frame.maxX <= cell.bounds.width, "\(cell.key.frame) for \(keyText)")
        cell.setHovered(false)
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
            await ui.settle(0.4)
            func childCell() -> TaskCell? { outline.view(atColumn: 1, row: outline.row(forItem: coordinator.node(.task(child))), makeIfNecessary: true) as? TaskCell }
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
            await check("a grandchild and a great-grandchild", false)
        }

        // A click on a row's key copies its key and title, through the outline as AppKit delivers it.
        // The edits above reload rows: the row's cell now may be another view.
        let keyRow = outline.row(forItem: coordinator.node(.task(child)))
        if keyRow >= 0 { ui.show(row: keyRow, in: outline) }
        if let task = model.task(child), let cell = outline.view(atColumn: 1, row: keyRow, makeIfNecessary: true) as? TaskCell {
            cell.scrollToVisible(cell.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
            cell.setHovered(true)
            ui.window.layoutIfNeeded()
            cell.layoutSubtreeIfNeeded()
            let point = cell.key.convert(NSPoint(x: cell.key.bounds.midX, y: cell.key.bounds.midY), to: nil)
            Pasteboard.copied = nil
            if let click = ui.mouseDown(point, clicks: 1) { outline.mouseDown(with: click) }
            await ui.settle(0.2)
            let copied = Pasteboard.copied
            await check("a click on a task's key copies its line, as Copy does (T-358)", copied == "Task \(task.key): \(task.title)",
                  "\(copied ?? "nothing"), hits \(cell.button(at: point).map { String(describing: type(of: $0)) } ?? "none"), row \(outline.row(at: outline.convert(point, from: nil))) of \(keyRow), in outline \(cell.superview != nil), key \(cell.key.frame) hidden \(cell.key.isHidden), copies \(cell.key.copied)")
            await check("and the key turns the accent color", cell.key.textColor == Ink.accentNS)
            cell.setHovered(false)
        } else {
            await check("the subtask's row", false)
        }

        // The face sits in its slot at the card's start; with nobody on the task, the plain avatar, a click offering Start Session….
        if let faces = outline.view(atColumn: 0, row: keyRow, makeIfNecessary: true) as? FacesCell {
            faces.layoutSubtreeIfNeeded()
            let nobody = model.sessions(on: child, includeEnded: true).isEmpty
            await check("the plain avatar when nobody is on the task, before its status", nobody ? !faces.noSession.isHidden
                  && faces.convert(faces.noSession.frame, to: outline).maxX <= cell.convert(cell.glyph.frame, to: outline).minX : faces.noSession.isHidden)
            if nobody {
                var offered: String?
                let show = FaceMenu.show
                FaceMenu.show = { menu, id, _, _ in offered = id + ": " + menu.items.map(\.title).joined(separator: ", ") }
                let avatar = faces.noSession.convert(NSPoint(x: faces.noSession.bounds.midX, y: faces.noSession.bounds.midY), to: nil)
                if let click = ui.mouseDown(avatar, clicks: 1) { outline.mouseDown(with: click) }
                await ui.settle(0.3)
                FaceMenu.show = show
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
            if let session = model.gridSessions.first {
                model.link(task: child, session: session.id)
                await ui.settle(0.4)
                faces.layoutSubtreeIfNeeded()
                func face() -> NSView? { faces.subviews.first { $0 is FaceStackView } }
                func facePoint() -> NSPoint { face().map { $0.convert(NSPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) } ?? .zero }
                await check("the face shows at the card's start, before its status, and takes the click", ui.hitView(facePoint()) is FaceStackView
                      && (face().map { faces.convert($0.frame, to: outline).maxX <= cell.convert(cell.glyph.frame, to: outline).minX } ?? false),
                      String(describing: ui.hitView(facePoint()).map { type(of: $0) }))
                let point = facePoint()
                var shown: String?
                let show = FaceMenu.show
                FaceMenu.show = { _, id, _, _ in shown = id }
                if let click = ui.mouseDown(point, clicks: 1) { outline.mouseDown(with: click) }
                await ui.settle(0.3)
                await check("a click on a task's face shows its session's menu at once, not Start Session", shown == session.id && model.modal == nil,
                      "\(shown ?? "-") \(String(describing: model.modal))")
                FaceMenu.show = show
                model.unlink(task: child, session: session.id)
                await ui.settle(0.3)
            }
        } else {
            await check("the subtask's faces", false)
        }


        // # in a title lists what it can become.
        let editor = NSTextView()
        editor.string = "Fix #rev"
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        let word = OutlineCoordinator.hashWord(in: editor)
        await check("the word after # is completed", word?.text == "rev" && word?.range == NSRange(location: 5, length: 3), "\(String(describing: word))")
        editor.string = "Fix PR#418"
        editor.setSelectedRange(NSRange(location: 10, length: 0))
        await check("# inside a word isn't", OutlineCoordinator.hashWord(in: editor) == nil)

        // The modal's tags: + adds one.
        model.open(.task(child))
        await ui.settle(1)
        await check("+ shows after the tags in the modal", ui.anchor("tag-adder") != nil)
        if let plus = ui.anchor("tag-adder"), ui.canClickTables {
            await ui.click(plus, inSheet: true)
            await ui.settle(0.5)
            await ui.type("fresh")
            await ui.key(.return)
            await ui.settle(0.5)
            await tableCheck(ui, "+ after the tags adds one", model.task(child)?.tags.contains("fresh") == true, "\(model.task(child)?.tags ?? [])")
            await ui.key(.escape)
        } else {
            skip("+ after the tags adds one")
        }
        model.closeModal()
        model.shownDescriptions = []
        await ui.settle(0.6)
        // A ring with nothing started is only a grey track: hidden until something under it starts (2026-11-07).
        // On a block's header: a top-level task shows its progress line instead.
        if let holder = model.addTask(status: .todo, title: "Holds a block"), let fresh = model.addSubtask(to: holder.id, title: "Nothing started yet"),
           let first = model.addSubtask(to: fresh.id, title: "First part"),
           model.addSubtask(to: fresh.id, title: "Second part") != nil {
            await ui.settle(0.4)
            // Laid out on screen: a cell made off screen keeps its defaults.
            func bar() -> BlockProgressView? {
                let row = outline.row(forItem: coordinator.node(.task(fresh.id)))
                guard let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell else { return nil }
                cell.scrollToVisible(cell.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
                ui.window.layoutIfNeeded()
                cell.layoutSubtreeIfNeeded()
                return cell.progress
            }
            let resting = bar()
            let shownAtRest = resting?.isHidden == false && resting?.tally.total == 2
            model.setStatus(first.id, .doing)
            await ui.settle(0.4)
            await check("a block's progress shows on its header, 0/2 with nothing started, and counts one doing once it starts", shownAtRest && bar()?.tally.doing == 1,
                  "\(String(describing: resting?.tally)) → \(String(describing: bar()?.tally))")
            model.deleteTasks([holder.id])
            await ui.settle(0.3)
        } else {
            await check("a task that holds a block, and its subtask", false)
        }

    }
}
