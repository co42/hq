import AppKit
import HQKit
import SwiftUI

/// The Archive (DESIGN.md §8, T-471): a big search field with the keyboard, then a card per archived story, the newest
/// archived first, under This Week, Last Week and the months; what's under a story that the search found shows under
/// its card. Unarchive and More float over a card on hover and while it's selected, as a notification's actions do.
struct ArchiveView: View {
    @Environment(AppModel.self) private var model
    @State private var limit = ArchiveView.page
    @State private var slow = false
    @State private var found = Found()

    /// Stories shown before Show More: the page stays light with any Archive.
    static let page = 50

    private var selected: Int? {
        get { model.archiveSelection }
        nonmutating set { model.archiveSelection = newValue }
    }

    var body: some View {
        @Bindable var model = model
        let shown = model.archiveShown
        let matches = found.matches(shown?.searcher, model.archiveQuery)
        let visible = Array(matches.prefix(limit))
        ScrollViewReader { proxy in
            ModalPage {
                field(count: shown?.searcher.count, found: matches.count)
                if shown == nil {
                    if slow { LoadingLine(title: "Loading the archive…").uiTestAnchor("archive-loading") }
                } else if shown?.searcher.count == 0 {
                    AllClear(title: "Nothing archived yet", icon: .archive,
                             line: "Archive (⌃⌘A) puts a story here; Archive All Done takes every done one.")
                        .surface()
                        .uiTestAnchor("archive-empty")
                } else if matches.isEmpty {
                    AllClear(title: "No archived task has “\(model.archiveQuery.trimmingCharacters(in: .whitespaces))”", icon: .search)
                        .surface()
                        .uiTestAnchor("archive-none")
                } else {
                    // One lazy stack: only the cards on screen are made, and a card keeps its view when a search moves it.
                    LazyVStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(Array(groups(visible).enumerated()), id: \.element.title) { place, group in
                            Section {
                                ForEach(group.matches, id: \.story.id) { match in
                                    ArchiveCard(match: match, query: model.archiveQuery, selected: selected == match.story.id)
                                        .simultaneousGesture(TapGesture().onEnded { selected = match.story.id })
                                }
                            } header: {
                                Text("\(group.title) · \(group.matches.count)").kitType(.groupLabel).foregroundStyle(.secondary)
                                    .padding(.top, place == 0 ? 0 : Space.xl - Space.sm)
                            }
                        }
                    }
                    if matches.count > visible.count {
                        Button("Show \(min(Self.page, matches.count - visible.count)) More") { limit += Self.page }
                            .buttonStyle(.borderless)
                            .kitType(.callout)
                            .uiTestAnchor("archive-more")
                    }
                }
            }
            .onChange(of: model.archiveQuery) {
                limit = Self.page
                selectFirst()
            }
            // Results in, or a story gone: a selection that isn't among them goes to the first found.
            .onChange(of: model.archiveShown?.searcher.id) {
                if let id = selected, visibleNow.contains(where: { $0.story.id == id }) { return }
                selectFirst()
            }
            .onChange(of: selected) { if let id = selected { proxy.scrollTo(id, anchor: nil) } }
        }
        .onAppear {
            model.loadArchive()
            if selected == nil { selectFirst() }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.2))
                slow = true
            }
        }
        .preference(key: OwnsEscape.self, value: true)
    }

    /// The stories shown now, for the keys.
    private var visibleNow: [ArchiveIndex.Match] {
        Array(found.matches(model.archiveShown?.searcher, model.archiveQuery).prefix(limit))
    }

    /// The last search's results: a keystroke searches once, however often the page redraws.
    private final class Found {
        private var searcher: ArchiveIndex.Searcher?
        private var query: String?
        private var last: [ArchiveIndex.Match] = []

        func matches(_ searcher: ArchiveIndex.Searcher?, _ query: String) -> [ArchiveIndex.Match] {
            guard let searcher else { return [] }
            if query != self.query || searcher.id != self.searcher?.id {
                last = searcher.search(query)
                self.query = query
                self.searcher = searcher
            }
            return last
        }
    }

    /// The big search field, the keyboard in it: every word, in a story or a task under it.
    private func field(count: Int?, found: Int) -> some View {
        @Bindable var model = model
        return HStack(spacing: Space.sm) {
            KitIcon.search.image.foregroundStyle(.secondary)
            // Quick Open's field: ↑ ↓ move the selection, Return opens, Escape clears, then closes.
            QuickOpenField(text: $model.archiveQuery, prompt: count.flatMap { $0 > 0 ? "Search \($0) archived \($0 == 1 ? "story" : "stories")" : nil } ?? "Search the Archive") { command in
                switch command {
                case .up: move(-1, in: visibleNow)
                case .down: move(1, in: visibleNow)
                case .open, .show: openSelected()
                case .tab: break
                case .cancel: if model.archiveQuery.isEmpty { model.closeModal() } else { model.archiveQuery = "" }
                }
            }
            .uiTestAnchor("archive-search")
            Text(model.archiveQuery.isEmpty ? "titles, keys, projects, #tags" : "\(found) of \(count ?? 0)")
                .kitType(.meta)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, Space.md)
        .frame(height: Metric.archiveField)
        .surface(radius: Radius.row)
    }

    private struct Group {
        var title: String
        var matches: [ArchiveIndex.Match]
    }

    /// By when each was archived: This Week, Last Week, then each month; each title made once.
    private func groups(_ matches: [ArchiveIndex.Match]) -> [Group] {
        var groups: [Group] = []
        var last: ArchiveIndex.Group?
        let calendar = Calendar.current
        for match in matches {
            let group = ArchiveIndex.group(match.story.archived, now: model.now, calendar: calendar)
            if group == last, !groups.isEmpty {
                groups[groups.count - 1].matches.append(match)
                continue
            }
            last = group
            let title = switch group {
            case .thisWeek: "This Week"
            case .lastWeek: "Last Week"
            case .month: match.story.archived.formatted(.dateTime.month(.wide).year())
            }
            groups.append(Group(title: title, matches: [match]))
        }
        return groups
    }

    /// A typed search selects the first story it finds, for Return.
    private func selectFirst() {
        selected = model.archiveQuery.isEmpty ? nil : found.matches(model.archiveShown?.searcher, model.archiveQuery).first?.story.id
    }

    private func move(_ step: Int, in visible: [ArchiveIndex.Match]) {
        let ids = visible.map(\.story.id)
        guard !ids.isEmpty else { return }
        guard let current = selected, let index = ids.firstIndex(of: current) else {
            selected = step > 0 ? ids.first : ids.last
            return
        }
        selected = ids[min(max(index + step, 0), ids.count - 1)]
    }

    private func openSelected() {
        guard let id = selected else { return }
        model.open(.archivedTask(id), push: true)
    }
}

/// One archived story: its glyph, key, title, project and tags; how many tasks under it and the day it was done, where
/// Unarchive and More float on hover; the tasks under it the search found, three, then how many more.
private struct ArchiveCard: View {
    let match: ArchiveIndex.Match
    let query: String
    let selected: Bool
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let story = match.story
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.sm) {
                TaskGlyph(status: story.status)
                KeyLabel(key: story.key)
                Text(story.title).kitType(.body).lineLimit(1).truncationMode(.tail)
                if let project = story.project { LabelChip(text: project, color: model.labelColor(.project, project), icon: .project) }
                ForEach(story.tags.prefix(2), id: \.self) { tag in LabelChip(text: tag, color: model.labelColor(.tag, tag), icon: .tag) }
                Spacer(minLength: Space.sm)
                HStack(spacing: Space.md) {
                    if match.count > 0 { Text("\(match.count) \(match.count == 1 ? "task" : "tasks")") }
                    Text(story.done.map { "Done \($0.formatted(.dateTime.day().month(.abbreviated)))" }
                         ?? "Archived \(story.archived.formatted(.dateTime.day().month(.abbreviated)))")
                }
                .kitType(.meta)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .opacity(hovering || selected ? 0 : 1)
            }
            ForEach(match.under.prefix(3), id: \.id) { task in
                HStack(spacing: Space.sm) {
                    TaskGlyph(status: task.status).scaleEffect(0.85)
                    KeyLabel(key: task.key)
                    Text(task.title).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.leading, Metric.glyphSlot + Space.sm)
            }
            if match.under.count > 3 {
                Text("+\(match.under.count - 3) more").kitType(.meta).foregroundStyle(.tertiary)
                    .padding(.leading, Metric.glyphSlot + Space.sm)
            }
        }
        .listCard(selected: selected, active: true)
        .overlay(alignment: .topTrailing) {
            if hovering || selected { actions.padding(.top, Space.xs).padding(.trailing, Space.xs) }
        }
        .onHover { hovering = $0 }
        .opensOnDoubleClick { model.open(.archivedTask(story.id), push: true) } // the Archive's cards keep their own selection
        .contextMenu { ArchivedMenu(id: match.story.id) }
        .help("\(story.key) \(story.title)")
        .uiTestAnchor("archived:\(story.id)")
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button("Unarchive", icon: .unarchive) { model.unarchiveFromWindow(match.story.id) }
                .labelStyle(.titleAndIcon)
                .padding(.horizontal, Space.xs)
                .frame(height: Metric.rowAction)
                .help("Bring it back to Tasks, at the end of the list (⌃⌘A)")
                .uiTestAnchor("unarchive:\(match.story.id)")
            Menu { ArchivedMenu(id: match.story.id) } label: { Label("More", icon: .more) }
                .labelStyle(.iconOnly)
                .menuIndicator(.hidden)
                .fixedSize()
                .frame(width: Metric.rowAction, height: Metric.rowAction)
                .help("More")
        }
        .buttonStyle(.borderless)
        .kitType(.meta)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.xs)
        .surface(radius: Radius.control, lifted: true, solid: true)
    }

}

/// An archived task's window (T-471, T-525): a task's, read only. Its description is read from its note when it opens.
struct ArchivedTaskView: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let index = model.archiveShown?.index
        if let entry = index?.entry(id) {
            // As a task's window, part for part (T-525): its place line, glyph and title, project and tags, then the groups in
            // the same order; read only, Unarchive in the header.
            ModalPage {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.xs) {
                        let parent = entry.parent.flatMap { index?.entry($0) }
                        KeyLabel(key: entry.key)
                        if let parent {
                            Text("Subtask of").padding(.leading, Space.xs)
                            KeyLabel(key: parent.key)
                            Button(parent.title) { model.open(.archivedTask(parent.id), push: true) }
                                .buttonStyle(.link)
                                .lineLimit(1)
                                .help("Open \(parent.key)")
                        }
                    }
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        TaskGlyph(status: entry.status).scaleEffect(1.25)
                        Text(entry.title).kitType(.pageTitle).textSelection(.enabled)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                    if entry.project != nil || !entry.tags.isEmpty {
                        HStack(spacing: Space.xs) {
                            if let project = entry.project { LabelChip(text: project, color: model.labelColor(.project, project), icon: .project) }
                            ForEach(entry.tags, id: \.self) { tag in LabelChip(text: tag, color: model.labelColor(.tag, tag), icon: .tag) }
                        }
                    }
                    Label("Archived \(entry.archived.formatted(.dateTime.day().month(.wide)))"
                          + (entry.done.map { " · done \($0.formatted(.dateTime.day().month(.wide)))" } ?? ""), icon: .archive)
                        .kitType(.meta)
                        .foregroundStyle(.secondary)
                }
                ModalGroup(title: "Description") {
                    // Read only, on the description's card (T-469 item 8).
                    let note = model.archiveShown?.notes[id]
                    MarkdownSurface(text: note?.body ?? "", look: .compact, loading: note == nil ? "Loading the task…" : nil, placeholder: "No description.")
                }
                let under = (index?.entries ?? []).filter { $0.parent == id && $0.root == entry.root }.sorted { $0.id < $1.id }
                if !under.isEmpty {
                    ModalGroup(title: "Subtasks") {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(under, id: \.id) { task in ArchivedSubtaskCard(entry: task, count: (index?.entries ?? []).count { $0.parent == task.id }) }
                        }
                    }
                }
                if let links = model.archiveShown?.notes[id]?.links, !links.isEmpty {
                    ModalGroup(title: "Links") {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(links, id: \.self) { link in Link(link.absoluteString, destination: link).lineLimit(1).truncationMode(.middle) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Metric.cardPadding)
                        .surface()
                    }
                }
            }
            .onAppear { model.loadArchivedNote(id) }
            .uiTestAnchor("archived-task:\(id)")
        } else if model.archiveShown == nil {
            LoadingLine(title: "Loading the archive…").padding(Space.xxl).onAppear { model.loadArchive() }
        } else {
            ContentUnavailableView("This Item Is Gone", icon: .trash)
        }
    }
}

/// A task under an archived one, read only, in the outline's card look: its glyph, key, title and how many tasks under it;
/// a click opens it over this window.
private struct ArchivedSubtaskCard: View {
    let entry: ArchiveIndex.Entry
    let count: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.open(.archivedTask(entry.id), push: true) } label: {
            HStack(spacing: Space.sm) {
                TaskGlyph(status: entry.status)
                KeyLabel(key: entry.key)
                Text(entry.title).kitType(.title).foregroundStyle(entry.status == .done ? .secondary : .primary).multilineTextAlignment(.leading)
                Spacer(minLength: Space.sm)
                if count > 0 { Text("\(count) \(count == 1 ? "task" : "tasks")").kitType(.meta).foregroundStyle(.secondary).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .listCard(selected: false, active: false)
        }
        .buttonStyle(.plain)
        .help("Open \(entry.key)")
        .uiTestAnchor("archived-subtask:\(entry.id)")
    }
}

/// An archived task's actions, read only: Copy, Unarchive (its story, for a task under one), prominent, then ⋯.
struct ArchivedTaskActions: View {
    let id: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let story = model.archiveShown?.index.entry(id)?.root ?? id
        CopyItemButton(route: .archivedTask(id))
        Button(story == id ? "Unarchive" : "Unarchive T-\(story)", icon: .unarchive) { model.unarchiveFromWindow(story) }
            .labelStyle(.titleAndIcon)
            .mainButton()
            .help("Bring it back to Tasks, at the end of the list (⌃⌘A)")
            .uiTestAnchor("unarchive-task")
        ModalMore(anchor: "archived-more") { ArchivedMenu(id: id) }
    }
}
