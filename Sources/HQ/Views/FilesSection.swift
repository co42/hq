import AppKit
import HQKit
import SwiftUI

/// Files and artifacts (DESIGN.md §6): notes on the left, published pages on the right, pinned first, newest next.
struct FilesSection: View {
    let width: CGFloat
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let fileLists = model.fileLists, artifactLists = model.artifactLists
        let files = fileLists.kept
        let artifacts = artifactLists.kept
        // At rest the cards count what they list, the put away left out for their foot (T-776, T-1040); a filter counts
        // against them all.
        let total = model.inShownProjects(model.files) { $0.file($1) }.count + model.inShownProjects(model.artifacts) { $0.artifact($1) }.count
        let filtered = model.filesFiltered
        // Both cards with nothing in them, put away or not: the header's line alone (T-902).
        let empty = files.isEmpty && artifacts.isEmpty && fileLists.away.isEmpty && artifactLists.away.isEmpty && !model.vaultLoading
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader(title: PageSection.files.title, count: filtered ? "\(files.count + artifacts.count) of \(total)" : "\(files.count + artifacts.count)",
                          open: model.sectionOpen(.files), tile: PageSection.files.icon, note: empty ? emptyNote(total: total) : nil) {
                HeaderSearch(prompt: "Search Files and Artifacts", text: $model.filesSearch)
                    .help("Show the files and artifacts whose title has this (Escape clears)")
                    .uiTestAnchor("search:files")
                Toggle(isOn: $model.pinnedOnly) { HeaderIcon(icon: model.pinnedOnly ? .pinned : .pin) }
                    .help("Pinned Only: show pinned files and artifacts only")
                    .accessibilityLabel("Pinned Only")
                Button { model.beginNewFile() } label: { HeaderIcon(icon: .new) }
                    .help("New File: write a note in the vault (⌃⌘N)")
                    .accessibilityLabel("New File")
                    .uiTestAnchor("new-file")
                Button { model.beginImport() } label: { HeaderIcon(icon: .importItem) }
                    .help("Import Artifact: add a claude.ai artifact by its link")
                    .accessibilityLabel("Import Artifact")
                    .uiTestAnchor("import-artifact")
            }
            if !model.folded.contains(.files), !empty {
                let layout = width >= Metric.prSideBySide
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: Metric.cardGap))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Metric.cardGap))
                layout {
                    ItemGroup(title: "Files", card: .files, routes: files.map { .file($0.id) }, total: filtered ? model.files.count : files.count,
                              filtered: filtered, empty: emptyText(kind: "files"),
                              archivedCard: .archivedFiles, archived: fileLists.away.map { .file($0.id) })
                    ItemGroup(title: "Artifacts", card: .artifacts, routes: artifacts.map { .artifact($0.id) },
                              total: filtered ? model.artifacts.count : artifacts.count,
                              filtered: filtered, empty: emptyText(kind: "artifacts"),
                              archivedCard: .archivedArtifacts, archived: artifactLists.away.map { .artifact($0.id) })
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func emptyNote(total: Int) -> SectionNote {
        if total == 0, model.projectFilter.isFiltering, !model.files.isEmpty || !model.artifacts.isEmpty {
            return SectionNote(text: "Their projects are hidden", link: "Show All") { model.showAllProjects() }
        }
        let words = [model.search, model.filesSearch].filter { !$0.isEmpty }.joined(separator: " ")
        if !words.isEmpty { return SectionNote(text: "No match for “\(words)”") }
        if model.pinnedOnly { return SectionNote(text: "Nothing pinned", link: "Show All") { model.pinnedOnly = false } }
        return SectionNote(text: "None yet", link: "New File…") { model.beginNewFile() }
    }

    private func emptyText(kind: String) -> String {
        let words = [model.search, model.filesSearch].filter { !$0.isEmpty }.joined(separator: " ")
        if !words.isEmpty { return "No match for “\(words)”." }
        if model.pinnedOnly { return "No pinned \(kind)." }
        return "No \(kind) yet."
    }
}

/// One of the two cards: its title and count, then its rows, five before "Show N More" (every one while a filter narrows
/// them); those whose tasks are all archived fold into its foot, "22 archived · Show", a group above it once shown (T-1040).
private struct ItemGroup: View {
    let title: String
    let card: RowCard
    let routes: [ModalRoute]
    let total: Int
    let filtered: Bool
    let empty: String
    /// The foot's group: the put away (T-776).
    let archivedCard: RowCard
    let archived: [ModalRoute]
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                Text(title).kitType(.titleStrong)
                Text(filtered ? "\(routes.count) of \(total)" : "\(total)").kitType(.meta).foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.md)
            .frame(height: Metric.boxRow + Space.xs, alignment: .center)
            if routes.isEmpty, card == .files, model.vaultLoading {
                LoadingLine(title: model.loadingTitle("files"))
                    .uiTestAnchor("files-loading")
                    .padding(.horizontal, Space.md)
                    .frame(height: Metric.boxRow, alignment: .top)
            } else if routes.isEmpty {
                // Every one put away: the foot line says how many.
                if archived.isEmpty {
                    Text(empty)
                        .kitType(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Space.md)
                        .frame(height: Metric.boxRow, alignment: .top)
                }
            } else {
                VStack(spacing: 0) {
                    rows(model.shown(routes, in: card), name: card.rawValue)
                    ShowMoreButton(card: card, count: routes.count)
                        .padding(.horizontal, PRCards.inset)
                }
                // The foot line's hairline, or the Archived label, follows as in the PR card.
                .padding(.bottom, archived.isEmpty ? Space.sm : 0)
            }
            if !archived.isEmpty {
                let open = model.expandedCards.contains(archivedCard)
                if open {
                    GroupLabel(title: "Archived", count: archived.count, color: Ink.quietMark, name: archivedCard.rawValue)
                    rows(archived, name: archivedCard.rawValue)
                }
                FootLine(rule: !routes.isEmpty || open) {
                    FootFold(words: "\(archived.count) archived", open: open, name: archivedCard.rawValue,
                             help: "Show the \(archivedCard.rows)s whose tasks are all archived", hide: "Fold them into this line") {
                        model.toggleExpanded(archivedCard)
                    }
                }
                .padding(.bottom, Space.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .surface()
        .uiTestAnchor("card:\(card.rawValue)")
    }

    private func rows(_ rows: [ModalRoute], name: String) -> some View {
        CardRows(count: rows.count, limit: PRCards.scrollsPast, rowHeight: Metric.itemRow, inset: PRCards.inset, name: name) {
            VStack(spacing: 0) {
                ForEach(rows, id: \.self) { route in
                    // Its maker given: a session's change redraws only the rows it made (T-891).
                    ItemRow(route: route, maker: model.maker(of: route))
                        .equatable()
                        .id(route.selectionKey)
                        .overlay(alignment: .bottom) { if route != rows.last { RowRule(inset: ItemRow.textInset) } }
                }
            }
        }
    }
}

/// A file or an artifact on one line, as a PR row without the kind tile (its card says the kind): its maker's face,
/// title with its project and tags; its date in the PR rows' date column (T-939) and a pin in their key column.
private struct ItemRow: View, Equatable {
    /// Where its text starts: the row's padding and the face.
    static var textInset: CGFloat { Space.sm + Metric.faceRow + Space.sm }

    let route: ModalRoute
    /// The session that made it.
    let maker: SessionItem?
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    /// Redrawn when its maker's face or name change, not at each of its tool calls.
    static func == (a: ItemRow, b: ItemRow) -> Bool { a.route == b.route && a.maker.map(SessionFace.Shown.init) == b.maker.map(SessionFace.Shown.init) }

    var body: some View {
        let _ = PerfCount.count("item row body")
        let item = model.listed(route)
        HStack(spacing: Space.sm) {
            Group {
                if let maker { SessionFace(maker, size: Metric.faceRow, badged: false) } else { FaceStack(sessions: [], size: Metric.faceRow) }
            }
            .frame(width: Metric.faceRow, height: Metric.faceRow)
            .uiTestAnchor("file-face:\(route.selectionKey)")
            HStack(spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    ReminderMark(route: route)
                    Text(model.title(of: route))
                        .kitType(.title)
                        .lineLimit(1)
                }
                HStack(spacing: Space.xs) {
                    ProjectPicker(project: item.project, iconOnly: true) { model.setProject(of: route, $0) }
                    ForEach(item.tags.prefix(2), id: \.self) { tag in
                        LabelChip(text: tag, color: model.labelColor(.tag, tag), icon: .tag)
                    }
                }
                .fixedSize()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ItemDate(what: route.isFile ? "Changed" : "Published", date: item.date)
                .uiTestAnchor("date:\(route.selectionKey)")
            Button(item.pinned ? "Unpin" : "Pin", icon: item.pinned ? .pinned : .pin) { model.setPinned(route, !item.pinned) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(item.pinned ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: Metric.rowAction, height: Metric.rowAction)
                .hoverPlate(.chip)
                .opacity(item.pinned || hovering ? 1 : 0)
                .help(item.pinned ? "Unpin" : "Pin to the top")
                .frame(width: Metric.rowKey, alignment: .trailing)
        }
        .padding(.horizontal, Space.sm)
        .frame(height: Metric.itemRow)
        .background(hovering ? Ink.hoverFill : Color.clear, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .selectOpen(route.selectionKey, in: .files) { model.open(route) }
        .onDrag { DragItem.provider(route, line: model.line(of: route)) }
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .help(maker.map { "\(model.title(of: route))\n\($0.name)" } ?? model.title(of: route))
        .contextMenu { OutputMenu(route: route) }
        .menuPicks()
        .uiTestAnchor("item:\(route.selectionKey)")
    }


}

extension ModalRoute {
    var isFile: Bool { if case .file = self { true } else { false } }
}

extension AppModel {
    /// The page's search, the section's or Pinned Only narrows Files and Artifacts.
    var filesFiltered: Bool { !search.isEmpty || !filesSearch.isEmpty || pinnedOnly }

    /// New File… (⌃⌘N): its own small sheet, over what's open, as New Task….
    func beginNewFile() {
        guard modal != .newFile else { return }
        showWindow()
        open(.newFile, push: modal != nil)
    }

    /// File › Import Artifact…: its own small sheet, over what's open.
    func beginImport() {
        guard modal != .importArtifact else { return }
        showWindow()
        open(.importArtifact, push: modal != nil)
    }

    /// A new note by its title, opened in its modal to write in: over the item New File… was asked from, else from the page,
    /// its row selected there.
    func newFile(title: String) {
        guard let file = addFile(title: title, project: shownProject) else { return }
        pinnedOnly = false
        filesSearch = ""
        if modal == nil { show(onPage: .file(file.id)) }
        open(.file(file.id), push: modal != nil)
        beginFileEdit(file.id)
    }

    /// An artifact Import Artifact… added: from the page, its row selected and in view.
    func show(imported artifact: ArtifactItem) {
        guard modal == nil else { return }
        pinnedOnly = pinnedOnly && artifact.pinned
        show(onPage: .artifact(artifact.id))
    }

    /// A file's or an artifact's row selected: Files and Artifacts unfolds and the page brings the row into view.
    private func show(onPage route: ModalRoute) {
        folded.remove(.files)
        selectedItem = route.selectionKey
        selectSection(.files)
        scrollTarget = route.selectionKey
    }

    /// A claude.ai artifact's link, without its share key and fragment; nil for anything else.
    nonisolated static func artifactURL(_ raw: String) -> URL? {
        guard var parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), parts.scheme == "https",
              parts.host == "claude.ai", parts.path.contains("/artifact/") else { return nil }
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    /// Adds an artifact HQ didn't capture; the same link again renames it, dates it and links the task.
    @discardableResult
    func importArtifact(_ url: URL, title: String, published: Date? = nil, task: Int? = nil) -> ArtifactItem {
        if let index = artifacts.firstIndex(where: { $0.id == url }) {
            if !title.isEmpty { artifacts[index].title = title }
            if let published { artifacts[index].published = published }
            if let task, !artifacts[index].tasks.contains(task) { artifacts[index].tasks.append(task) }
            return artifacts[index]
        }
        var artifact = ArtifactItem(id: url, title: title.isEmpty ? url.lastPathComponent : title, session: nil,
                                    published: published ?? .now, tasks: task.map { [$0] } ?? [])
        artifact.project = project(ofTask: task)
        artifacts.append(artifact)
        adoptArtifactLinks(only: [url])
        return artifacts.first { $0.id == url } ?? artifact
    }

    /// What a file's or an artifact's row shows.
    struct ListedItem {
        var project: String?
        var tags: [String] = []
        var pinned = false
        var date = Date.distantPast
    }

    func listed(_ route: ModalRoute) -> ListedItem {
        switch route {
        case .file(let id):
            guard let file = file(id) else { return ListedItem() }
            return ListedItem(project: file.project, tags: file.tags, pinned: file.pinned, date: file.modified)
        case .artifact(let url):
            guard let artifact = artifacts.first(where: { $0.id == url }) else { return ListedItem() }
            return ListedItem(project: artifact.project, tags: artifact.tags, pinned: artifact.pinned, date: artifact.published)
        default:
            return ListedItem()
        }
    }

    /// Files for the section: pinned first, then the newest; the searches and Pinned Only apply, and the put away leave.
    var listedFiles: [FileItem] { fileLists.kept }

    var listedArtifacts: [ArtifactItem] { artifactLists.kept }

    /// A card's files, the searches and Pinned Only applied: those it lists, and those put away, which its foot shows (T-1040).
    var fileLists: (kept: [FileItem], away: [FileItem]) {
        let away = putAway
        let items = inShownProjects(files) { $0.file($1) }.filter { (!pinnedOnly || $0.pinned) && (search.isEmpty || $0.searchText.localizedStandardContains(search))
            && (filesSearch.isEmpty || $0.title.localizedStandardContains(filesSearch)) }
            .sorted { ($0.pinned ? 1 : 0, $0.modified) > ($1.pinned ? 1 : 0, $1.modified) }
        return (items.filter { !away($0.tasks, $0.pinned) }, items.filter { away($0.tasks, $0.pinned) })
    }

    var artifactLists: (kept: [ArtifactItem], away: [ArtifactItem]) {
        let away = putAway
        let items = inShownProjects(artifacts) { $0.artifact($1) }.filter { (!pinnedOnly || $0.pinned) && (search.isEmpty || $0.searchText.localizedStandardContains(search))
            && (filesSearch.isEmpty || $0.title.localizedStandardContains(filesSearch)) }
            .sorted { ($0.pinned ? 1 : 0, $0.published) > ($1.pinned ? 1 : 0, $1.published) }
        return (items.filter { !away($0.tasks, $0.pinned) }, items.filter { away($0.tasks, $0.pinned) })
    }

    /// Put away (T-776): a file or an artifact whose tasks have all left the list, archived or deleted, leaves the card's
    /// rows for its foot, "22 archived · Show" (T-1040). Pinned ones and ones with no task stay; a search finds every one;
    /// nothing leaves before the vault's first read.
    var putAway: (_ tasks: [Int], _ pinned: Bool) -> Bool {
        guard search.isEmpty, filesSearch.isEmpty, !vaultLoading else { return { _, _ in false } }
        let listed = Set(tasks.map(\.id))
        return { ids, pinned in !pinned && !ids.isEmpty && !ids.contains(where: listed.contains) }
    }

    func setProject(of route: ModalRoute, _ project: String?) {
        switch route {
        case .file(let id): setFileLabels(id, project: .some(project))
        case .artifact(let url): setArtifactLabels(url, project: .some(project))
        default: break
        }
    }

    func setPinned(_ route: ModalRoute, _ pinned: Bool) {
        switch route {
        case .file(let id): setFileLabels(id, pinned: pinned)
        case .artifact(let url): setArtifactLabels(url, pinned: pinned)
        default: break
        }
    }
}
