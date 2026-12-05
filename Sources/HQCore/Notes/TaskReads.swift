import AppKit
import HQKit

extension AppModel {
    // MARK: Reading tasks

    var taskTree: TaskTree {
        // Reading the tasks makes SwiftUI views that use the tree follow them.
        _ = tasks.count
        if let cached = treeCache, cached.version == tasksVersion { return cached.tree }
        let tree = TaskTree(tasks.map(\.node))
        treeCache = (tasksVersion, tree)
        return tree
    }

    func task(_ id: Int?) -> TaskItem? {
        guard let id else { return nil }
        if let index = taskIndex[id], tasks.indices.contains(index), tasks[index].id == id { return tasks[index] }
        return tasks.first { $0.id == id }
    }

    /// Projects some item names: pickers list allProjects.
    var projectsInUse: [String] { labelNames.projects }

    var allTags: [String] { labelNames.tags }

    /// The projects' and tags' names, until the tasks, files, artifacts, sessions or projects' links change.
    var labelNames: LabelNames {
        // What it reads, read here too: a view that asks for it redraws when one changes, the names cached or not.
        _ = (sessions.count, tasks.count, files.count, artifacts.count, settings.projectLinks.count)
        if let labelsCache { return labelsCache }
        let projects = tasks.compactMap(\.project) + files.compactMap(\.project) + artifacts.compactMap(\.project) + sessions.compactMap(\.project)
        let names = LabelNames(projects: projects, linked: settings.projectLinks.compactMap { link in link.value.name.map { (key: link.key, name: $0) } },
                               tags: tasks.flatMap(\.tags) + files.flatMap(\.tags) + artifacts.flatMap(\.tags))
        labelsCache = names
        return names
    }

    // MARK: Label colors

    enum LabelKind: String { case tag, project }

    func labelColor(_ kind: LabelKind, _ name: String) -> LabelColor {
        ownLabelColor(kind, name) ?? .automatic(name)
    }

    /// The color the user picked; nil while the name gives it.
    func ownLabelColor(_ kind: LabelKind, _ name: String) -> LabelColor? {
        settings.labelColors["\(kind.rawValue):\(name.lowercased())"].flatMap(LabelColor.init(stored:))
    }

    /// The user's pick; nil goes back to the color the name gives.
    func setLabelColor(_ color: LabelColor?, _ kind: LabelKind, _ name: String) {
        settings.labelColors["\(kind.rawValue):\(name.lowercased())"] = color?.rawValue
    }

    /// Colors picked before labels gave up their status hues (T-1005), stored again as the nearest hue left.
    func migrateLabelColors() {
        let migrated = settings.labelColors.mapValues { LabelColor(stored: $0)?.rawValue ?? $0 }
        guard migrated != settings.labelColors else { return }
        AppLog.write("label colors: \(migrated.filter { settings.labelColors[$0.key] != $0.value }.count) moved to the nearest label hue", to: "store.log")
        settings.labelColors = migrated
    }

    /// What `#word` in a title means: a status, an existing project, else a tag (T-220: `#bug` is a tag).
    enum TitleWord: Equatable { case status(TaskStatus), project(String), tag(String) }

    func titleWord(_ word: String) -> TitleWord {
        if let status = TaskStatus(rawValue: word.lowercased()) { return .status(status) }
        let key = Self.projectKey(word)
        if let project = allProjects.first(where: { Self.projectKey($0) == key }) { return .project(project) }
        return .tag(word)
    }

    /// Projects match `#word` without case, spaces or dashes: `#machineidentities`, `#machine-identities`.
    nonisolated static func projectKey(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The words to complete after `#` in a title: statuses, projects, tags.
    func titleCompletions(_ partial: String) -> [String] {
        let words = TaskStatus.allCases.map(\.rawValue) + allProjects.map { $0.replacingOccurrences(of: " ", with: "-") } + allTags
        var seen = Set<String>()
        return words.filter { word in
            (partial.isEmpty || word.lowercased().hasPrefix(partial.lowercased())) && word.lowercased() != partial.lowercased()
                && seen.insert(word.lowercased()).inserted
        }
    }
}

extension AppModel {
    /// The tasks with an open task (todo or doing) under them: the Done toggle never hides one.
    func openBelow() -> Set<Int> {
        let tree = taskTree
        var holding = Set<Int>()
        for task in tasks where task.status.isOpen { holding.formUnion(tree.ancestors(of: task.id)) }
        return holding
    }

    /// What the Backlog and Done toggles show at rest: a task the toggles hide goes with everything under it.
    func shows(_ id: Int, openBelow: Set<Int>) -> Bool {
        guard let task = self.task(id) else { return false }
        return !taskShow.hides(task.status, openBelow: openBelow.contains(id))
    }
}
