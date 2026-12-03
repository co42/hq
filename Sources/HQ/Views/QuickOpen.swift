import AppKit
import HQKit
import SwiftUI

/// One result in Quick Open.
struct QuickOpenResult: Identifiable, Hashable {
    enum Kind: Int, CaseIterable {
        case sessions, tasks, pullRequests, files, artifacts, closed, archive

        var title: String {
            switch self {
            case .sessions: "Sessions"
            case .tasks: "Tasks"
            case .pullRequests: "Pull Requests and Issues"
            case .files: "Files"
            case .artifacts: "Artifacts"
            case .closed: "Closed Sessions"
            case .archive: "Archive"
            }
        }
    }

    var route: ModalRoute
    var kind: Kind
    var title: String
    var detail: String?
    var offsets: [Int] = []
    var score = 0
    /// The Archive's row: what its search starts with.
    var query = ""

    var id: ModalRoute { route }
}

/// Quick Open's rows in order, under their headers: the top hit, then each kind's, then the Archive's.
struct QuickOpenList {
    struct Heading: Hashable {
        /// Nil for the top hit.
        var kind: QuickOpenResult.Kind?
        /// How many more of the kind Show All adds.
        var more = 0

        var title: String { kind?.title ?? "Top Hit" }
    }

    var results: [QuickOpenResult] = []
    /// The heading above each result that starts a group, by its place in `results`.
    var headings: [Int: Heading] = [:]
}

/// Builds and acts on Quick Open's results.
enum QuickOpen {
    static let perKind = 3

    static func results(_ model: AppModel, query: String, expanded: QuickOpenResult.Kind? = nil) -> [QuickOpenResult] {
        list(model, query: query, expanded: expanded).results
    }

    /// Typed: the top hit, then each kind's three best, whole words before scattered letters, the kind with the best first;
    /// then the Archive's row (2026-12-02, T-966). Empty: the page's sessions, the doing tasks and the latest items, three each.
    static func list(_ model: AppModel, query: String, expanded: QuickOpenResult.Kind? = nil) -> QuickOpenList {
        var all: [QuickOpenResult] = []
        func add(_ route: ModalRoute, _ kind: QuickOpenResult.Kind, _ title: String, match: String? = nil) {
            if query.isEmpty {
                all.append(QuickOpenResult(route: route, kind: kind, title: title))
            } else if let found = Fuzzy.match(query, in: match ?? title) {
                // Offsets index the matched text; keep only those inside the title.
                let shift = (match ?? title).count - title.count
                let offsets = found.offsets.map { $0 - shift }.filter { $0 >= 0 }
                all.append(QuickOpenResult(route: route, kind: kind, title: title, offsets: offsets, score: found.rank))
            }
        }
        // Only what the Projects filter shows (DESIGN.md §3, T-863, Co).
        let lookup = model.projectLookup, filter = model.projectFilter
        let shows = { (key: String) in !filter.isFiltering || filter.shows(key) }
        let tree = model.sessionTree
        // Typed, a session that ended and left the page is a closed one, Resume on ⌘Return (T-966).
        let isClosed = { (session: SessionItem) in session.closedAt != nil && !tree.isShown(session.id) }
        // The closed ones that closed last first, among those that match alike.
        let sessions = query.isEmpty ? model.gridSessions
            : model.sessions.filter { !isClosed($0) } + model.sessions.filter(isClosed).sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
        for session in sessions where shows(lookup.session(session)) {
            add(.session(session.id), isClosed(session) ? .closed : .sessions, session.name)
        }
        let tasks = query.isEmpty ? model.tasks.filter { $0.status == .doing } : model.tasks
        for task in tasks where shows(lookup.task(task.id)) {
            add(.task(task.id), .tasks, task.title, match: "\(task.key) \(task.title)")
        }
        for item in model.github?.items ?? [] where shows(lookup.pullRequest(item)) {
            add(.github(item.url), .pullRequests, item.title, match: "\(item.reference) \(item.title)")
        }
        for file in model.files.sorted(by: { $0.modified > $1.modified }) where shows(lookup.file(file)) {
            add(.file(file.id), .files, file.title)
        }
        for artifact in model.artifacts.sorted(by: { $0.published > $1.published }) where shows(lookup.artifact(artifact)) {
            add(.artifact(artifact.id), .artifacts, artifact.title)
        }
        let kinds = QuickOpenResult.Kind.allCases.filter { $0 != .archive }
        let arranged = QuickRank.arrange(all, kinds: kinds, kind: \.kind, rank: \.score, perKind: perKind, topHit: !query.isEmpty,
                                         expanded: expanded)
        var list = QuickOpenList()
        func append(_ results: [QuickOpenResult], under heading: QuickOpenList.Heading) {
            guard !results.isEmpty else { return }
            list.headings[list.results.count] = heading
            list.results += results.map { detailed($0, model: model) }
        }
        if let top = arranged.top { append([top], under: .init(kind: nil)) }
        for group in arranged.groups { append(group.items, under: .init(kind: group.kind, more: group.more)) }
        // Typed, the last row searches the Archive (T-471), as Things' Quick Find goes on into its Logbook.
        if !query.isEmpty {
            append([QuickOpenResult(route: .archive, kind: .archive, title: "Search the Archive for “\(query)”", detail: nil, score: .min,
                                    query: query)], under: .init(kind: .archive))
        }
        return list
    }

    /// A shown result's detail, made only for the rows that show.
    private static func detailed(_ result: QuickOpenResult, model: AppModel) -> QuickOpenResult {
        var result = result
        switch result.route {
        case .session(let id):
            guard let session = model.session(id) else { break }
            if result.kind == .closed, let closed = session.closedAt {
                result.detail = "Closed " + closed.formatted(.relative(presentation: .named))
            } else {
                result.detail = session.waitsOnUser ? "Needs you" : session.repo
            }
        case .task(let id): result.detail = model.task(id)?.key
        case .github(let url): result.detail = model.githubItem(url)?.reference
        case .file(let id): result.detail = model.file(id)?.modified.formatted(date: .abbreviated, time: .omitted)
        default: break
        }
        return result
    }

    /// ⌘Return: the item's outside action.
    static func actionTitle(_ result: QuickOpenResult, model: AppModel) -> String {
        switch result.route {
        case .session(let id): model.session(id)?.isRunning == false ? "Resume" : "Focus"
        case .task, .file: "Open in Obsidian"
        case .artifact: "Open in Browser"
        case .github: "Open on GitHub"
        default: "Open"
        }
    }

    /// Return: the item's modal.
    static func open(_ result: QuickOpenResult, model: AppModel) {
        if result.route == .archive { return model.openArchive(query: result.query) }
        model.open(result.route)
    }

    /// ⌘Return: Ghostty, Obsidian, the browser or GitHub.
    static func openOutside(_ result: QuickOpenResult, model: AppModel) {
        model.openOutside(result.route)
    }
}

/// Quick Open's floating glass panel, centered on HQ's window.
final class QuickOpenPanel: NSPanel {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init(contentRect: NSRect(origin: .zero, size: CGSize(width: Metric.quickOpenWidth, height: Metric.quickOpenHeight)),
                   styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        hidesOnDeactivate = true
        isReleasedWhenClosed = false
        let host = NSHostingView(rootView: QuickOpenView { [weak self] in self?.dismiss() } // lint: ok a panel.s content, set once
            .environment(model)
            )
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    func toggle(over window: NSWindow?) {
        isVisible ? dismiss() : show(over: window)
    }

    /// Its size at the zoom it shows at.
    func fit() {
        setContentSize(CGSize(width: Metric.quickOpenWidth, height: Metric.quickOpenHeight))
    }

    func show(over window: NSWindow?) {
        model.quickOpenQuery = ""
        model.quickOpenIndex = 0
        model.quickOpenExpanded = nil
        fit()
        if let frame = window?.frame {
            // Centered across, in the upper third, like Spotlight over its window.
            setFrameOrigin(NSPoint(x: frame.midX - self.frame.width / 2,
                                   y: frame.maxY - frame.height / 3 - self.frame.height / 2))
        } else {
            center()
        }
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .focusQuickOpen, object: nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.appearSeconds
            animator().alphaValue = 1
        }
    }

    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
    }
}

extension Notification.Name {
    static let focusQuickOpen = Notification.Name("HQ.focusQuickOpen")
}

struct QuickOpenView: View {
    let close: () -> Void
    @Environment(AppModel.self) private var model
    /// The header under the pointer: it shows its Show All.
    @State private var hoveredKind: QuickOpenResult.Kind?

    var body: some View {
        @Bindable var model = model
        // Made again at each zoom step, as the page is.
        let zoom = model.zoom
        let list = QuickOpen.list(model, query: model.quickOpenQuery, expanded: model.quickOpenExpanded)
        let results = list.results
        let index = min(model.quickOpenIndex, max(results.count - 1, 0))
        VStack(spacing: 0) {
            HStack(spacing: Space.md) {
                KitIcon.search.image(Metric.iconField)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                QuickOpenField(text: $model.quickOpenQuery, prompt: "Open a session, task, pull request, file or artifact",
                               focus: .focusQuickOpen, takesTab: true) { command in
                    switch command {
                    case .up: model.quickOpenIndex = max(index - 1, 0)
                    case .down: model.quickOpenIndex = min(index + 1, max(results.count - 1, 0))
                    case .open, .show:
                        guard results.indices.contains(index) else { return }
                        command == .open ? QuickOpen.open(results[index], model: model) : QuickOpen.openOutside(results[index], model: model)
                        close()
                    case .tab:
                        guard results.indices.contains(index) else { return }
                        toggle(results[index].kind, keeping: results[index])
                    case .cancel: close()
                    }
                }
            }
            .padding(.horizontal, Space.lg)
            .frame(height: Space.section + Space.xl)

            Divider()

            if results.isEmpty {
                ContentUnavailableView.search(text: model.quickOpenQuery)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        // At most 25 rows: a plain stack, one flat list of headers and results.
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(QuickOpenLine.lines(list)) { line in
                                switch line {
                                case .header(let heading):
                                    header(heading, results: results, index: index)
                                case .result(let offset, let result):
                                    QuickOpenRow(title: result.title, matched: result.offsets, detail: result.detail, detailIsKey: result.kind == .tasks,
                                                 selected: offset == index) {
                                        icon(result)
                                    }
                                    .onTapGesture {
                                        QuickOpen.open(result, model: model)
                                        close()
                                    }
                                    .onHover { if $0 { model.quickOpenIndex = offset } }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(offset == index ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityAction {
                                        QuickOpen.open(result, model: model)
                                        close()
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, Space.sm)
                        .padding(.bottom, Space.sm)
                        .uiTestAnchors()
                    }
                    .onChange(of: index) {
                        guard results.indices.contains(index) else { return }
                        proxy.scrollTo(QuickOpenLine.result(index, results[index]).id)
                        // VoiceOver stays in the field: it hears the row the arrows chose.
                        AccessibilityNotification.Announcement(results[index].title).post()
                    }
                }
            }

            Divider()

            HStack(spacing: Space.sm) {
                Spacer()
                if results.indices.contains(index) {
                    if let words = showAllTitle(results[index].kind, in: list) {
                        actionHint(words, key: "⇥")
                        Text("·").foregroundStyle(.tertiary)
                    }
                    actionHint("Open", key: "↩")
                    Text("·").foregroundStyle(.tertiary)
                    actionHint(QuickOpen.actionTitle(results[index], model: model), key: "⌘↩")
                }
            }
            .kitType(.secondary)
            .padding(.horizontal, Space.lg)
            .frame(height: Space.section)
        }
        .frame(width: Metric.quickOpenWidth, height: Metric.quickOpenHeight)
        .onChange(of: model.quickOpenQuery) {
            model.quickOpenIndex = 0
            model.quickOpenExpanded = nil
        }
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.quickOpen))
        .id(zoom)
    }

    /// A kind's header; under the pointer, its Show All or Show Fewer on the right, as Spotlight's.
    private func header(_ heading: QuickOpenList.Heading, results: [QuickOpenResult], index: Int) -> some View {
        HStack(spacing: Space.sm) {
            Text(heading.title)
                .kitType(.groupLabel)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let kind = heading.kind, hoveredKind == kind, let words = showAllTitle(kind, count: true) {
                Button(words) { toggle(kind, keeping: results.indices.contains(index) ? results[index] : nil) }
                    .buttonStyle(.plain)
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    .help(model.quickOpenExpanded == kind ? "Show the first \(QuickOpen.perKind) (Tab)" : "Show every \(kind.title.lowercased()) result (Tab)")
                    .uiTestAnchor("quickopen-more:\(kind.rawValue)")
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.xs)
        .contentShape(.rect)
        .onHover { hoveredKind = $0 ? heading.kind : (hoveredKind == heading.kind ? nil : hoveredKind) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show All") { if let kind = heading.kind { toggle(kind, keeping: nil) } }
    }

    /// "Show All Tasks", "Show All 9" with `count`, or "Show Fewer": nil when the kind shows all it has.
    private func showAllTitle(_ kind: QuickOpenResult.Kind, in list: QuickOpenList? = nil, count: Bool = false) -> String? {
        if model.quickOpenExpanded == kind { return "Show Fewer" }
        let current = list ?? QuickOpen.list(model, query: model.quickOpenQuery, expanded: model.quickOpenExpanded)
        guard let more = current.headings.values.first(where: { $0.kind == kind })?.more, more > 0 else { return nil }
        let total = more + QuickOpen.perKind
        return count ? "Show All \(total)" : "Show All \(kind.title)"
    }

    /// Shows all of a kind, or its first three again, the selection kept on the row it was on.
    private func toggle(_ kind: QuickOpenResult.Kind, keeping selected: QuickOpenResult?) {
        guard kind != .archive, showAllTitle(kind) != nil else { return }
        model.quickOpenExpanded = model.quickOpenExpanded == kind ? nil : kind
        let results = QuickOpen.results(model, query: model.quickOpenQuery, expanded: model.quickOpenExpanded)
        model.quickOpenIndex = selected.flatMap { selected in results.firstIndex { $0.route == selected.route } } ?? 0
    }

    private func actionHint(_ title: String, key: String) -> some View {
        HStack(spacing: Space.xs) {
            Text(title).foregroundStyle(.secondary)
            Text(key).kitType(.key).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func icon(_ result: QuickOpenResult) -> some View {
        switch result.route {
        case .session(let id):
            if let session = model.session(id) { SessionFace(session, size: Metric.faceChip) }
        case .task(let id):
            if let task = model.task(id) { TaskGlyph(status: task.status) }
        case .github(let url):
            GitHubStateIcon(url: url, item: model.githubItem(url))
        case .file: KitIcon.file.image.foregroundStyle(.secondary)
        case .artifact: KitIcon.artifact.image.foregroundStyle(.secondary)
        default: EmptyView()
        }
    }
}

/// One line of the results: a group's header, or a result with its place in the list.
private enum QuickOpenLine: Identifiable {
    case header(QuickOpenList.Heading)
    case result(Int, QuickOpenResult)

    var id: String {
        switch self {
        case .header(let heading): "header-\(heading.kind.map { String($0.rawValue) } ?? "top")"
        case .result(_, let result): "\(result.route)"
        }
    }

    static func lines(_ list: QuickOpenList) -> [QuickOpenLine] {
        var lines: [QuickOpenLine] = []
        for (offset, result) in list.results.enumerated() {
            if let heading = list.headings[offset] { lines.append(.header(heading)) }
            lines.append(.result(offset, result))
        }
        return lines
    }
}

/// Quick Open's field, and the Archive's (T-471): an NSTextField, so ↑↓, Return and Escape reach the results while it
/// has focus.
struct QuickOpenField: NSViewRepresentable {
    enum Command { case up, down, open, show, tab, cancel }

    @Binding var text: String
    let prompt: String
    var label = "Quick Open"
    /// What makes it take the keyboard again once in its window, which it takes on arriving there.
    var focus: Notification.Name?
    /// Tab is a command, not the next field's.
    var takesTab = false
    let onCommand: (Command) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = KitType.field.nsFont
        field.placeholderString = prompt
        field.delegate = context.coordinator
        field.cell?.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel(label)
        context.coordinator.observe(field, focus)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    /// Takes the keyboard as it arrives in its window: a focus asked for before then finds no field (T-684).
    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in if let self, let window = self.window { window.makeFirstResponder(self) } }
        }

        /// ⌘Return, from the keyboard or the keypad, while it's typed in: the text view never makes it a newline.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard currentEditor() != nil, [36, 76].contains(event.keyCode),
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) == .command,
                  let coordinator = delegate as? Coordinator else { return super.performKeyEquivalent(with: event) }
            coordinator.parent.onCommand(.show)
            return true
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QuickOpenField
        private var token: NSObjectProtocol?

        init(_ parent: QuickOpenField) {
            self.parent = parent
        }

        func observe(_ field: NSTextField, _ name: Notification.Name?) {
            guard let name else { return }
            token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak field] _ in
                MainActor.assumeIsolated { _ = field?.window?.makeFirstResponder(field) }
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): parent.onCommand(.down)
            case #selector(NSResponder.insertNewline(_:)): parent.onCommand(.open)
            case #selector(NSResponder.cancelOperation(_:)): parent.onCommand(.cancel)
            case #selector(NSResponder.insertTab(_:)) where parent.takesTab: parent.onCommand(.tab)
            default: return false
            }
            return true
        }
    }
}
