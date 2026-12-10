import AppKit
import HQKit
@testable import HQCore

/// A window's line of labels (DESIGN.md §8): the project chip, the tags and their + are one height on one middle, and the
/// field the + or New Project… opens takes its place without moving the line, in a task's, a file's and an artifact's window,
/// in Slate at 100% and Synthwave at 115%.
extension UITest {
    static func tagLine(_ model: AppModel, _ ui: Driver) async {
        let look = Look.shared, theme = look.theme, zoom = model.settings.zoom
        defer { look.theme = theme; model.settings.zoom = zoom }
        guard let task = model.addTask(status: .todo, title: "Tag line"), let note = model.addFile(title: "Tag line note"),
              let artifact = model.artifacts.first?.id else { return fail("a task, a file and an artifact") }
        model.setProject(task.id, "Registry")
        let file = ModalRoute.file(note.id), item = ModalRoute.artifact(artifact)
        for route in [file, item] {
            model.setProject(of: route, "Registry")
        }
        await endUndoGroup(model)

        func sheetFrame(_ name: String) -> NSRect? {
            guard let sheet = ui.window.attachedSheet,
                  let view = UITest.anchors[name, default: []].compactMap(\.view).last(where: { $0.window === sheet }) else { return nil }
            sheet.layoutIfNeeded()
            return view.convert(view.bounds, to: nil)
        }
        func projectFrame() -> NSRect? {
            UITest.anchors.keys.filter { $0.hasPrefix("project-picker:") }.lazy.compactMap { sheetFrame($0) }.first
        }
        func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 0.5 }
        // The artifact's labels end its line: a wider field pushes them left, never up or down.
        func same(_ a: NSRect, _ b: NSRect, sideways: Bool) -> Bool { (!sideways || close(a.minX, b.minX) && close(a.width, b.width)) && close(a.minY, b.minY) && close(a.height, b.height) }
        func say(_ rect: NSRect?) -> String { rect.map { String(format: "y %.1f h %.1f x %.1f", $0.minY, $0.height, $0.minX) } ?? "none" }

        // Slate at 100%, Synthwave at the user's zoom: each face and zoom once.
        for (each, factor) in [(Look.Theme.slate, 1.0), (.synthwave, 1.15)] {
            look.theme = each
            model.settings.zoom = factor
            await ui.settle(0.3)
            let at = "\(each.title) \(Int((factor * 100).rounded()))%"
            var off: [String] = []
            for (kind, route) in [("task", ModalRoute.task(task.id)), ("file", file), ("artifact", item)] {
                let label = "\(at) \(kind)"
                await ui.open(route)
                let sideways = kind != "artifact"
                func tag(_ tags: [String]) { if case .task(let id) = route { model.setTags(id, tags) } else { model.setTags(of: route, tags) } }
                // No tag: the + alone, on the project chip's middle.
                if let project = projectFrame(), let plus = sheetFrame("tag-adder") {
                    if !close(plus.height, project.height) || !close(plus.midY, project.midY) { off.append("\(label) without tags: project \(say(project)), + \(say(plus))") }
                } else {
                    off.append("\(label) without tags: project \(say(projectFrame())), + \(say(sheetFrame("tag-adder")))")
                }
                tag(["perf"])
                await ui.settle(0.3)
                guard let project = projectFrame(), let chip = sheetFrame("tag-chip:perf"), let plus = sheetFrame("tag-adder") else {
                    off.append("\(label): project \(say(projectFrame())), chip \(say(sheetFrame("tag-chip:perf"))), + \(say(sheetFrame("tag-adder")))")
                    await ui.closeModal()
                    tag([])
                    continue
                }
                if !close(plus.height, chip.height) || !close(plus.midY, chip.midY) || !close(project.midY, chip.midY) {
                    off.append("\(label) at rest: project \(say(project)), chip \(say(chip)), + \(say(plus))")
                }
                await ui.click(ui.anchor("tag-adder"), inSheet: true)
                await ui.until(2) { ui.sheetIsTyping && sheetFrame("tag-adder-field") != nil }
                let field = sheetFrame("tag-adder-field")
                if let field, !close(field.height, chip.height) || !close(field.midY, chip.midY) || sideways && !close(field.minX, plus.minX) {
                    off.append("\(label) tag field: \(say(field)), + was \(say(plus))")
                }
                if field == nil { off.append("\(label): no tag field") }
                if let now = projectFrame(), let chipNow = sheetFrame("tag-chip:perf"), !same(now, project, sideways: sideways) || !same(chipNow, chip, sideways: sideways) {
                    off.append("\(label) moved on click: project \(say(project)) → \(say(now)), chip \(say(chip)) → \(say(chipNow))")
                }
                await ui.key(.escape)
                await ui.until(2) { sheetFrame("tag-adder") != nil }

                // New Project…, as its menu item does: a test copy can't open a SwiftUI menu without tracking it.
                if let picker = UITest.anchors.keys.first(where: { $0.hasPrefix("project-picker:") && sheetFrame($0) != nil }),
                   let id = UUID(uuidString: String(picker.dropFirst("project-picker:".count))) {
                    model.namingProject = id
                    await ui.until(2) { ui.sheetIsTyping && sheetFrame("project-field") != nil }
                    if let named = sheetFrame("project-field") {
                        if !close(named.height, chip.height) || !close(named.midY, chip.midY) || sideways && !close(named.minX, project.minX) {
                            off.append("\(label) project field: \(say(named)), chip was \(say(project))")
                        }
                        if let chipNow = sheetFrame("tag-chip:perf"), !close(chipNow.minY, chip.minY) || !close(chipNow.height, chip.height) {
                            off.append("\(label) tags moved while naming a project: \(say(chip)) → \(say(chipNow))")
                        }
                    } else {
                        off.append("\(label): no project field")
                    }
                    await ui.key(.escape)
                    await ui.until(2) { model.namingProject == nil }
                }
                await ui.closeModal()
                tag([])
            }
            await check("in \(at), a task's, a file's and an artifact's project chip, tags and + share one height and middle, and their fields open in place",
                        off.isEmpty, off.joined(separator: "; "))
        }
    }
}
