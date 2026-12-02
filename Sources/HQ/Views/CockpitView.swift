import AppKit
import HQKit
import SwiftUI

/// The one page (DESIGN.md §4): the day's title, then its sections in the user's order, on a canvas with the sky at its
/// top; the section bar sits in the toolbar.
struct CockpitView: View {
    @Environment(AppModel.self) private var model
    /// The SwiftUI section with the keyboard.
    @FocusState private var keyboard: PageSection?
    /// Each section's top in the scroll view, and the section in view: only the section bar reads it, so scrolling never redraws the page.
    @State private var tops = SectionTops()

    /// The column's leading inset and width: centered on the 4 pt grid, at most `pageMax` wide.
    static func column(_ visible: CGFloat) -> (inset: CGFloat, width: CGFloat) {
        let margin = visible < Metric.narrowWindow ? Metric.pageMarginNarrow : Metric.pageMargin
        let inset = max(margin, ((visible - Metric.pageMax) / 2 / 4).rounded(.down) * 4)
        return (inset, max(min(visible - inset * 2, Metric.pageMax), 0))
    }

    // The window and its toolbar: a resize or a session's change redraws the page inside it, not these (T-891).
    var body: some View {
        let _ = PerfCount.count("window body")
        @Bindable var model = model
        // Sizes read `Zoom.factor`, which SwiftUI doesn't observe: read here, each step makes the page again at once.
        let zoom = model.zoom
        ScrollViewReader { scroller in
            PageScroll(tops: tops, keyboard: $keyboard, scroller: scroller, zoom: zoom)
                // One row (T-326): the section bar sits in the toolbar, while the window has room for it.
                .toolbar {
                    CockpitToolbar(tops: tops, sections: model.wideWindow, zoom: zoom) { section in
                        tops.hold(section)
                        withAnimation(Motion.glide) { scroller.scrollTo(SectionTop.id(section), anchor: .top) }
                    }
                }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.windowSize = $0 }
        .background(alignment: .top) {
            PageSky()
            .id(zoom)
            .ignoresSafeArea()
        }
        .navigationTitle("HQ")
        .toolbar(removing: .title)
        .searchable(text: $model.search, placement: .toolbar, prompt: "Search")
        .sheet(isPresented: Binding(get: { model.modal != nil }, set: { if !$0 { model.closeModal() } })) {
            ModalHost()
        }
        .sheet(isPresented: $model.showSetup) { SetupSheet().id(zoom) }
    }
}

/// The canvas behind the page, in the sky's mood: its own view, so a change of mood redraws only the sky.
private struct PageSky: View {
    @Environment(AppModel.self) private var model

    var body: some View { CanvasView(mood: model.skyMood) }
}

/// The page's scroll view: its column follows the window's width, its sections top to bottom.
private struct PageScroll: View {
    let tops: SectionTops
    var keyboard: FocusState<PageSection?>.Binding
    let scroller: ScrollViewProxy
    let zoom: CGFloat
    @Environment(AppModel.self) private var model
    /// The width the scroll view gives the page: a scroll bar shown always takes some of the window's (T-436).
    @State private var visible: CGFloat = 0
    /// Room at the page's end for an open team's card that reaches past it: only the page's end observes it.
    @State private var end = PageEnd()
    /// The page's visible top under the toolbar, where a section's header pins.
    @State private var pinTop: CGFloat = 0

    var body: some View {
        let _ = PerfCount.count("page body")
        let column = CockpitView.column(visible)
        ScrollView {
            PageStack(spacing: Space.xxl + Space.xs) {
                PageTitle()
                let order = model.sectionOrder
                ForEach(PageStack.drawn, id: \.self) { section in
                    let place = (order.firstIndex(of: section) ?? 0) + 1
                    let afterSessions = order.firstIndex(of: section) == order.firstIndex(of: .sessions).map { $0 + 1 }
                    pageSection(section, width: column.width)
                        .uiTestAnchor("page-section:\(section.rawValue)")
                        .pinsItsHeader()
                        .modifier(SectionTop(section: section, tops: tops))
                        // The next one's header pinned, the team cards are gone under the toolbar: an open one folds, never over the header.
                        .onGeometryChange(for: Bool.self) { afterSessions && $0.frame(in: .scrollView).minY < -0.5 } action: { if $0 { model.foldTeam() } }
                        // VoiceOver reads them in the user's order, after the title.
                        .accessibilitySortPriority(Double(-place))
                        // Last: a modifier after it hides it from the stack.
                        .layoutValue(key: PageStack.Place.self, value: place)
                }
            }
            .environment(\.pinLine, PinLine(bar: pinTop, inset: column.inset, width: visible, gap: Space.xxl + Space.xs, mood: model.skyMood))
            .frame(width: column.width, alignment: .leading)
            .uiTestAnchor("page-column")
            .coordinateSpace(.named(PageEnd.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { end.content = $0 }
            .onPreferenceChange(OpenTeamBottom.self) { end.openBottom = $0 }
            .padding(.leading, column.inset)
            .padding(.top, Metric.pageTitleTop)
            .padding(.bottom, Space.section + end.overflow)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The clip view's width, from AppKit: a scroll bar shown always takes its room even when SwiftUI keeps the content wider.
            .background(ClipWidth { width in if abs(width - visible) >= 1 { visible = width } })
            .contentShape(Rectangle())
            .onTapGesture { model.selectSection(nil) }
            .gridArea("page", inset: 0)
            .controlSize(Zoom.controlSize(zoom))
            .id(zoom)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        // The toolbar has no background of its own: its glass floats over the sky, and a pinned header's band (T-800).
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, top in pinTop = top }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height > geometry.visibleRect.height + 1 && geometry.visibleRect.maxY >= geometry.contentSize.height - 2
        } action: { _, bottom in
            tops.atBottom = bottom
            tops.update()
        }
        // The keyboard selected a row out of view: the page brings it in.
        .onChange(of: model.scrollTarget) { _, target in
            guard let target else { return }
            model.scrollTarget = nil
            scroller.scrollTo(target)
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            if let problem = model.problem {
                InlineBanner(message: problem.message, detail: problem.detail, actionTitle: problem.fixTitle) { model.fix(problem) }
                    .frame(width: column.width)
                    .uiTestAnchor("problem-banner")
                    .padding(.leading, column.inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Space.sm)
                    .id(zoom)
            }
        }
        .onChange(of: model.sectionOrder, initial: true) { _, order in
            tops.order = order
            tops.update()
        }
    }

    /// One section of the page; Pull Requests and Files take the keyboard here, Sessions and Tasks in their own views.
    @ViewBuilder
    private func pageSection(_ section: PageSection, width: CGFloat) -> some View {
        switch section {
        case .sessions: SessionsSection(width: width)
        case .pullRequests: PullRequestsSection().sectionKeys(.pullRequests, focus: keyboard)
        case .tasks: TasksSection(width: width)
        case .files: FilesSection(width: width).sectionKeys(.files, focus: keyboard)
        }
    }
}

/// The page's column: its parts top to bottom by their place, at its leading edge, drawn in the order they come, which is
/// also the AppKit order that takes the clicks (T-929).
private struct PageStack: Layout {
    let spacing: CGFloat

    /// Where a part sits, top to bottom; the title is 0.
    struct Place: LayoutValueKey {
        static let defaultValue = 0
    }

    /// The sections in the order they're drawn, whatever the user's: Sessions last, so an open team's card floats over the
    /// sections after it. It never changes: a section moved in a ForEach goes over the others in AppKit.
    static let drawn = PageSection.allCases.filter { $0 != .sessions } + [.sessions]

    /// Each part's size at the width it was measured for, list order: placing reuses what sizing measured.
    struct Cache {
        var width: CGFloat?
        var sizes: [CGSize] = []
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let sizes = Self.sizes(proposal.width, subviews, &cache)
        let height = sizes.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: sizes.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let sizes = Self.sizes(proposal.width, subviews, &cache)
        var y = bounds.minY
        for index in subviews.indices.sorted(by: { subviews[$0][Place.self] < subviews[$1][Place.self] }) {
            subviews[index].place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: proposal.width, height: sizes[index].height))
            y += sizes[index].height + spacing
        }
    }

    private static func sizes(_ width: CGFloat?, _ subviews: Subviews, _ cache: inout Cache) -> [CGSize] {
        if cache.width != width || cache.sizes.count != subviews.count {
            cache = Cache(width: width, sizes: subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) })
        }
        return cache.sizes
    }
}

/// Where each section starts in the scroll view, unobserved, and the section in view, which the section bar observes.
/// How far an open team's card reaches past the page's content: the page's end makes that room, and nothing else moves.
@Observable final class PageEnd {
    /// The page's content, its coordinate space.
    nonisolated static let space = "page-content"
    @ObservationIgnored var content: CGFloat = 0 { didSet { update() } }
    /// The open team card's bottom in the content; 0 while no team is open.
    @ObservationIgnored var openBottom: CGFloat = 0 { didSet { update() } }
    private(set) var overflow: CGFloat = 0

    private func update() {
        let next = max(0, (openBottom - content).rounded(.up))
        if next != overflow { overflow = next }
    }
}

@Observable final class SectionTops {
    @ObservationIgnored var tops: [PageSection: CGFloat] = [:]
    /// The page scrolls and shows its end: the last section can't reach the line.
    @ObservationIgnored var atBottom = false
    /// The sections top to bottom, as the page lays them out.
    @ObservationIgnored var order = PageSection.allCases
    /// A click on the bar holds its section while the page scrolls there.
    @ObservationIgnored private var heldUntil = Date.distantPast
    var current: PageSection = PageSection.allCases[0]

    /// The section in view: the last one whose top passed under the section bar, or the last section at the page's end.
    func update() {
        guard Date.now >= heldUntil else { return }
        let line = Metric.skyHeight / 3
        let all = order
        let now = atBottom ? all[all.count - 1] : all.last { (tops[$0] ?? .infinity) <= line } ?? all[0]
        if now != current { current = now }
    }

    func hold(_ section: PageSection) {
        current = section
        heldUntil = .now + Motion.holdSeconds
    }
}

/// Reports a section's top as the page scrolls; the section bar follows the section in view.
/// The width of the scroll view's clip around it, as it changes: what a scroll bar shown always leaves the page (T-436).
private struct ClipWidth: NSViewRepresentable {
    let changed: (CGFloat) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) { probe.changed = changed }

    final class Probe: NSView {
        var changed: ((CGFloat) -> Void)?
        private var observer: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard window != nil, let clip = enclosingScrollView?.contentView else { return }
            clip.postsFrameChangedNotifications = true
            observer = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            report()
        }

        override func layout() {
            super.layout()
            report()
        }

        private func report() {
            guard let width = enclosingScrollView?.contentView.bounds.width, width > 0 else { return }
            // Out of the layout pass that told it.
            DispatchQueue.main.async { [weak self] in self?.changed?(width) }
        }
    }
}

struct SectionTop: ViewModifier {
    let section: PageSection
    let tops: SectionTops

    static func id(_ section: PageSection) -> String { "section:\(section.rawValue)" }

    func body(content: Content) -> some View {
        content
            .id(Self.id(section))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { top in
                tops.tops[section] = top
                tops.update()
            }
    }
}

/// The page's title: the day, big, and one quiet line on what's going on.
private struct PageTitle: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(model.now.formatted(.dateTime.weekday(.wide)))
                    .kitType(.largeTitle)
                Text(model.now.formatted(.dateTime.day().month(.wide)))
                    .kitType(.largeTitleLight)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Text(model.counts.day)
                .kitType(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .frame(height: Metric.pageTitle, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .gridProbe("page-title", area: "page")
    }
}

/// The section bar, in the toolbar (DESIGN.md §3): every section, the one in view highlighted. A click scrolls to it.
private struct SectionBar: View {
    let tops: SectionTops
    let go: (PageSection) -> Void
    @Environment(AppModel.self) private var model
    @Namespace private var glide

    var body: some View {
        let current = tops.current
        GlassEffectContainer {
            HStack(spacing: Metric.lineGap) {
                ForEach(model.sectionOrder, id: \.self) { section in
                    Button { go(section) } label: {
                        HStack(spacing: Space.xs + 2) {
                            section.icon.image(Metric.iconRow)
                                .foregroundStyle(current == section ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                            Text(section.shortTitle)
                                .kitType(current == section ? .titleStrong : .title)
                                .foregroundStyle(current == section ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        }
                        .padding(.horizontal, Space.md)
                        .frame(height: Metric.sectionBarItem)
                        .background {
                            if current == section {
                                Capsule()
                                    .fill(Ink.barSelection)
                                    .matchedGeometryEffect(id: "current", in: glide)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PlateButtonStyle(shape: .capsule))
                    .help("Go to \(section.title)")
                    .uiTestAnchor("bar:\(section.rawValue)")
                    .accessibilityLabel(section.title)
                    .accessibilityAddTraits(current == section ? .isSelected : [])
                }
            }
            .padding(Metric.lineGap)
            // Not interactive: a bar this wide stretching on each click reads as wobble.
            .glassEffect(.regular, in: Capsule())
            .animation(Motion.glide, value: current)
        }
        .fixedSize()
    }
}

/// The toolbar (DESIGN.md §3), one row: New, Projects and Reminders each on its own glass, the section bar in the middle while it fits, the
/// search on the trailing side.
struct CockpitToolbar: ToolbarContent {
    let tops: SectionTops
    let sections: Bool
    /// The zoom its items were made at: the section bar and the bell are made again at each step.
    let zoom: CGFloat
    let go: (PageSection) -> Void
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        let _ = PerfCount.count("toolbar body")
        if sections {
            ToolbarItem(id: "sections", placement: .principal) {
                SectionBar(tops: tops, go: go)
                    .id(zoom)
                    .uiTestAnchor("section-bar")
            }
            // Its own glass, with the section in view highlighted inside it.
            .sharedBackgroundVisibility(.hidden)
        }
        // First at every width, the section bar there or not (T-920).
        ToolbarItem(id: "new", placement: .navigation) {
            Menu {
                Button("New Task…") { model.beginTask(.todo) }
                Button("New File…") { model.beginNewFile() }
                Button("New Session…") { model.beginStart() }
                Button("New Reminder…") { model.beginReminder() }
            } label: {
                Label("New", icon: .new, size: Metric.iconToolbar)
            }
            .menuIndicator(.hidden)
            .uiTestAnchor("new")
            .help("New task (⌘N), file, session or reminder (⌃⌘R)")
        }
        // The Projects filter (T-863): a glass of its own, so New and Reminders each take theirs (T-927).
        ToolbarItem(id: "projects", placement: .navigation) {
            ProjectsButton()
                .id(zoom)
        }
        .sharedBackgroundVisibility(.hidden)
        // The reminders, due ones counted, in a popover (T-893), last in the group (T-920).
        ToolbarItem(id: "reminders", placement: .navigation) {
            RemindersButton(due: model.counts.due) { model.remindersShown.toggle() }
                .id(zoom)
                .help("\(model.counts.summary). Show your reminders (⌘J)")
                .popover(isPresented: Binding(get: { model.remindersShown }, set: { model.remindersShown = $0 }), arrowEdge: .bottom) {
                    RemindersPopover().environment(model)
                }
                .uiTestAnchor("reminders")
        }
        // Who waits (T-655): after the group, on its own orange glass, only while something waits.
        let waiting = model.counts.waiting
        if !waiting.isEmpty {
            ToolbarItem(id: "waiting", placement: .navigation) {
                WaitingFaces(items: waiting, breathing: model.counts.breathes) { model.focusWaiting($0) }
                    .id(zoom)
                    .uiTestAnchor("waiting")
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}

extension AppModel {
    /// The sky's mood: warm while something needs the user, calm otherwise.
    var skyMood: SkyMood { mood }

    /// "4 sessions need you · 2 reviews wait · 3 working · 8 tasks open": one line under the day, what needs the user first
    /// (2026-11-11).
    var daySummary: String {
        let needYou = shownSessions.filter(\.waitsOnUser).count
        let working = shownSessions.filter { $0.isRunning && ($0.status.state == .working || $0.status.state == .compacting) }.count
        let waiting = reviewRequests.filter(waitsForReview).count
        let kept = OutlineSnapshot.projectKept(self)
        let open = taskTree.top().filter { task($0)?.status.isOpen == true && kept?.contains($0) != false }.count
        var parts: [String] = []
        if needYou > 0 { parts.append("\(needYou) session\(needYou == 1 ? " needs" : "s need") you") }
        if waiting > 0 { parts.append("\(waiting) review\(waiting == 1 ? " waits" : "s wait")") }
        if working > 0 { parts.append("\(working) working") }
        if open > 0 { parts.append("\(open) task\(open == 1 ? "" : "s") open") }
        return parts.isEmpty ? "A quiet day: nothing running, nothing open." : parts.joined(separator: " · ")
    }
}


// MARK: Sessions

struct SessionsSection: View {
    let width: CGFloat
    @Environment(AppModel.self) private var model

    var body: some View {
        let shown = model.filteredGrid
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(title: PageSection.sessions.title, count: model.search.isEmpty ? "\(shown.count)" : "\(shown.count) of \(model.shownSessions.count)",
                          open: model.sectionOpen(.sessions), tile: PageSection.sessions.icon, note: shown.isEmpty ? emptyNote : nil) {
                // Roles first: it's opened the least.
                Button { model.openRoles() } label: { HeaderIcon(icon: .roles) }
                    .help("Roles: what a session starts with, by role")
                    .accessibilityLabel("Roles")
                    .uiTestAnchor("roles-button")
                let closed = model.closedSessions.count
                Button { model.open(.closedSessions) } label: { HeaderIcon(icon: .closedSessions, count: closed) }
                    .disabled(closed == 0 && model.clearedSessions.isEmpty)
                    .help("Closed Sessions: resume one closed in the last 14 days")
                    .accessibilityLabel("Closed Sessions, \(closed)")
                Button { model.beginStart() } label: { HeaderIcon(icon: .new) }
                    .help("New Session: start a Claude session in Ghostty (⇧⌘N)")
                    .accessibilityLabel("New Session")
            }
            .gridProbe("sessions-header", area: "page")
            // Over its cards when it pins: a zIndex inside the probe doesn't reach the stack.
            .zIndex(1)
            if !model.folded.contains(.sessions), !shown.isEmpty {
                SessionCards(width: width)
            }
        }
    }

    /// No card with nothing in it (T-902): the header's line says why, with a link that helps.
    private var emptyNote: SectionNote {
        if model.gridSessions.isEmpty {
            return SectionNote(text: "None running", link: "New Session…") { model.beginStart() }
        }
        if model.search.isEmpty {
            return SectionNote(text: "Their projects are hidden", link: "Show All") { model.showAllProjects() }
        }
        return SectionNote(text: "No match for “\(model.search)”")
    }
}

/// An empty state where the content would be, at the content's width.
struct EmptySection<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: Metric.lineGap) {
                Text(title).kitType(.titleStrong)
                Text(message).kitType(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.sm)
            actions
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .gridProbe("empty-\(title)", area: "page")
    }
}

extension AppModel {
    /// The grid, filtered by the search field.
    var filteredGrid: [SessionItem] {
        let sessions = shownSessions
        guard !search.isEmpty else { return sessions }
        return sessions.filter { $0.searchText.localizedStandardContains(search) }
    }

    /// File › New Task… (⌘N, ⌥⌘N for a backlog task): its own small sheet, over what's open (T-332).
    func beginTask(_ status: TaskStatus) {
        if case .newTask = modal { return }
        showWindow()
        open(.newTask(status), push: modal != nil)
    }

    /// A task New Task… added: Tasks unfolds and its row is selected, so the user sees where it went; a backlog task while
    /// the backlog is hidden only rolls the Backlog toggle's count.
    func show(newTask id: Int) {
        folded.remove(.tasks)
        if task(id).map({ !taskShow.hides($0.status, openBelow: false) }) ?? false { outlineFocus = .row(id) }
    }
}
