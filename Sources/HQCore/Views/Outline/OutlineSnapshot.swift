import AppKit
import HQKit
import SwiftUI

/// One row of the list: its header, a task, or the line while the vault loads.
enum OutlineRow: Hashable {
    case header
    case task(Int)
    case loading

    var task: Int? { if case .task(let id) = self { id } else { nil } }

    /// Header and loading rows span both columns.
    var spans: Bool {
        switch self {
        case .header, .loading: true
        case .task: false
        }
    }
}

/// What the list shows: children per parent, after the searches and the Backlog and Done toggles, and the same as the
/// flat rows the table shows, in order. Fold lives in the model alone: a folded task's subtasks have no rows.
struct OutlineSnapshot: Equatable {
    var children: [OutlineRow?: [OutlineRow]] = [:]
    /// The rows, in order: each parent followed by its shown children.
    private(set) var rows: [OutlineRow] = []
    /// Each row's index in `rows`.
    private(set) var index: [OutlineRow: Int] = [:]
    /// Each shown row's parent: `.header` for the list's top-level tasks, none for a task window's own subtasks.
    private(set) var parents: [OutlineRow: OutlineRow] = [:]

    static func == (a: Self, b: Self) -> Bool {
        a.children == b.children && a.expandable == b.expandable && a.foldable == b.foldable && a.stories == b.stories
    }

    /// The rows, their indexes and parents, from `children`.
    mutating func flatten() {
        rows = []
        index = [:]
        parents = [:]
        func visit(_ parent: OutlineRow?) {
            for child in children[parent] ?? [] {
                index[child] = rows.count
                rows.append(child)
                if let parent { parents[child] = parent }
                visit(child)
            }
        }
        visit(nil)
    }

    /// The row at an index, none past the ends.
    func row(at index: Int) -> OutlineRow? { rows.indices.contains(index) ? rows[index] : nil }

    /// Where a row sits among its parent's shown children.
    func slot(of row: OutlineRow) -> Int? { children(of: parents[row]).firstIndex(of: row) }
    /// It shows at least one task.
    var hasTasks: Bool { children.values.contains { $0.contains { if case .task = $0 { true } else { false } } } }
    /// Tasks with subtasks shown: the outline keeps them open.
    var expandable: Set<Int> = []
    /// Tasks with subtasks, shown or folded: their chevron shows.
    var foldable: Set<Int> = []
    /// Stories: top-level tasks with subtasks to show, folded or not, or their filter on. Their header has the filter
    /// button (2026-11-12); the other top-level tasks are one-line cards (2026-12-01, T-864).
    var stories: Set<Int> = []

    /// What the list's searches look for: the toolbar's and its own.
    static func searchWords(_ model: AppModel) -> [String] {
        [model.search, model.taskSearch].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// While a search runs: the tasks whose title, key, project or #tags have every word, whatever their status (hidden
    /// ones too, 2026-11-16), and their parents. Nil without a search. Kept per tasks' version and words: the header and
    /// the outline ask several times per keystroke.
    static func found(_ model: AppModel) -> Set<Int>? {
        let words = searchWords(model)
        guard !words.isEmpty else { return nil }
        let key = "\(model.tasksVersion)\u{1}\(words.joined(separator: "\u{1}"))"
        if let cached = model.foundCache, cached.key == key { return cached.found }
        let tree = model.taskTree
        var shown = Set<Int>()
        for id in tree.outline() {
            guard let task = model.task(id), words.allSatisfy({ word in
                task.searchText.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }) else { continue }
            shown.insert(id)
            shown.formUnion(tree.ancestors(of: id))
        }
        model.foundCache = (key, shown)
        return shown
    }

    /// The Projects filter (T-863): the tasks whose project shows, and their parents as context. Nil while every project
    /// shows. Kept per tasks' version; a new filter empties it.
    static func projectKept(_ model: AppModel) -> Set<Int>? {
        guard model.settings.projectFilter.isFiltering else { return nil }
        let key = "\(model.tasksVersion)"
        if let cached = model.projectKeptCache, cached.key == key { return cached.kept }
        let tree = model.taskTree, lookup = model.projectLookup, filter = model.settings.projectFilter
        var kept = Set<Int>()
        for task in model.tasks where filter.shows(lookup.task(task.id)) {
            kept.insert(task.id)
            kept.formUnion(tree.ancestors(of: task.id))
        }
        model.projectKeptCache = (key, kept)
        return kept
    }

    /// The top-level tasks the searches and the toggles show.
    static func matches(_ model: AppModel, found: Set<Int>?? = nil) -> [Int] {
        let kept = projectKept(model)
        let tops = model.taskTree.top().filter { kept?.contains($0) != false }
        if let found = found ?? Self.found(model) { return tops.filter(found.contains) }
        let open = model.openBelow()
        return tops.filter { model.shows($0, openBelow: open) }
    }

    /// `root`: that task's subtasks only, all of them, for its window.
    static func make(_ model: AppModel, root: Int? = nil) -> OutlineSnapshot {
        var snapshot = OutlineSnapshot()
        let tree = model.taskTree
        let flow = model.taskFlow
        // The Projects filter keeps the list's tasks only: a task's window shows all its subtasks.
        let kept = root == nil ? projectKept(model) : nil
        /// A task's shown subtasks: the toggles hide what they hide, a search the ones it didn't find, its story's filter the
        /// ones it doesn't keep; then its chevron shows them or not. A search shows all it found.
        func add(_ id: Int, shown: (Int) -> Bool, found: Set<Int>?, only: Set<Int>?) {
            let children = tree.children(of: id).filter { child in
                shown(child) && (found?.contains(child) ?? true) && (only?.contains(child) ?? true) && (kept?.contains(child) ?? true)
            }
            guard !children.isEmpty else { return }
            snapshot.foldable.insert(id)
            guard found != nil || model.settings.fold[id] != .hidden else { return }
            snapshot.expandable.insert(id)
            snapshot.children[.task(id)] = children.map { .task($0) }
            children.forEach { add($0, shown: shown, found: found, only: only) }
        }
        if let root {
            let kids = tree.children(of: root)
            kids.forEach { add($0, shown: { _ in true }, found: nil, only: nil) }
            snapshot.children[nil] = kids.map { .task($0) }
            snapshot.flatten()
            return snapshot
        }
        snapshot.children[nil] = [.header]
        let found = found(model)
        let open = found == nil ? model.openBelow() : []
        let shown: (Int) -> Bool = found == nil ? { model.shows($0, openBelow: open) } : { _ in true }
        let tops = model.settings.folded.contains(.tasks) ? [] : matches(model, found: found)
        for id in tops {
            // A story's filter, on, keeps only its tree's Blocked and doing tasks.
            let filtered = model.settings.storyFilter.contains(id) && !tree.children(of: id).isEmpty
            add(id, shown: shown, found: found, only: filtered ? flow.blockedOrDoing(under: id, in: tree) : nil)
            // On, a filter that keeps nothing leaves its story big, so the button that turns it off stays.
            if filtered || snapshot.foldable.contains(id) { snapshot.stories.insert(id) }
        }
        var rows = tops.map { OutlineRow.task($0) }
        if !model.settings.folded.contains(.tasks) {
            // An empty list is its header's line (T-902).
            if tops.isEmpty, model.vaultLoading { rows.append(.loading) }
        }
        snapshot.children[.header] = rows
        snapshot.flatten()
        return snapshot
    }

    func children(of parent: OutlineRow?) -> [OutlineRow] { children[parent] ?? [] }
}
