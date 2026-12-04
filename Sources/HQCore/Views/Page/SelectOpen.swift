import SwiftUI

/// A click selects, a double-click opens: every item in the app but text, which a double-click edits.
private struct SelectOpen: ViewModifier {
    let key: String
    /// The page section the item is in: a click there gives it the page's selection, and the keyboard.
    let section: PageSection?
    let open: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.inModal) private var inModal

    func body(content: Content) -> some View {
        content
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

/// The selection on a row or a line in a window: `RowHighlight`, gray while its page section doesn't have the keyboard.
private struct SelectedHighlight: ViewModifier {
    let key: String
    let hovering: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.inModal) private var inModal
    @Environment(\.isFocused) private var sectionFocused

    func body(content: Content) -> some View {
        let selected = (inModal ? model.modalSelection : model.selectedItem) == key
        content.rowHighlight(selected: selected, hovering: hovering, active: inModal || sectionFocused)
    }
}

/// A row on the page: its hover and selection, a click selects and a double-click opens, its drag, menu and tooltip.
struct PageRow<Content: View, Menu: View>: View {
    let route: ModalRoute
    let section: PageSection
    let height: CGFloat
    let help: String
    let anchor: String
    @ViewBuilder let menu: () -> Menu
    /// The row's content, told whether the pointer is over it.
    @ViewBuilder let content: (Bool) -> Content
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        content(hovering)
            .padding(.horizontal, Space.sm)
            .frame(height: height)
            .selectOpen(route, in: section, hovering: hovering)
            .onDrag { DragItem.provider(route, line: model.line(of: route)) }
            .onHover { hovering = $0 }
            .animation(Motion.hover, value: hovering)
            .help(help)
            .contextMenu { menu() }
            .menuPicks()
            .uiTestAnchor(anchor)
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

    /// Click selects, double-click opens, with no highlight: an item that shows its selection itself.
    func selectsAndOpens(_ key: String, in section: PageSection? = nil, open: @escaping () -> Void) -> some View {
        modifier(SelectOpen(key: key, section: section, open: open))
    }

    /// Click selects, double-click opens the item (pushed over the window in one), its selection and hover as `RowHighlight`.
    /// On the page, the item's section takes the selection.
    func selectOpen(_ route: ModalRoute, in section: PageSection? = nil, push: Bool = false, hovering: Bool = false) -> some View {
        modifier(SelectedHighlight(key: route.selectionKey, hovering: hovering))
            .modifier(SelectOpenRoute(route: route, section: section, push: push))
    }
}

private struct SelectOpenRoute: ViewModifier {
    let route: ModalRoute
    let section: PageSection?
    let push: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.selectsAndOpens(route.selectionKey, in: section) { model.open(route, push: push) }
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
