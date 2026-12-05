import AppKit
import HQKit
import SwiftUI

/// "Tasks · 14 open" with its search and toggles, over the outline's first row.
struct OutlineHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = OutlineSnapshot.projectKept(model)
        let tops = model.taskTree.top().filter { kept?.contains($0) != false }
        let open = tops.filter { model.task($0)?.status.isOpen == true }.count
        let searching = !OutlineSnapshot.searchWords(model).isEmpty
        // An open top-level task always shows: only a search or none open can leave the list empty.
        let shown = searching || open == 0 ? OutlineSnapshot.matches(model).count : open
        let count = searching ? "\(shown) of \(tops.count)" : "\(open) open"
        SectionHeader(title: PageSection.tasks.title, count: count, open: model.sectionOpen(.tasks), tile: PageSection.tasks.icon,
                      note: shown == 0 && !model.vaultLoading ? emptyNote : nil) {
            TaskSearch()
            TaskToggles()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    /// An empty list is its header's line (T-902): what the search found, or nothing open and a link to the backlog.
    private var emptyNote: SectionNote {
        let words = OutlineSnapshot.searchWords(model)
        if !words.isEmpty { return SectionNote(text: "No match for “\(words.joined(separator: " "))”") }
        if model.settings.projectFilter.isFiltering, OutlineSnapshot.projectKept(model)?.isEmpty == true, !model.tasks.isEmpty {
            return SectionNote(text: "Their projects are hidden", link: "Show All") { model.showAllProjects() }
        }
        let backlog = model.tasks.count { $0.status == .backlog }
        guard backlog > 0, !model.settings.showBacklog else { return SectionNote(text: "Nothing open") }
        return SectionNote(text: "Nothing open", link: "Show the backlog (\(backlog))") { model.settings.showBacklog = true }
    }
}

/// Tasks' header icons (2026-11-16, T-471): Backlog and Done show those tasks where they sit, each with its count at
/// every level; the Archive; New Task (T-772).
private struct TaskToggles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        let backlog = model.tasks.filter { $0.status == .backlog }.count
        let done = model.tasks.filter { $0.status == .done }.count
        Toggle(isOn: $settings.showBacklog) { HeaderIcon(icon: .showBacklog, count: backlog) }
            .help("Backlog: show the \(backlog) backlog tasks where they sit (⌃⌘B)")
            .uiTestAnchor("toggle:backlog")
        Toggle(isOn: $settings.showDone) { HeaderIcon(icon: .showDone, count: done) }
            .help("Done: show the \(done) done tasks where they sit")
            .uiTestAnchor("toggle:done")
        // The Archive (T-471): no count, it only grows. A menu on a click: show it, or archive every done story (T-537).
        Menu {
            Button("Show Archive") { model.openArchive() }
            Button("Archive All Done…") { model.archiveAllDone() }
        } label: { HeaderIcon(icon: .archive) }
            .help("Archive: show the stories done and put away (⇧⌘A), or archive every done one")
            .uiTestAnchor("archive-button")
        Button { model.beginTask(.todo) } label: { HeaderIcon(icon: .new) }
            .help("New Task: add a task at the top of the list (⌘N)")
            .uiTestAnchor("new-task-button")
    }
}

/// The list's own search: the tasks whose title, key, project or #tags have it, whatever their status, and their parents.
private struct TaskSearch: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HeaderSearch(prompt: "Search Tasks", text: $model.taskSearch)
            .help("Show the tasks whose title, key, project or tag has this, backlog and done ones too, and their parents (Escape clears)")
            .uiTestAnchor("search:tasks")
    }
}

/// Tasks (DESIGN.md §7): one outline, its header over the outline's first row so it pins as the other sections' do.
struct TasksSection: View {
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            TaskOutline(width: width)
            OutlineHeader()
                .frame(height: Metric.outlineHeaderBar)
        }
        .frame(width: width)
    }
}
