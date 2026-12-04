import SwiftUI

/// A click selects, a double-click opens: every item in the app but text, which a double-click edits.
struct SelectOpen: ViewModifier {
    let key: String
    /// The page section the item is in: a click there gives it the page's selection, and the keyboard.
    let section: PageSection?
    let open: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.inModal) private var inModal

    func body(content: Content) -> some View {
        let selected = (inModal ? model.modalSelection : model.selectedItem) == key
        content
            .background(selected ? Ink.rowSelection.color : Color.clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
            .opensOnDoubleClick {
                select()
                open()
            }
            .simultaneousGesture(TapGesture().onEnded { select() })
    }

    private func select() {
        model.select(key, in: section, inModal: inModal)
    }
}

extension View {
    /// A double-click on the item opens it; a click on a control inside it is the control's alone, never half of one (T-572).
    func opensOnDoubleClick(_ open: @escaping () -> Void) -> some View {
        // A single tap, which a control inside wins, on AppKit's second click.
        onTapGesture { // lint: ok the double-click itself
            if NSApp.currentEvent?.clickCount == 2 { open() }
        }
    }

    /// Click selects, double-click opens. On the page, the item's section takes the selection.
    func selectOpen(_ key: String, in section: PageSection? = nil, open: @escaping () -> Void) -> some View {
        modifier(SelectOpen(key: key, section: section, open: open))
    }
}

extension ModalRoute {
    static let chipPrefix = "chip:"

    /// A link chip under a task's row: its own key, so the same file's row in Files and Artifacts stays unselected.
    func chipKey(task: Int) -> String { "\(Self.chipPrefix)T-\(task):\(selectionKey)" }

    /// The item a key names, `selectionKey`'s inverse, a chip's under a task too: a selection, a drag or a notice's link.
    init?(key: String) {
        var key = Substring(key)
        if key.hasPrefix(Self.chipPrefix), let task = key.dropFirst(Self.chipPrefix.count).firstIndex(of: ":") {
            key = key[key.index(after: task)...]
        }
        guard let colon = key.firstIndex(of: ":") else { return nil }
        let value = String(key[key.index(after: colon)...])
        switch key[..<colon] {
        case "task": guard let id = Int(value) else { return nil }; self = .task(id)
        case "session": self = .session(value)
        case "file": self = .file(value)
        case "artifact": guard let url = URL(string: value) else { return nil }; self = .artifact(url)
        case "github": self = .github(value)
        case "web": self = .web(value)
        case "slack": self = .slack(value)
        default: return nil
        }
    }

    /// The route as a selection key.
    var selectionKey: String {
        switch self {
        case .task(let id): "task:\(id)"
        case .session(let id): "session:\(id)"
        case .file(let id): "file:\(id)"
        case .artifact(let url): "artifact:\(url.absoluteString)"
        case .github(let url): "github:\(url)"
        case .web(let url): "web:\(url)"
        case .slack(let url): "slack:\(url)"
        case .newTask(let status): "newTask:\(status.rawValue)"
        case .newReminder: "newReminder"
        case .newFile: "newFile"
        case .importArtifact: "importArtifact"
        case .start: "start"
        case .closedSessions: "closed"
        case .roles: "roles"
        case .archive: "archive"
        case .archivedTask(let id): "archived:\(id)"
        case .block(let block): "block:\(block.id.uuidString)"
        }
    }
}
