import Foundation
import HQKit

extension AgentCommands {
    static let projects: [AgentCommand] = [
        AgentCommand(name: "project edit", summary: "Set a project's folders (the first where its sessions start) and GitHub repositories, or rename it (a name in use merges it into that project). Names a new project too.",
                     params: [.init(name: "project", required: true, positional: true, help: "its name, as on tasks"),
                              .init(name: "folder", list: true, help: "its folders, comma separated, the first where its sessions start; empty clears them"),
                              .init(name: "add-folder", list: true, help: "folders to add"),
                              .init(name: "remove-folder", list: true, help: "folders to remove"),
                              .init(name: "repo", list: true, help: "its GitHub repositories, owner/name, comma separated; empty clears them"),
                              .init(name: "add-repo", list: true, help: "repositories to add"),
                              .init(name: "remove-repo", list: true, help: "repositories to remove"),
                              .init(name: "rename", help: "its new name: every task, file, artifact and session that names it, archived tasks too; one in use merges")],
                     example: "hq project edit Registry --add-folder ~/code/registry-bench --add-repo acme/image-sync", output: "{name, openTasks, folder, folders | folderGuess, repos, hidden}") { args, model in
            try editProjectCommand(args, model)
        },
        AgentCommand(name: "project delete", summary: "Delete a project: what names it moves to --into, else to Default; its folders and repositories go. Only when the user asks.",
                     params: [.init(name: "project", required: true, positional: true, help: "its name"),
                              .init(name: "into", help: "the project what names it moves to (default: none, Default)"),
                              .init(name: "yes", kind: .boolean, help: "delete it; without: what would move")],
                     example: "hq project delete Jobs --into Workloads --yes", output: projectsOutput + "; without --yes {wouldDelete, text}") { args, model in
            try deleteProjectCommand(args, model)
        },
        AgentCommand(name: "project show", summary: "Show projects on HQ's page again (the Projects menu), or every one with --all: only when the user asks.",
                     params: [.init(name: "projects", positional: true, list: true, help: "project names, comma separated; Default for what matches no project"),
                              .init(name: "all", kind: .boolean, help: "every project")],
                     example: "hq project show Registry", output: projectsOutput) { args, model in
            if try args.bool("all") == true { model.showAllProjects() } else {
                for key in try projectKeys(args, model) where !model.projectFilter.shows(key) { model.toggleProject(key) }
            }
            return projectsJSON(model)
        },
        AgentCommand(name: "project hide", summary: "Hide projects from HQ's page, its reminders and banners (the Projects menu): only when the user asks.",
                     params: [.init(name: "projects", required: true, positional: true, list: true, help: "project names, comma separated; Default for what matches no project")],
                     example: "hq project hide Jobs,Default", output: projectsOutput) { args, model in
            for key in try projectKeys(args, model) where model.projectFilter.shows(key) { model.toggleProject(key) }
            return projectsJSON(model)
        },
        AgentCommand(name: "project only", summary: "Show only these projects on HQ's page (Only in the Projects filter): only when the user asks.",
                     params: [.init(name: "projects", required: true, positional: true, list: true, help: "project names, comma separated; Default for what matches no project")],
                     example: "hq project only HQ,Registry", output: projectsOutput) { args, model in
            model.projectFilter = ProjectFilter.only(Set(try projectKeys(args, model))).normalized(among: model.projectFilterKeys)
            return projectsJSON(model)
        },
    ]

    static let projectsOutput = "{projects: [{name, openTasks, folder | folderGuess, repos, hidden, default}]}"

    /// The projects `project show|hide|only` names, as the filter's keys; a name HQ doesn't know is refused.
    static func projectKeys(_ args: Args, _ model: AppModel) throws -> [String] {
        let names = (args.string("projects") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !names.isEmpty else { throw AgentError.usage("name a project, or Default") }
        return try names.map { name in
            guard let key = model.projectKey(named: name) else {
                throw AgentError.notFound("no project \(name): \(model.projectRows.map(\.name).joined(separator: ", "))")
            }
            return key
        }
    }

    static func projectsJSON(_ model: AppModel) -> JSONObject { ["projects": model.projectsListJSON] }

    static func editProjectCommand(_ args: Args, _ model: AppModel) throws -> Any {
        var name = try args.required("project").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw AgentError.usage("a project needs a name") }
        if let known = model.allProjects.first(where: { AppModel.projectKey($0) == AppModel.projectKey(name) }) { name = known }
        func list(_ key: String) -> [String]? {
            args.string(key).map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        }
        func folders(_ key: String) throws -> [String]? {
            guard let paths = list(key)?.map({ ($0 as NSString).expandingTildeInPath }) else { return nil }
            for path in paths {
                var directory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &directory), directory.boolValue else { throw AgentError.usage("no folder at \(path)") }
            }
            return paths.map { ($0 as NSString).abbreviatingWithTildeInPath }
        }
        func repos(_ key: String) throws -> [String]? {
            guard let names = list(key) else { return nil }
            if let bad = names.first(where: { GitHubRef.repository($0) == nil }) { throw AgentError.usage("\(bad) isn't owner/name") }
            return names.compactMap(GitHubRef.repository)
        }
        let links = model.links(of: name)
        var nextFolders = try folders("folder") ?? links.folders
        nextFolders += try folders("add-folder") ?? []
        let dropFolders = (list("remove-folder") ?? []).map { (($0 as NSString).expandingTildeInPath as NSString).abbreviatingWithTildeInPath }
        nextFolders.removeAll { dropFolders.contains($0) }
        var nextRepos = try repos("repo") ?? links.repos
        nextRepos += try repos("add-repo") ?? []
        let dropRepos = try repos("remove-repo") ?? []
        nextRepos.removeAll { repo in dropRepos.contains { $0.caseInsensitiveCompare(repo) == .orderedSame } }
        model.setLinks(name, folders: nextFolders, repos: nextRepos)
        if let rename = args.string("rename")?.trimmingCharacters(in: .whitespaces), !rename.isEmpty, rename != name {
            model.renameProject(name, to: rename)
            name = model.allProjects.first { AppModel.projectKey($0) == AppModel.projectKey(rename) } ?? rename
        }
        return model.projectJSON(name)
    }

    static func deleteProjectCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let ref = try args.required("project").trimmingCharacters(in: .whitespaces)
        guard let name = model.allProjects.first(where: { AppModel.projectKey($0) == AppModel.projectKey(ref) }) else {
            throw AgentError.notFound("no project \(ref): \(model.allProjects.joined(separator: ", "))")
        }
        let into = try args.string("into").map { ref in
            guard let target = model.allProjects.first(where: { AppModel.projectKey($0) == AppModel.projectKey(ref) && $0 != name }) else {
                throw AgentError.notFound("no other project \(ref) to move to")
            }
            return target
        }
        let text = "\(model.projectUseText(name)) move to \(into ?? model.defaultProjectName)"
        guard args.confirmed else { return ["wouldDelete": name, "text": "Would delete \(name): \(text). Again with --yes to delete."] }
        model.deleteProject(name, into: into)
        return projectsJSON(model)
    }
}
