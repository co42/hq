import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// Teams on the grid (T-409, T-410): a team's faces and toggle; its card open over the cards below and the next section,
/// one at a time, folded by a click outside, Escape or ⌘↑; the arrows through its rows; a session dropped on
/// another asks Move Under or Make Root. Its menus are the self-test's.
extension UITest {
    /// A group on the seed's team of four on the grid; the drop menu's chooser is put back after it.
    static func onTeam(_ run: @escaping @MainActor (AppModel, Driver, SessionGrid.CardCollection, SessionGrid.Coordinator, String) async -> Void)
        -> @MainActor (AppModel, Driver) async -> Void {
        { model, ui in
            guard let (collection, grid) = ui.grid, let lead = model.gridRoots.first(where: { model.team(of: $0.id).count == 4 })?.id else {
                return fail("the seed's team on the grid")
            }
            let picked = DropMenu.pick
            await run(model, ui, collection, grid, lead)
            DropMenu.pick = picked
        }
    }

    /// The next header pinned, a poll then, and back down: an open team at the grid's end still draws over that section (T-929, T-980).
    static func openAfterPin(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator, _ lead: String) async {
        let name = "after the next header pinned and came back down, the open team at the grid's end"
        let next = PageSection.allCases[PageSection.allCases.firstIndex(of: .sessions)! + 1]
        _ = model.placeSession(lead, at: SessionPlace(parent: nil))
        await ui.settle(0.3)
        guard let scroll = collection.superview?.enclosingScrollView, let section = ui.anchorFrame("page-section:\(next.rawValue)") else {
            return fail("\(name): the page")
        }
        let foot = ui.window.contentLayoutRect.maxY, flipped = scroll.documentView?.isFlipped ?? true, by = foot + Space.xl - section.maxY
        func move(by: CGFloat) async {
            let origin = scroll.contentView.bounds.origin.y
            scroll.contentView.scroll(to: NSPoint(x: 0, y: flipped ? origin + by : origin - by))
            scroll.reflectScrolledClipView(scroll.contentView)
            await ui.settle(0.4)
        }
        await move(by: by)
        // A poll while it's pinned: the section makes new rows then.
        if var pr = model.github?.items.first(where: { $0.kind == .pullRequest }) {
            pr.url += "-polled"
            pr.number += 1000
            model.github?.items.insert(pr, at: 0)
            await ui.settle(0.4)
        }
        await move(by: -by - Space.xxl)
        collection.scrollToVisible(collection.bounds)
        model.toggleTeam(lead)
        guard let open = await openCard(ui) else { return fail(name, "no open card") }
        open.scrollToVisible(open.bounds)
        ui.window.layoutIfNeeded()
        await ui.settle(0.3)
        let card = open.convert(open.bounds, to: nil), bottom = collection.convert(collection.bounds, to: nil).minY
        let past = NSPoint(x: card.midX, y: (card.minY + bottom) / 2)
        guard bottom - card.minY > Space.lg, ui.anchorFrame("page-section:\(next.rawValue)")?.contains(past) == true else {
            return fail(name, "card bottom \(Int(card.minY)), grid bottom \(Int(bottom)), \(next.rawValue) \(ui.anchorFrame("page-section:\(next.rawValue)") ?? .zero)")
        }
        // Its part past the grid: Sessions' pinned header draws over its top, as over every card (§4).
        let over = drawnOver(open, in: NSRect(x: card.minX, y: card.minY, width: card.width, height: bottom - card.minY))
        await check("\(name) draws over that section and takes its clicks", over.isEmpty && ui.hitView(past) === open,
                    "drawn over it: \(over.prefix(4)), hit \(ui.hitView(past).map { "\(type(of: $0))" } ?? "nothing")")
        model.toggleTeam(lead)
    }

    /// The layers drawn after a view's, in its window, that draw over a rect of it (window coordinates): what shows over
    /// it there, a window capture or not. Layers that draw nothing (SwiftUI's key-view proxies) don't count.
    static func drawnOver(_ view: NSView, in rect: NSRect) -> [String] {
        guard let mine = view.layer, let content = view.window?.contentView, let root = content.layer else { return ["no layer"] }
        let frame = content.convert(rect, from: nil).intersection(mine.convert(mine.bounds, to: root)).insetBy(dx: 1, dy: 1)
        guard !frame.isEmpty else { return ["nothing of it in \(rect)"] }
        func draws(_ layer: CALayer) -> Bool {
            guard !layer.isHidden, layer.opacity > 0, layer.convert(layer.bounds, to: root).intersects(frame) else { return false }
            return layer.contents != nil || layer.backgroundColor.map { $0.alpha > 0 } == true || layer.borderWidth > 0 || layer.shadowOpacity > 0
                || (layer.sublayers ?? []).contains(where: draws)
        }
        var over: [String] = [], layer = mine
        while let parent = layer.superlayer, layer !== root {
            let later = (parent.sublayers ?? []).drop { $0 !== layer }.dropFirst()
            over += later.filter(draws).map { layer in
                let view = (layer.delegate as? NSView).map { "\(type(of: $0)) " } ?? ""
                return "\(view)\(type(of: layer)) \(Int(layer.convert(layer.bounds, to: root).minY))+\(Int(layer.bounds.height))"
            }
            layer = parent
        }
        return over
    }

    /// A pinned header's band covers what went under it, in the page's order whatever it is: Sessions' cards under the next
    /// header, Tasks' outline under Pull Requests' with Tasks first, and an open team under Sessions' own header, whose
    /// controls keep their clicks.
    static func pinnedOverCards(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ lead: String) async {
        guard let scroll = collection.superview?.enclosingScrollView, let document = scroll.documentView, let outline = ui.outline else {
            return fail("the page, its grid and its outline")
        }
        let order = model.settings.sectionOrder, line = ui.window.contentLayoutRect.maxY, height = ui.window.frame.height
        func move(by: CGFloat) async {
            let origin = scroll.contentView.bounds.origin.y
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? origin + by : origin - by))
            scroll.reflectScrolledClipView(scroll.contentView)
            await ui.settle(0.4)
        }
        func top() async {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
            await ui.settle(0.3)
        }
        defer {
            model.settings.sectionOrder = order
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        // The next section's top just past the line: its header pins, the views of the one before under the toolbar.
        func covered(_ views: [NSView], under next: PageSection, _ name: String) async {
            guard let section = ui.anchorFrame("page-section:\(next.rawValue)") else { return fail(name, "no \(next.rawValue)") }
            // The walk finds them where nothing covers them.
            let seen = views.first.map { showing($0, in: $0.convert($0.bounds, to: nil), ui.window) } ?? []
            await move(by: line + Space.sm - section.maxY)
            let shown = views.map { $0.convert($0.bounds, to: nil) }.filter { $0.maxY > line + 1 && $0.minY < height - 1 }
            guard (ui.anchorFrame("page-section:\(next.rawValue)")?.maxY ?? 0) > line, let view = views.first(where: { shown.contains($0.convert($0.bounds, to: nil)) }) else {
                return fail(name, "nothing under the toolbar, \(next.rawValue) \(ui.anchorFrame("page-section:\(next.rawValue)") ?? .zero), line \(Int(line))")
            }
            let frame = view.convert(view.bounds, to: nil), part = NSRect(x: frame.minX, y: max(frame.minY, line + 1), width: frame.width, height: frame.maxY - max(frame.minY, line + 1))
            let shows = showing(view, in: part, ui.window)
            await check(name, !seen.isEmpty && shows.isEmpty, "seen at rest at \(seen.count) points, \(type(of: view)) shows at \(shows.prefix(3)) of \(part.integral)")
        }
        await covered(cardViews(collection), under: PageSection.allCases[1], "the next header's band covers the cards gone under the toolbar")
        await top()
        model.settings.sectionOrder = [.tasks, .pullRequests, .sessions, .files]
        await Driver.holdStill(1, drawn: true)
        await covered([outline], under: .pullRequests, "with Tasks first, Pull Requests' band covers its outline gone under the toolbar")
        model.settings.sectionOrder = order
        await top()
        await Driver.holdStill(1, drawn: true)

        // Sessions' header pinned over its open team: the card's top goes under the band, its rest keeps its clicks.
        let name = "Sessions' pinned header covers its open team"
        model.toggleTeam(lead)
        guard let open = await openCard(ui) else { return fail(name, "no open card") }
        let foot = line - Metric.sectionBar - Space.xs
        await move(by: foot + Space.xl - open.convert(open.bounds, to: nil).maxY)
        let card = open.convert(open.bounds, to: nil)
        guard model.openTeam == lead, card.maxY > foot + Space.md, card.minY < foot - Space.xl, let roles = ui.anchorFrame("roles-button"), roles.minY >= foot else {
            return fail(name, "open \(model.openTeam ?? "none"), card \(card.integral), band's foot \(Int(foot)), Roles \(ui.anchorFrame("roles-button") ?? .zero)")
        }
        let shows = showing(open, in: NSRect(x: card.minX, y: foot + 1, width: card.width, height: card.maxY - foot - 1), ui.window)
        let below = showing(open, in: NSRect(x: card.minX, y: card.minY, width: card.width, height: foot - card.minY), ui.window)
        await check(name, !below.isEmpty && shows.isEmpty, "shown under the band at \(below.count) points, the card shows at \(shows.prefix(3)) over the band's foot at \(Int(foot))")
        let hit = ui.hitView(NSPoint(x: roles.midX, y: roles.midY))
        await check("\(name): its Roles button takes the click there", hit.map { !sequence(first: $0, next: \.superview).contains { $0 is TeamCardView } } ?? false,
                    "hit \(hit.map { "\(type(of: $0))" } ?? "nothing")")
        let inside = NSPoint(x: card.midX, y: (foot + card.minY) / 2)
        await check("\(name): under the band, the card takes its clicks", ui.hitView(inside) === open, "hit \(ui.hitView(inside).map { "\(type(of: $0))" } ?? "nothing")")
        await bandFootPlain(ui, foot: foot)
        model.toggleTeam(lead)
    }

    /// As the window server draws it, in the page's margin left of the cards, a pinned band's foot draws no line: just above
    /// and just below it, the same sky (T-1233).
    private static func bandFootPlain(_ ui: Driver, foot: CGFloat) async {
        let name = "a pinned header's band ends with no line at its foot"
        await Driver.holdStill(0.5, drawn: true)
        let image = Snapshot.screenHidden ? nil : await Snapshot.grab(ui.window)
        if UITest.skipHidden(name) { return }
        guard let image else { return fail(name, "no capture: \(Snapshot.whyNoCapture(ui.window))") }
        let scale = CGFloat(image.width) / ui.window.frame.width
        // The foot from the window's top, as the capture reads it.
        let top = ui.window.frame.height - foot
        let strip = CGRect(x: 2 * scale, y: (top - 3) * scale, width: (Metric.pageMargin - 4) * scale, height: 6 * scale).integral // grid: ok a strip of pixels around the foot
        guard let pixels = image.cropping(to: strip).flatMap({ Snapshot.Pixels($0, except: nil) }) else { return fail(name, "no pixels at the foot") }
        let rows = pixels.bytes.count / (pixels.width * 4)
        let luma = (0..<rows).map { row in
            stride(from: row * pixels.width * 4, to: (row + 1) * pixels.width * 4, by: 4)
                .map { 0.2126 * Double(pixels.bytes[$0]) + 0.7152 * Double(pixels.bytes[$0 + 1]) + 0.0722 * Double(pixels.bytes[$0 + 2]) }
                .reduce(0, +) / Double(pixels.width)
        }
        // A line is a row that strays from its neighbors; the sky's own gradient moves less than a level per row.
        let strays = luma.indices.dropFirst().dropLast().map { abs(luma[$0] - (luma[$0 - 1] + luma[$0 + 1]) / 2) }
        await check(name, (strays.max() ?? 0) < 2, "rows' luminance \(luma.map { String(format: "%.1f", $0) }.joined(separator: ", ")) at the foot \(Int(foot))")
    }

    /// Where a view shows on top in a rect of its window (window coordinates), on a grid of points 8 pt apart: the layer the
    /// window draws last there is one of its own. Clips, hidden and transparent layers are left out, as compositing does.
    static func showing(_ view: NSView, in rect: NSRect, _ window: NSWindow) -> [NSPoint] {
        guard let mine = view.layer else { return [] }
        var points: [NSPoint] = []
        for y in stride(from: rect.minY + 1, to: rect.maxY, by: 8) {
            for x in stride(from: rect.minX + 4, to: rect.maxX, by: 8) {
                let point = NSPoint(x: x, y: y)
                if let top = topDrawn(at: point, in: window), sequence(first: top, next: \.superlayer).contains(where: { $0 === mine }) { points.append(point) }
            }
        }
        return points
    }

    /// The layer a window draws last at a point (window coordinates).
    static func topDrawn(at point: NSPoint, in window: NSWindow) -> CALayer? {
        guard let content = window.contentView, let root = content.layer else { return nil }
        let spot = content.convert(point, from: nil)
        func visit(_ layer: CALayer, _ clip: CGRect) -> CALayer? {
            guard !layer.isHidden, layer.opacity > 0 else { return nil }
            let frame = layer.convert(layer.bounds, to: root)
            var clip = clip
            if layer.masksToBounds { clip = clip.intersection(frame) }
            if let mask = layer.mask { clip = clip.intersection(layer.convert(mask.frame, to: root)) }
            guard clip.contains(spot) else { return nil }
            var top: CALayer? = frame.contains(spot) && (layer.contents != nil || layer.backgroundColor.map { $0.alpha > 0 } == true) ? layer : nil
            for sub in (layer.sublayers ?? []).enumerated().sorted(by: { ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset) }) {
                if let hit = visit(sub.element, clip) { top = hit }
            }
            return top
        }
        return visit(root, .infinite)
    }

    /// A card's view on the grid, scrolled into view.
    static func card(_ id: String, _ collection: NSCollectionView, _ grid: SessionGrid.Coordinator) -> SessionGrid.CardView? {
        guard let index = grid.ids.firstIndex(of: id), let card = collection.item(at: IndexPath(item: index, section: 0))?.view as? SessionGrid.CardView else { return nil }
        card.scrollToVisible(card.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
        return card
    }

    /// A press and release on a view, as the window hands them to it: a background run takes them too.
    static func press(_ view: NSView, at point: NSPoint, _ ui: Driver, clicks: Int = 1) async {
        for click in 1...clicks {
            guard let down = ui.mouseEvent(.leftMouseDown, at: point, clicks: click), let up = ui.mouseEvent(.leftMouseUp, at: point, clicks: click) else { return }
            // A collection view tracks the press up to its release: the release waits in the queue.
            NSApp.postEvent(up, atStart: false)
            view.mouseDown(with: down)
            view.mouseUp(with: up)
        }
        await ui.settle(0.2)
    }

    /// The middle of a rect of a view, in window coordinates.
    static func center(_ rect: NSRect, in view: NSView) -> NSPoint {
        let frame = view.convert(rect, to: nil)
        return NSPoint(x: frame.midX, y: frame.midY)
    }

    static func openCard(_ ui: Driver) async -> TeamCardView? {
        await ui.found { ui.find(TeamCardView.self).flatMap { $0.window == nil ? nil : $0 } }
    }

    /// The card views on the grid: one per top-level session, each inside the grid.
    static func cardViews(_ collection: NSCollectionView) -> [NSView] {
        collection.subviews.filter { $0 is SessionGrid.CardView && !$0.isHiddenOrHasHiddenAncestor }
    }

    /// Top-level sessions that move into a team leave the grid with their card views, whatever happens in between.
    static func cardsFollowRoots(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator, _ lead: String) async {
        for round in 1...3 {
            let loose = model.gridRoots.filter { $0.isRunning && $0.id != lead && model.team(of: $0.id).isEmpty }.map(\.id)
            guard loose.count >= 2 else { return fail("two top-level sessions to move") }
            model.setParent(loose[0], to: lead)
            model.setParent(loose[1], to: lead)
            await ui.settle(0.3)
            await endUndoGroup(model)
            await ui.undo()
            model.setParent(loose[0], to: lead)
            model.setParent(loose[1], to: lead)
            // A sheet at once, and a new card while it shows (Start a Session from it).
            model.beginStart(parent: round == 2 ? lead : nil)
            await ui.until { ui.window.attachedSheet != nil }
            model.startDraft?.name = "Round \(round)"
            model.startFromDraft()
            await ui.until { ui.window.attachedSheet == nil }
            func outside() -> [NSView] {
                let bounds = collection.bounds.insetBy(dx: -1, dy: -1)
                return cardViews(collection).filter { !bounds.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            }
            await check("round \(round): cards moved into a team leave with their views, the others inside the grid",
                        grid.ids == model.gridRoots.map(\.id) && cardViews(collection).count == grid.ids.count
                            && cardViews(collection).allSatisfy { $0.alphaValue == 1 } && outside().isEmpty,
                        "\(cardViews(collection).count) card views for \(grid.ids.count) cards, \(outside().count) outside")
            await scenario(model, ui)
        }
    }

    // MARK: The card

    static func teamCard(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator, _ lead: String) async {
        let team = model.team(of: lead).map(\.session.id)
        guard let rollout = model.gridRoots.first(where: { !$0.isRunning })?.id, let first = grid.ids.first else { return fail("the closed leader") }
        await check("the grid shows the top-level sessions, a closed leader whose team runs among them",
                    grid.ids == model.gridRoots.map(\.id) && grid.ids.contains(rollout) && !team.contains { grid.ids.contains($0) },
                    "\(grid.ids.count) cards")
        guard let leadCard = card(lead, collection, grid) else { return fail("the team's card") }
        await ui.until { leadCard.tray != .zero }
        guard let content = leadCard.content else { return fail("the team card's content") }
        let spots = SessionCard.traySpots(content, in: leadCard.tray)
        // A narrow card shows the first faces and "+N", the one that needs the user among them (T-901).
        let asking = team[2]
        let shown = SessionCard.trayFaces(content).shown.map(\.id)
        await check("at rest, the team's faces in their order, the one that needs the user among them, and its toggle",
                    spots.faces.map(\.id) == shown && shown == team.filter(shown.contains) && shown.contains(asking) && shown.count >= 2
                    && spots.toggle.minX > spots.faces.last?.rect.maxX ?? 0, "\(spots.faces.count) faces of \(team.count)")

        // A small face focuses its terminal, as every face does; nothing is selected.
        guard let askingFace = spots.faces.first(where: { $0.id == asking }) else { return fail("the asking session's face in the tray") }
        model.selectSection(nil)
        let logged = model.ghosttyLog.count
        await press(collection, at: center(askingFace.rect, in: leadCard), ui)
        await check("a click on a team's face focuses that session's terminal, and selects nothing",
                    model.ghosttyLog.count == logged + 1 && model.ghosttyLog.last == "focus \(model.session(asking)?.tty ?? "-")" && model.selectedSession == nil,
                    "\(model.ghosttyLog.suffix(1))")

        // A hook event on one session draws its own card again, none other.
        // The clock ticks every 30 s and redraws every card: a round it crosses goes again, in the other state.
        var drawn = 0, ticked = false
        for state in [SessionState.working, .idle] {
            let renders = SessionGrid.CardItem.renders, minute = model.now
            if var item = require("the team's fourth session", model.session(team[3])) {
                item.status = SessionStatus(state: state, since: .now)
                model.put(item)
            }
            await ui.settle(0.4)
            drawn = SessionGrid.CardItem.renders - renders
            ticked = model.now != minute
            if !ticked { break }
        }
        await check("a session's new state redraws its team's card only", !ticked && drawn == 1, "\(drawn) cards\(ticked ? ", the clock ticked in both rounds" : "")")

        // The toggle opens the card itself, over the cards below: nothing on the page moves.
        let gridFrame = collection.convert(collection.bounds, to: nil)
        let frames = (0..<collection.numberOfItems(inSection: 0)).compactMap { collection.item(at: IndexPath(item: $0, section: 0))?.view.frame }
        await press(collection, at: center(spots.toggle, in: leadCard), ui)
        await check("the toggle opens the team", model.openTeam == lead)
        guard let open = await openCard(ui) else { return fail("the open team's card") }
        func cardFrame() -> NSRect { leadCard.convert(leadCard.bounds, to: nil) }
        func openFrame() -> NSRect { open.convert(open.bounds, to: nil) }
        await check("the open card starts where its card is, a row per session", abs(openFrame().minX - cardFrame().minX) < 1 && abs(openFrame().maxY - cardFrame().maxY) < 1
                    && abs(openFrame().width - cardFrame().width) < 1 && abs(openFrame().height - SessionCard.openHeight(rows: 4)) < 1, "\(openFrame()) over \(cardFrame())")
        await check("nothing on the page moves", collection.convert(collection.bounds, to: nil) == gridFrame
                    && (0..<collection.numberOfItems(inSection: 0)).compactMap { collection.item(at: IndexPath(item: $0, section: 0))?.view.frame } == frames)
        if let index = grid.ids.firstIndex(of: lead), grid.ids.indices.contains(index + grid.columns),
           let below = collection.item(at: IndexPath(item: index + grid.columns, section: 0))?.view {
            func overlap() -> NSRect { below.convert(below.bounds, to: nil).intersection(openFrame()) }
            await check("it floats over the card below and takes its clicks", !overlap().isEmpty && ui.hitView(NSPoint(x: overlap().midX, y: overlap().midY)) === open,
                        "\(overlap())")
        }

        // Its rows: a click selects, a double-click opens, a face focuses.
        guard let row = open.rowFrame(team[0]), let deep = open.rowFrame(team[1]) else { return fail("the open card's rows") }
        await press(open, at: center(row, in: open), ui)
        await check("a click on a row selects its session", model.selectedSession == team[0] && model.selectedSection == .sessions,
                    model.selectedSession ?? "-")
        await press(open, at: center(row, in: open), ui, clicks: 2)
        await check("a double-click on a row opens its session", model.modal == .session(team[0]), "\(String(describing: model.modal))")
        await ui.closeModal()
        let face = SessionCard.rowFace(depth: 2).offsetBy(dx: 0, dy: deep.minY)
        let focused = model.ghosttyLog.count
        await press(open, at: center(face, in: open), ui)
        await check("a click on a row's face focuses that session", model.ghosttyLog.count == focused + 1
                    && model.ghosttyLog.last == "focus \(model.session(team[1])?.tty ?? "-")", "\(model.ghosttyLog.suffix(1))")

        // One open at a time: another team's toggle folds the first.
        if let other = card(rollout, collection, grid) {
            await ui.until { other.tray != .zero }
            if let rest = other.content {
                await press(collection, at: center(SessionCard.traySpots(rest, in: other.tray).toggle, in: other), ui)
            }
            await check("opening another team folds the first: one open at a time", model.openTeam == rollout && open.content?.session.id != lead,
                        "\(model.openTeam ?? "none")")
        }

        // A click anywhere outside folds it, and does what it does there in the same click.
        model.toggleTeam(lead)
        await ui.settle(0.3)
        guard let firstCard = require("the first team's card", card(first, collection, grid)) else { return }
        await ui.click(center(firstCard.bounds, in: firstCard))
        await check("a click outside the open card folds it", model.openTeam == nil, model.openTeam ?? "none")
        await check("and the card clicked is selected in the same click", model.selectedSession == first, model.selectedSession ?? "-")

        // At the grid's end, it floats over the next section, whatever the sections' order (T-929).
        _ = model.placeSession(lead, at: SessionPlace(parent: nil))
        let orders: [([PageSection], String)] = [(PageSection.allCases, ""), ([.files, .sessions, .pullRequests, .tasks], ", Sessions second")]
        for (order, name) in orders {
            model.settings.sectionOrder = order
            guard let index = order.firstIndex(of: .sessions), order.indices.contains(index + 1) else { continue }
            let next = order[index + 1]
            await ui.settle(0.3)
            // Its grid in view: the next header pinned would fold it.
            collection.scrollToVisible(collection.bounds)
            model.toggleTeam(lead)
            await ui.settle(0.4)
            guard let last = await openCard(ui) else { return fail("the open card at the grid's end\(name)") }
            last.scrollToVisible(last.bounds)
            ui.window.layoutIfNeeded()
            // Read again by the check as it waits: the card, the grid's bottom and the point past it.
            func lastFrame() -> NSRect { last.convert(last.bounds, to: nil) }
            func bottom() -> CGFloat { collection.convert(collection.bounds, to: nil).minY }
            func past() -> NSPoint { NSPoint(x: lastFrame().midX, y: (lastFrame().minY + bottom()) / 2) }
            // Its part past the grid: Sessions' pinned header draws over its top, as over every card (§4).
            func over() -> [String] { drawnOver(last, in: NSRect(x: lastFrame().minX, y: lastFrame().minY, width: lastFrame().width, height: bottom() - lastFrame().minY)) }
            await check("at the grid's end, the open card floats over the next section and takes its clicks\(name)",
                        lastFrame().minY < bottom() - Space.lg && ui.anchorFrame("page-section:\(next.rawValue)")?.contains(past()) == true && ui.hitView(past()) === last
                            && over().isEmpty,
                        "card bottom \(Int(lastFrame().minY)), grid bottom \(Int(bottom())), \(next.rawValue) \(ui.anchorFrame("page-section:\(next.rawValue)") ?? .zero), drawn over it: \(over().prefix(4))")
            model.toggleTeam(lead)
        }
        model.settings.sectionOrder = PageSection.allCases
    }

    /// A team row's ladder (T-1228): its name never cuts, a step smaller than a card's; its chips narrow before the
    /// card's own do, the role chip to its initial before the model chip goes; its capsule never shows a word, only its
    /// glyph and, while there's room, its time, the whole state kept in its tooltip. Hosted directly at an exact
    /// width (as a drag's row image is, `SessionCard.draggedRow`): the real window can't go narrower than a card's
    /// own minimum, far wider than the ladder's tighter rungs.
    static func teamRowLadder(_ model: AppModel, _ ui: Driver, _ lead: String) async {
        guard let found = model.team(of: lead).first(where: { model.session($0.session.id)?.modelLine != nil }),
              let role = model.role(named: found.session.role) else {
            return fail("a team row with a role and a model chip")
        }
        let member = TeamMember(session: found.session, depth: found.depth, role: role)
        let now = model.now

        func anchors(width: CGFloat) async -> (name: NSRect?, role: NSRect?, place: NSRect?, model: NSRect?, state: NSRect?) {
            let host = NSHostingView(rootView: TeamRow(member: member, now: now, selected: false, dropTarget: false).frame(width: width))
            host.frame = NSRect(x: 0, y: 0, width: width, height: Metric.teamRow)
            let window = TestWindow(host.frame.size, style: .borderless)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
            func frame(_ name: String) -> NSRect? {
                guard let view = UITest.anchors["team-row-\(name):\(member.id)", default: []].compactMap(\.view).last(where: { $0.window != nil }) else { return nil }
                return view.convert(view.bounds, to: nil)
            }
            let found = (frame("name"), frame("role"), frame("place"), frame("model"), frame("state"))
            window.contentView = nil
            return found
        }

        // Wide: name, role (whole), place and model chip all show; the capsule already holds no word, only the
        // glyph and time (T-1228).
        let wide = await anchors(width: 648)
        let roleWidth = wide.role.map(\.width) ?? 0
        let timed = SessionStatePill.words(member.session, now: now, wordless: true)
        await check("wide, a team row shows its name, role, place and model chip, its capsule only its time, no word",
                    wide.name != nil && wide.role != nil && wide.place != nil && wide.model != nil && roleWidth > 0
                    && timed == Elapsed.short(from: member.session.stateSince, to: now), "\(wide), capsule “\(timed ?? "nil")”")

        // Narrow: the role chip shrinks to its initial before the model chip goes, never the name.
        let narrow = await anchors(width: 440)
        await check("narrow, the name stays whole and the role chip shrinks to its initial before the model chip goes",
                    narrow.name?.width == wide.name?.width && narrow.role.map(\.width).map { $0 < roleWidth } == true && narrow.model != nil,
                    "name \(String(describing: narrow.name?.width)) of \(String(describing: wide.name?.width)), role \(String(describing: narrow.role?.width)) of \(roleWidth), model \(narrow.model != nil)")

        // Model + tokens outlast the place: at some width the model chip shows with the place gone.
        var kept = false
        for width in stride(from: CGFloat(440), through: 220, by: -8) {
            let row = await anchors(width: width)
            if row.place == nil, row.model != nil { kept = true; break }
            if row.model == nil { break }
        }
        await check("a team row keeps Model + tokens after its place has gone", kept)

        // Narrowest: past every chip, the name still whole; even the time goes, the glyph alone, its tooltip still
        // saying the whole state.
        let narrowest = await anchors(width: 220)
        let help = SessionStatePill.help(member.session, now: now)
        await check("narrowest, a team row's capsule is the glyph alone, and its tooltip still says the whole state",
                    narrowest.name?.width == wide.name?.width && narrowest.role == nil && narrowest.place == nil && narrowest.model == nil
                    && narrowest.state != nil && help.contains(member.session.stateWords),
                    "role \(String(describing: narrowest.role)), place \(String(describing: narrowest.place)), model \(String(describing: narrowest.model)), tooltip “\(help.prefix(40))”")
    }

    /// With the sections below folded, the page makes room past its end for the open card: its last row scrolls into view.
    static func openCardFits(_ model: AppModel, _ ui: Driver, _ lead: String) async {
        model.settings.folded = Set(PageSection.allCases.drop { $0 != .sessions }.dropFirst())
        _ = model.placeSession(lead, at: SessionPlace(parent: nil))
        // A big team, last on the grid: its card reaches past the page's end, and past the window's.
        for index in 0..<12 {
            model.put(SessionItem(id: String(format: "7ea70000-0000-4000-8000-%012d", index), customName: "Team row \(index + 1)",
                                  live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: NSTemporaryDirectory(), repo: "team", branch: "row-\(index + 1)",
                                  started: .now, tty: "/dev/ttys2\(index + 10)", order: Double(index + 10), parent: lead))
        }
        model.openTeam = lead
        guard let open = await openCard(ui), let last = model.team(of: lead).last?.session.id, let row = open.rowFrame(last),
              let scroll = open.enclosingScrollView, let document = scroll.documentView else { return fail("the open card in the page") }
        await ui.until { document.bounds.contains(open.convert(row, to: document)) }
        open.scrollToVisible(row)
        ui.window.layoutIfNeeded()
        let inDocument = open.convert(row, to: document), shown = open.convert(row, to: scroll.contentView)
        await check("with the sections below folded, the page makes room for the open card, and its last row scrolls into view",
                    document.bounds.contains(inDocument) && scroll.contentView.bounds.contains(shown),
                    "row \(Int(inDocument.minY))–\(Int(inDocument.maxY)) in a page of \(Int(document.bounds.height))")
        let opened = document.bounds.height
        model.openTeam = nil
        await check("folded, the room goes: the page ends where its content does", ui.find(TeamCardView.self)?.window == nil && document.bounds.height < opened,
                    "\(Int(document.bounds.height)) after \(Int(opened))")
        model.settings.folded = []
    }

    // MARK: Keys

    static func teamKeys(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator, _ lead: String) async {
        let team = model.team(of: lead).map(\.session.id)
        grid.select(lead)
        grid.takeKeys()
        await ui.key(.down, .command)
        await check("⌘↓ shows the selected team's sessions", model.openTeam == lead)
        var walked: [String] = []
        for _ in team {
            await ui.key(.down)
            walked.append(model.selectedSession ?? "-")
        }
        await check("↓ walks the open team's rows", walked == team, "\(walked.map { $0.prefix(8) })")
        let index = grid.ids.firstIndex(of: lead) ?? 0
        let below = grid.ids.indices.contains(index + grid.columns) ? grid.ids[index + grid.columns] : team.last
        await ui.key(.down)
        await check("↓ on its last row goes to the card below, and the team folds", model.selectedSession == below && model.openTeam == (below == team.last ? lead : nil),
                    "\(model.selectedSession ?? "-"), open \(model.openTeam ?? "none")")
        grid.select(lead)
        await ui.key(.down, .command)
        await ui.key(.down)
        await ui.key(" ")
        await check("Space opens the selected row's session", model.modal == .session(team[0]), "\(String(describing: model.modal))")
        await ui.closeModal()
        grid.takeKeys()
        let logged = model.ghosttyLog.count
        await ui.key(.return)
        await check("Return focuses it in Ghostty", model.ghosttyLog.count == logged + 1 && model.ghosttyLog.last == "focus \(model.session(team[0])?.tty ?? "-")",
                    "\(model.ghosttyLog.suffix(1))")
        await ui.key(.up, .command)
        await check("⌘↑ hides them, and its top card takes the selection", model.openTeam == nil && model.selectedSession == lead)
        await ui.key(.down, .command)
        await ui.key(.down)
        await ui.key(.escape)
        await check("Escape folds it too", model.openTeam == nil && model.selectedSession == lead)
        await ui.key(.right)
        await check("→ walks to the next card", model.selectedSession == grid.ids[min(index + 1, grid.ids.count - 1)], model.selectedSession ?? "-")
    }

    // MARK: Drops

    /// A card dropped on a team's card: Move Under puts it in that team, its team open. The drop menu and the edges are
    /// dropMenus', gridLines' and filteredGridDrag's.
    static func teamDrops(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator, _ lead: String) async {
        let roots = grid.ids
        guard let index = roots.firstIndex(of: lead), let leadCard = card(lead, collection, grid),
              let loose = roots.first(where: { $0 != lead && model.session($0)?.isRunning == true && model.team(of: $0).isEmpty }) else {
            return fail("a team and a session to drop")
        }
        let picked = DropMenu.pick
        DropMenu.pick = { menu, _ in menu.items.first { $0.title.hasPrefix("Move Under") } }
        defer { DropMenu.pick = picked }
        let onto = FakeDrag(session: loose, source: collection, at: center(leadCard.bounds, in: leadCard))
        _ = validate(grid, collection, onto, item: index, operation: .on)
        await endUndoGroup(model)
        ui.dropOnGrid(onto, at: index)
        grid.dragEnded()
        await check("Move Under puts it in that team, selected, its team open", model.session(loose)?.parent == lead && model.selectedSession == loose
                    && !grid.ids.contains(loose) && model.openTeam == lead, "\(model.openTeam ?? "none")")
        await endUndoGroup(model)
        await ui.undo()
        await ui.until { model.session(loose)?.parent == nil && grid.ids == roots }
    }
}
