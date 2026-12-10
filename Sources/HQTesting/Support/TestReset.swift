import AppKit
@testable import HQCore

/// The page's state back to its defaults, for each UI group (`UITest.scenario`) and each snapshot page (`Snapshot.reset`), before its seed.
@MainActor
enum TestReset {
    /// The hook processes test runs started (`SelfTest.Waiter`), still running or not.
    nonisolated(unsafe) static var hooks: [Process] = []

    /// No sheet, editor, search, selection, filter, held prompt or waiting hook; the seed itself is the caller's.
    static func page(_ model: AppModel, _ window: NSWindow?) {
        for window in [window?.attachedSheet, window].compactMap(\.self) {
            (window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        }
        window?.makeFirstResponder(nil)
        AppDelegate.shared?.quickOpenPanel.dismiss()
        NSApp.windows.filter { $0 !== window && $0.isVisible && $0.className.contains("Popover") }.forEach { $0.close() }
        NSApp.windows.filter { $0.isVisible && Store.floats($0) }.forEach { $0.orderOut(nil) }
        model.closeModal()
        model.editingDescription = nil
        model.editingFile = nil
        model.namingProject = nil
        model.reasonFocus = nil
        // Roles opens on the role picked last.
        model.selectedRole = nil
        model.sectionFocus = nil
        model.scrollTarget = nil
        // An editor closed above asks the outline to select its row and scroll to it: the reset drops that too (T-1043).
        model.outlineFocus = nil
        model.showSetup = false
        model.showBlockControls = false
        model.search = ""
        model.taskSearch = ""
        model.filesSearch = ""
        // A modal's search and an edit in progress stay in the model after the modal closes.
        model.closedQuery = ""
        model.archiveQuery = ""
        model.quickOpenQuery = ""
        model.renamingSession = nil
        model.roleEdit = nil
        model.reminderEditing = nil
        model.escapeDrops = nil
        model.reopenOffer = nil
        model.problem = nil
        model.settings.zoom = 1
        if Look.shared.theme != .slate { Look.shared.theme = .slate }
        if Look.shared.texture != .scanlines { Look.shared.texture = .scanlines }
        if Look.shared.appearance != .system { Look.shared.appearance = .system }
        model.settings.showBacklog = false
        model.settings.showDone = false
        model.settings.wideNotes = false
        model.settings.projectFilter = .all
        model.projectsOpen = false
        model.archiveShown = nil
        model.archiveSelection = nil
        model.settings.folded = []
        model.settings.fold = [:]
        model.settings.storyFilter = []
        model.settings.sectionOrder = PageSection.allCases
        model.settings.pinnedOnly = false
        model.expandedCards = []
        model.openStacks = []
        model.settings.prFilter = .active
        model.shownDescriptions = []
        model.selectSection(nil)
        model.selectedTasks = []
        model.selectedSession = nil
        model.selectedItem = nil
        model.focusedTask = nil
        model.openTeam = nil
        model.parkedItems = [:]
        model.parkedTasks = ([], nil)
        model.remindersShown = false
        model.reminderShown = nil
        // A held prompt lets its hook go; a hook still running after that is stopped.
        for prompt in model.prompts { model.dropPrompt(prompt.id, why: "test reset") }
        model.answerNotes = [:]
        model.unheld = [:]
        for hook in hooks where hook.isRunning { hook.terminate() }
        hooks = []
        AppLog.expected = []
        TestRun.keyWindow = false
        RecordedWorld.clipboard(nil)
        model.undoManager?.removeAllActions()
        if let scroll = pageScroll(window) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// The page's scroll view: the one with the tallest content.
    static func pageScroll(_ window: NSWindow?) -> NSScrollView? {
        func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
        return window?.contentView.flatMap { all($0).max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) } }
    }

    /// How far the page is scrolled down from its top.
    static func scrolled(_ window: NSWindow?) -> CGFloat {
        pageScroll(window).map { $0.contentView.bounds.minY + $0.contentView.contentInsets.top } ?? 0
    }

    /// What the reset didn't clear: each names a field or window off its default.
    static func leaks(_ model: AppModel, _ window: NSWindow?) -> [String] {
        var left: [String] = []
        if let window, window.attachedSheet != nil { left.append("a sheet") }
        if NSApp.windows.contains(where: { $0 !== window && $0.isVisible && $0.className.contains("Popover") }) { left.append("a popover") }
        if let list = NSApp.windows.first(where: { $0.isVisible && Store.floats($0) }) { left.append("\(type(of: list)) open") }
        if DragItem.open > 0 { left.append("\(DragItem.open) drag sessions never ended, which take the keys") }
        if model.modal != nil { left.append("modal") }
        if !model.prompts.isEmpty { left.append("\(model.prompts.count) held prompts") }
        if !model.answerNotes.isEmpty { left.append("answerNotes") }
        if hooks.contains(where: \.isRunning) { left.append("a running hook") }
        if !AppLog.expected.isEmpty { left.append("AppLog.expected \(AppLog.expected)") }
        if TestRun.keyWindow { left.append("TestRun.keyWindow") }
        if model.outlineFocus != nil { left.append("outlineFocus") }
        if !model.settings.folded.isEmpty { left.append("folded \(PageSection.allCases.filter(model.settings.folded.contains).map(\.rawValue).joined(separator: ", "))") }
        if case let down = scrolled(window), down > 0.5 { left.append("the page scrolled \(Int(down)) pt down") }
        if model.settings.projectFilter != .all { left.append("projectFilter") }
        if model.projectsOpen { left.append("projectsOpen") }
        if model.settings.wideNotes { left.append("wideNotes") }
        if model.archiveShown != nil { left.append("archiveShown") }
        if model.showBlockControls { left.append("showBlockControls") }
        if !model.search.isEmpty || !model.taskSearch.isEmpty || !model.filesSearch.isEmpty { left.append("a search") }
        if model.renamingSession != nil || model.roleEdit != nil || model.reminderEditing != nil || model.editingDescription != nil
            || model.editingFile != nil || model.namingProject != nil || model.reasonFocus != nil { left.append("an edit") }
        if let role = model.selectedRole { left.append("role \(role) picked") }
        if let section = model.sectionFocus { left.append("\(section.rawValue) focused") }
        if !model.selectedTasks.isEmpty || model.selectedItem != nil { left.append("a selection") }
        if let session = model.selectedSession { left.append("session \(session.prefix(8)) selected") }
        if let team = model.openTeam { left.append("team \(team.prefix(8)) open") }
        if let window, let view = otherLook(in: window) { left.append("\(String(describing: type(of: view)).prefix(40)) drawn in another look than its window") }
        return left
    }

    /// A view SwiftUI or a check gave a look of its own that its window no longer has.
    static func otherLook(in window: NSWindow) -> NSView? {
        let looks: [NSAppearance.Name] = [.aqua, .darkAqua]
        let look = window.effectiveAppearance.bestMatch(from: looks)
        func find(_ view: NSView) -> NSView? {
            if let own = view.appearance, own.bestMatch(from: looks) != look { return view }
            return view.subviews.lazy.compactMap(find).first
        }
        return window.contentView.flatMap(find)
    }
}
