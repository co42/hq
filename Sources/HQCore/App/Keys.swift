import AppKit

extension AppDelegate {
    /// The keys HQ takes before the views and the menu bar see them: nil for one it took.
    func handleKey(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        // ⌃⌘A is Task › Archive or Unarchive, never Go › Archive (⇧⌘A), which AppKit falls to while the item is off.
        // The outline's rows and titles take it themselves.
        if flags == [.command, .control], key == "a" {
            if model.outlineKeyboard != .none, model.modal == nil { return event }
            model.archiveFromKeys()
            return nil
        }
        // A web page's find bar: ⌘G and ⇧⌘G, whatever state the menus were built in; Escape closes it, never the sheet,
        // the page or its field having the keyboard (T-876).
        if let find = model.pageFind, find.shown, let sheet = find.window,
           event.window === sheet || event.window === sheet.sheetParent {
            if key == "g", flags == .command || flags == [.command, .shift] {
                if flags.contains(.shift) { find.previous() } else { find.next() }
                return nil
            }
            if event.keyCode == KeyCode.escape, flags.isEmpty {
                find.close()
                return nil
            }
        }
        // A role's name or line, a session's name, an inline field's (a new project, a tag, a blocked reason): Escape drops the
        // edit before its field ends editing, which would keep it (T-535, T-912).
        if event.keyCode == KeyCode.escape, flags.isEmpty {
            if model.escapeDrops != nil {
                model.escapeDrops = nil
                return nil
            }
            if model.modal == .roles, let edit = model.roleEdit, edit.field != .text {
                model.escapeRoleEdit()
                return nil
            }
            if let id = model.renamingSession, model.modal == .session(id) {
                model.renamingSession = nil
                return nil
            }
        }
        // In a sheet, the AppKit view that ends its own edit on Escape takes it before SwiftUI's shortcuts, the header's Close (T-889).
        if event.keyCode == KeyCode.escape, flags.isEmpty, let window = event.window, let sheet = window.attachedSheet ?? (window.sheetParent != nil ? window : nil),
           let responder = sheet.firstResponder, ModalHost.takesEscape(responder) {
            responder.keyDown(with: event)
            return nil
        }
        // A question HQ holds, in its session's window: its keys, as the terminal's dialog takes them (T-976).
        if let keys = model.answerKeys, keys.takes(event, modal: model.modal) { return nil }
        guard flags == .command else { return event }
        // ⌘B, ⌘I and ⌘K mark a markdown editor's selection before the menus and the views see them (T-513).
        if let editor = model.keyboardEditor(), editor.format(key) { return nil }
        // An expanded diagram's zoom, whatever state the menus were built in (T-490).
        if model.diagramShown {
            let zoom = model.diagramZoom
            switch key {
            case "+", "=": zoom.step(1); return nil
            case "-": zoom.step(-1); return nil
            case "9": zoom.fit(); return nil
            default: break
            }
        }
        switch key {
        case "p": toggleQuickOpen()
        case "=": model.zoom(by: 1)
        default: return event
        }
        return nil
    }

    /// A background copy has no key window, so AppKit would offer a key to the menu bar before the window's views, whose
    /// items keep keys SwiftUI hasn't taken off yet: the views first, as in an active app (T-866).
    static func viewsFirst(_ event: NSEvent) -> NSEvent? {
        guard NSApp.keyWindow == nil, let window = event.window else { return event }
        return (window.attachedSheet ?? window).performKeyEquivalent(with: event) ? nil : event
    }
}
