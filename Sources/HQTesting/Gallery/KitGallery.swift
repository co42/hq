import HQKit
import SwiftUI
@testable import HQCore

/// Every part in every state, for review from snapshots:
///   APP_KIT_GALLERY=1 HQ        the parts
///   APP_KIT_GALLERY=faces HQ    120 faces at 16, 22, 40 and 72 pt
///   APP_KIT_GALLERY=people HQ   the same 120 as people, whichever style the faces are
///   APP_KIT_GALLERY=animals HQ  every animal at 16, 26 and 64 pt
///   APP_KIT_GALLERY=props HQ    every gadget on every animal at 64, 26 and 16 pt, two a page; APP_KIT_PROPS=glasses,shades,
///                               APP_KIT_HEADS=cat,bat and APP_KIT_SIZES=64,26 show only those
struct KitGallery: View {
    static let mode = ProcessInfo.processInfo.environment["APP_KIT_GALLERY"]
    static let enabled = mode != nil && mode != ""
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            switch Self.mode {
            case "faces": FaceGallery()
            case "people": FaceGallery(style: .people)
            case "animals": AnimalGallery()
            case "props": PropGallery()
            default: parts
            }
        }
        .background(Ink.content)
    }

    private var parts: some View {
        let now = Date.now
        let sessions = model.sessions.isEmpty ? Self.sampleSessions(now) : model.sessions
        return VStack(alignment: .leading, spacing: Space.xxl) {
            section("Window buttons: a header's controls and its main button, active and in a background window; on a card, a push button and a group's action") {
                VStack(alignment: .leading, spacing: Space.md) {
                    ForEach([true, false], id: \.self) { active in
                        HStack(spacing: Space.sm) {
                            caption(active ? "active" : "background").frame(width: Metric.faceCard, alignment: .leading)
                            Button("Close", icon: .close) {}.labelStyle(.iconOnly).buttonStyle(ModalButtonStyle(circle: true))
                            Button("Copy", icon: .copy) {}.labelStyle(.iconOnly).buttonStyle(ModalButtonStyle())
                            Button("Open on GitHub") {}.mainButton()
                            Button("Save") {}.mainButton().disabled(true)
                        }
                        .environment(\.appearsActive, active)
                    }
                    HStack(spacing: Space.md) {
                        Text("noor asked for your review").kitType(.titleStrong)
                        Spacer(minLength: Space.sm)
                        Button("Link…") {}.groupAction()
                        Button("Pinned", icon: .pinned) {}.groupAction(on: true)
                        Button("Cancel") {}.pushButton()
                        Button("Start Review Session…") {}.pushButton()
                    }
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .surface()
                }
            }
            section("Colors: each role's mark, wash and edge, fill and text; on; the marker; label hues; tiles, pills, callouts") {
                ColorGallery()
            }
            section("Hover plates: rest, hover, pressed") {
                VStack(alignment: .leading, spacing: Space.md) {
                    ForEach([PartState.rest, .hover, .pressed]) { state in
                        HStack(spacing: Space.xl) {
                            caption(state.rawValue).frame(width: Metric.faceCard, alignment: .leading)
                            SessionFace(spec: sessions[0].face, size: Metric.faceRow).facePlate(Metric.faceRow)
                            TaskGlyph(status: .doing).hoverPlate(.circle, outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset))
                            KeyLabel(key: "T-13").hoverPlate(.capsule)
                            SessionStatePill(session: sessions[0], now: now, opens: true)
                            KitIcon.link.image.frame(width: Metric.rowAction, height: Metric.rowAction).hoverPlate(.chip)
                            KitIcon.disclosure.image.frame(width: Metric.rowAction, height: Metric.rowAction).hoverPlate(.chip)
                            Button("Backlog", icon: KitIcon.showBacklog) {}.buttonStyle(HeaderButtonStyle())
                            Button("Focus") {}.mainButton()
                            HStack(spacing: 0) {
                                Button("Tasks") {}.buttonStyle(PlateButtonStyle(shape: .capsule)).padding(.horizontal, Space.md).frame(height: Metric.sectionBarItem)
                                Button("Files") {}.buttonStyle(PlateButtonStyle(shape: .capsule))
                            }
                            .padding(Metric.lineGap)
                            .glassEffect(.regular, in: Capsule())
                        }
                        .environment(\.forcedPartState, state)
                    }
                }
            }
            section("Task glyphs, type icons") {
                HStack(spacing: Space.lg) {
                    ForEach(TaskStatus.allCases) { status in
                        VStack { TaskGlyph(status: status); caption(status.title) }
                    }
                }
            }
            section("Session glyphs") {
                HStack(spacing: Space.lg) {
                    ForEach(SessionGlyphKind.allCases) { kind in
                        VStack { SessionGlyph(kind: kind); caption(kind.rawValue) }
                    }
                }
            }
            section("Session cards: every state, hover, selected, drop target") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(360), spacing: Metric.cardGap), count: 3), alignment: .leading, spacing: Metric.cardGap) {
                    ForEach(sessions.prefix(9)) { session in
                        SessionCard(session: session, now: now)
                    }
                    SessionCard(session: sessions[0], now: now).environment(\.forcedPartState, .hover)
                    SessionCard(session: sessions[0], now: now, selected: true)
                    SessionCard(session: sessions[0], now: now, dropTarget: true)
                }
            }
            section("Reminders") {
                HStack(spacing: Space.sm) {
                    RemindersButton(due: 0) {}
                    RemindersButton(due: 2) {}
                    RemindersButton(due: 3) {}
                }
            }
            section("Waits on the section bar") {
                HStack(spacing: Space.sm) {
                    WaitCount(count: 3)
                    WaitCount(count: 12)
                }
            }
            section("The When picker") {
                WhenPicker(now: now) { _ in }.surface(radius: Radius.control)
            }
            section("Tags, pills, chips") {
                HStack(spacing: Space.sm) {
                    KeyLabel(key: "T-13")
                }
            }
            section("Menu bar") {
                HStack(spacing: Space.lg) {
                    Image(nsImage: MenuBarIcon.mark(color: nil)).foregroundStyle(.primary)
                    Image(nsImage: MenuBarIcon.mark(color: Ink.attention.mark.ns))
                    Image(nsImage: MenuBarIcon.mark(color: nil)).resizable().frame(width: Metric.faceCard, height: Metric.faceCard)
                    Image(nsImage: MenuBarIcon.mark(color: Ink.attention.mark.ns)).resizable().frame(width: Metric.faceCard, height: Metric.faceCard)
                }
            }
            section("Face slots") {
                HStack(spacing: Space.xl) {
                    EmptyFaceSlot()
                    if let first = sessions.first { SessionFace(first, size: Metric.faceRow) }
                }
            }
            section("Progress: a subtask's column, a header's bar, the task window's; every state, all done, one doing among 89") {
                ForEach(Array([BlockProgressView.Style.meter, .root, .window].enumerated()), id: \.offset) { _, style in
                    HStack(spacing: Space.xl) {
                        ForEach(Array(Self.tallies.enumerated()), id: \.offset) { _, tally in ProgressSample(style: style, tally: tally) }
                    }
                }
            }
            section("What's blocked, and a task's time on its pill") {
                HStack(spacing: Space.xl) {
                    ForEach([1, 12], id: \.self) { BlockedSample(count: $0) }
                    ForEach(["<1m", "3d", "12mo"], id: \.self) { TimeSample(text: $0) }
                }
            }
            section("Pull request rows") {
                if model.github != nil {
                    PRInbox(inbox: model.prInbox)
                        .frame(width: 900) // grid: ok a gallery sample's width
                    PRInbox(inbox: model.prInbox)
                        .frame(width: 600)
                    PRInbox(inbox: [:])
                        .frame(width: 600)
                }
            }
            section("Outline rows: statuses, types, faces, tags, review, new, project, progress, a description") {
                if !model.tasks.isEmpty {
                    TaskOutline(width: 1200).frame(width: 1200)
                }
            }
            section("Banner, empty section") {
                InlineBanner(message: Problem.ghosttyAccess.message, detail: Problem.ghosttyAccess.detail, actionTitle: "Open Settings…") {}
                    .frame(width: 600)
                SectionHeader(title: PageSection.pullRequests.title, count: "0", tile: PageSection.pullRequests.icon,
                              note: SectionNote(text: "Nothing to do", link: "4 waiting on others") {}) {
                    Button {} label: { HeaderIcon(icon: .reload) }
                }
                .frame(width: 600)
            }
            section("Code") {
                CodeBlock(text: "kubectl rollout restart deploy/registry-api", copies: true).frame(width: 480)
            }
            section("Markdown surfaces: a note's, a description's, read only, a notification's line, a form's field") {
                HStack(alignment: .top, spacing: Space.xxl) {
                    MarkdownSurface(prepared: ViewerBlock.prepare(Markdown.blocks("# Retry budget plan\n\nBlob uploads retry with no budget."), style: .current),
                                    look: .page, title: true)
                        .frame(width: Metric.pageWidth)
                    VStack(alignment: .leading, spacing: Space.lg) {
                        MarkdownSurface(text: "At most **3 attempts** per part, see T-13. ==Never retry a 4xx.==\n\n#### Rules\n\n##### Fine print\n\n"
                                        + "> [!warning] Before the release\n> Ship after the canary.\n\n> [!tip]- Folded\n> Hidden at first.\n\n> [!question] Why?\n> Because.",
                                        look: .compact)
                        MarkdownSurface(text: "", look: .compact, placeholder: "No description yet. Double-click to write one.")
                        MarkdownLine.text("Retry budget **ready**: see `T-13` and [the plan](https://example.com).").kitType(.title)
                        MarkdownField(text: .constant(""), placeholder: "Optional, in markdown", minHeight: Metric.noteField,
                                      submit: {}, cancel: {})
                    }
                    .frame(width: 360)
                }
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text(title).kitType(.section)
            content()
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).kitType(.secondary).foregroundStyle(.secondary)
    }

    /// Every state, all done, and one doing among 89, its part as wide as its rounded ends.
    static let tallies = [TaskFlow.Tally(done: 1, doing: 2, blocked: 1, ready: 3, later: 1), TaskFlow.Tally(done: 5),
                          TaskFlow.Tally(done: 86, doing: 1, ready: 2)]

    static func sampleSessions(_ now: Date) -> [SessionItem] {
        let states: [SessionState] = [.waiting(.question), .waiting(.plan), .waiting(.permission), .failed, .working, .done, .idle, .compacting, .ended]
        return states.enumerated().map { index, state in
            var item = SessionItem(id: "gallery-\(index)", customName: "Session \(index + 1)",
                                   live: SessionLive(status: SessionStatus(state: state, unread: state == .done, since: now.addingTimeInterval(Double(-index * 300)))),
                                   cwd: "~/code/registry", repo: "registry", branch: "retry-budget", started: now)
            item.question = "Per-identity credentials or one shared identity?"
            item.tool = "Bash"
            item.toolInput = "kubectl rollout restart deploy/api"
            item.error = "API error 529"
            return item
        }
    }
}

/// 120 faces at every size used, so every part is judged small and large.
private struct FaceGallery: View {
    var style = FaceChoice.style
    private let ids = (0..<120).map { String(format: "%08x-5eed-4000-8000-%012x", $0 * 2_654_435_761 % 0xFFFF_FFFF, $0) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            ForEach([16, 22, 40, 72] as [CGFloat], id: \.self) { size in
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("\(Int(size)) pt").kitType(.section)
                    let columns = size >= 72 ? 15 : size >= 40 ? 24 : 40
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: size >= 40 ? Space.md : Space.sm), count: columns),
                              alignment: .leading, spacing: size >= 40 ? Space.md : Space.sm) {
                        ForEach(Array(ids.enumerated()), id: \.offset) { index, id in
                            SessionFace(spec: FaceSpec(id: id, style: style), size: size,
                                        badge: index % 17 == 3 ? .needsYou : index % 29 == 5 ? .failed : nil,
                                        ended: index % 23 == 7, label: id)
                        }
                    }
                }
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One animal wearing one prop, on a background it stands out from.
private func animalSpec(_ animal: Animal, prop: Prop = .none, index: Int) -> FaceSpec {
    var spec = FaceSpec(id: "gallery-\(animal.rawValue)", style: .animals)
    spec.animal.animal = animal
    spec.animal.prop = prop
    spec.animal.propColor = AnimalFace.propColor(from: index % FacePalette.clothes.count, on: animal)
    let count = FacePalette.backgrounds.count
    spec.animal.background = (0..<count).map { (index * 5 + $0) % count }
        .first { animal.standsOut(on: FacePalette.backgrounds[$0]) } ?? 0
    return spec
}

/// Every animal at the sizes faces show: rows, trays and windows.
private struct AnimalGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            ForEach([16, 26, 64] as [CGFloat], id: \.self) { size in
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("\(Int(size)) pt").kitType(.section)
                    let columns = size >= 64 ? 17 : size >= 26 ? 25 : 50
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: size >= 64 ? Space.md : Space.sm), count: columns),
                              alignment: .leading, spacing: size >= 64 ? Space.md : Space.sm) {
                        ForEach(Animal.allCases, id: \.self) { animal in
                            SessionFace(spec: animalSpec(animal, index: animal.rawValue), size: size, label: animal.name)
                        }
                    }
                }
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every gadget on every animal at 64, 26 and 16 pt, two gadgets a page: the snapshot captures each page.
struct PropGallery: View {
    private static let environment = ProcessInfo.processInfo.environment
    private static func list(_ key: String) -> [String]? { environment[key].map { $0.split(separator: ",").map(String.init) } }

    private static let heads: [Animal] = list("APP_KIT_HEADS").map { names in Animal.allCases.filter { names.contains(String(describing: $0)) } }
        ?? Animal.allCases
    private static let props = Prop.allCases.filter { prop in prop != .none && list("APP_KIT_PROPS").map { $0.contains(String(describing: prop)) } ?? true }
    private static let sizes: [CGFloat] = list("APP_KIT_SIZES")?.compactMap { Double($0) }.map { CGFloat($0) } ?? [64, 26, 16]
    private static let perPage = 2
    static var pages: Int { (props.count + perPage - 1) / perPage }
    /// The page shown, set by the snapshot.
    @MainActor static let page = Page()

    @MainActor @Observable final class Page { var index = 0 }

    var body: some View {
        let shown = Self.props.dropFirst(Self.page.index * Self.perPage).prefix(Self.perPage)
        VStack(alignment: .leading, spacing: Space.xl) {
            ForEach(Array(shown), id: \.self) { prop in
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text(String(describing: prop)).kitType(.section)
                    ForEach(Self.sizes, id: \.self) { size in
                        let columns = size >= 64 ? 17 : size >= 26 ? 25 : 50
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: size >= 64 ? Space.md : Space.sm), count: columns),
                                  alignment: .leading, spacing: size >= 64 ? Space.md : Space.sm) {
                            ForEach(Array(Self.heads.enumerated()), id: \.offset) { index, animal in
                                SessionFace(spec: animalSpec(animal, prop: prop, index: index + prop.rawValue * 3), size: size, label: animal.name)
                            }
                        }
                    }
                }
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A progress part at its natural size.
private struct ProgressSample: NSViewRepresentable {
    let style: BlockProgressView.Style
    let tally: TaskFlow.Tally

    func makeNSView(context: Context) -> BlockProgressView { BlockProgressView(style) }

    func updateNSView(_ view: BlockProgressView, context: Context) { view.show(tally) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BlockProgressView, context: Context) -> CGSize? {
        CGSize(width: nsView.naturalWidth, height: Metric.cardLine)
    }
}

/// A blocked count at its natural size.
private struct BlockedSample: NSViewRepresentable {
    let count: Int

    func makeNSView(context: Context) -> BlockedCountView { BlockedCountView() }

    func updateNSView(_ view: BlockedCountView, context: Context) { view.show(count, help: nil) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BlockedCountView, context: Context) -> CGSize? {
        CGSize(width: nsView.naturalWidth, height: Metric.cardLine)
    }
}

/// A time on its pill.
private struct TimeSample: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> TimePill { TimePill() }

    func updateNSView(_ view: TimePill, context: Context) { view.text = text }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TimePill, context: Context) -> CGSize? { nsView.intrinsicContentSize }
}
