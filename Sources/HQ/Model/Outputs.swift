import Foundation
import HQKit

extension AppModel {
    /// What a session made or linked: its files, artifacts and pull requests.
    func outputs(ofSession id: String) -> [ModalRoute] {
        let made: [ModalRoute] = files.filter { $0.sessions.contains(id) }.sorted { $0.modified > $1.modified }.map { .file($0.id) }
            + artifacts.filter { $0.session == id }.sorted { $0.published > $1.published }.map { .artifact($0.id) }
        return made + pullRequests(ofSession: id).map { .github($0.url) }
    }

    /// A task's files, artifacts, PRs and issues.
    func outputs(ofTask id: Int) -> [ModalRoute] {
        outputsIndex[id] ?? []
    }

    /// Files and artifacts the task made (newest first), its PRs and issues, its linked tasks. A PR shows on the task it's
    /// linked to, by the session that works on it (`hq task link`): never on every task its session is on (T-393).
    private var outputsIndex: [Int: [ModalRoute]] {
        // Read what it depends on, so views that show it follow changes.
        _ = (tasks.count, files.count, artifacts.count, github?.fetchedAt)
        if let outputsCache { return outputsCache }
        var index: [Int: [ModalRoute]] = [:]
        for file in files.sorted(by: { $0.modified > $1.modified }) {
            for task in file.tasks { index[task, default: []].append(.file(file.id)) }
        }
        for artifact in artifacts.sorted(by: { $0.published > $1.published }) {
            for task in artifact.tasks { index[task, default: []].append(.artifact(artifact.id)) }
        }
        var related: [Int: [Int]] = [:]
        for task in tasks {
            for other in task.related where other != task.id { related[task.id, default: []].append(other) }
        }
        for task in tasks {
            var urls = Set<String>()
            let github = task.links.map(\.absoluteString).filter(GitHubLinks.isItem).filter { urls.insert($0).inserted }
            var ids = Set<Int>()
            let linked = (related[task.id] ?? []).filter { taskIndex[$0] != nil && ids.insert($0).inserted }
            // Any other web page linked by hand (T-299).
            let web = task.links.map(\.absoluteString).filter { !GitHubLinks.isItem($0) && urls.insert($0).inserted }
            let routes = github.map { ModalRoute.github($0) } + web.map { SlackLink.isLink($0) ? ModalRoute.slack($0) : ModalRoute.web($0) }
                + linked.map { ModalRoute.task($0) }
            if !routes.isEmpty { index[task.id, default: []].append(contentsOf: routes) }
        }
        outputsCache = index
        return index
    }

    /// Tasks with something under their row: files, artifacts, PRs, issues or linked tasks.
    var tasksWithOutputs: Set<Int> { Set(outputsIndex.keys) }
}
