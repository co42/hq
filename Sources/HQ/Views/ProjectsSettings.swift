import AppKit
import HQKit
import SwiftUI

/// Settings › Projects (DESIGN.md §15, T-863): the projects on the left, Default last, each with what names it; the
/// selected one on the right: its name, color, folders, repositories and what is in it now. + adds one, − deletes one.
struct ProjectsSettings: View {
    @Environment(AppModel.self) private var model
    @State private var selected: String?
    @State private var deleting: String?

    var body: some View {
        let rows = model.projectRows
        HStack(alignment: .top, spacing: Space.lg) {
            VStack(spacing: 0) {
                List(selection: $selected) {
                    ForEach(rows, id: \.key) { row in
                        ProjectListRow(row: row).tag(row.key)
                    }
                }
                .listStyle(.bordered)
                HStack(spacing: Space.sm) {
                    Button { add() } label: { Label("New Project", icon: .new).labelStyle(.iconOnly) }
                        .help("New Project")
                    Button { deleting = selected.map(model.projectName(ofKey:)) } label: { Label("Delete Project", icon: .remove).labelStyle(.iconOnly) }
                        .help("Delete Project…")
                        .disabled(selected == nil || selected == ProjectFilter.defaultKey)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(.top, Space.xs)
            }
            .frame(width: Metric.settingsProjectList)
            Form {
                if let key = selected ?? rows.first?.key {
                    ProjectDetail(key: key, rows: rows) { selected = $0 }
                        .id(key)
                }
            }
            .formStyle(.grouped)
        }
        .padding(Space.lg)
        .frame(width: Metric.settingsProjectsWidth, height: Metric.settingsProjectsHeight)
        .sheet(item: Binding(get: { deleting.map(DeletingProject.init) }, set: { deleting = $0?.name })) { item in
            DeleteProjectSheet(name: item.name) { target in
                model.deleteProject(item.name, into: target)
                selected = target.map(AppModel.projectKey) ?? ProjectFilter.defaultKey
            }
        }
        .onAppear { if selected == nil { selected = model.projectEditing.map(AppModel.projectKey) ?? rows.first?.key } }
        .onChange(of: model.projectEditing) { _, name in if let name { selected = AppModel.projectKey(name) } }
    }

    /// A new project, "New Project", then "New Project 2"…, selected to name it.
    private func add() {
        let names = Set(model.allProjects.map(AppModel.projectKey))
        let name = (1...).lazy.map { $0 == 1 ? "New Project" : "New Project \($0)" }.first { !names.contains(AppModel.projectKey($0)) } ?? "New Project"
        model.setLinks(name, folders: [])
        selected = AppModel.projectKey(name)
    }
}

private struct DeletingProject: Identifiable {
    let name: String
    var id: String { name }
}

/// A project in the list: its color, its name, and what names it.
private struct ProjectListRow: View {
    let row: AppModel.ProjectRow
    @Environment(AppModel.self) private var model

    var body: some View {
        let use = model.projectCounts(row.key)
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Circle()
                .fill(row.isDefault ? LabelColor.gray.base : model.labelColor(.project, row.name).base)
                .frame(width: Metric.labelDot, height: Metric.labelDot)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                Text(Self.summary(tasks: use.tasks, sessions: use.sessions))
                    .kitType(.meta)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    static func summary(tasks: Int, sessions: Int) -> String {
        var parts = ["\(tasks) task\(tasks == 1 ? "" : "s")"]
        if sessions > 0 { parts.append("\(sessions) session\(sessions == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }
}

/// The selected project: its name (Return renames; a name in use merges, asked first), color, folders, repositories.
private struct ProjectDetail: View {
    let key: String
    let rows: [AppModel.ProjectRow]
    let select: (String) -> Void
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var repo = ""
    @State private var merging: String?

    private var isDefault: Bool { key == ProjectFilter.defaultKey }
    private var project: String { model.projectName(ofKey: key) }

    var body: some View {
        let links = model.links(of: project)
        Section {
            TextField("Name", text: $name)
                .onSubmit { rename() }
            if !isDefault {
                Picker("Color", selection: Binding(get: { model.labelColor(.project, project) }, set: { model.setLabelColor($0, .project, project) })) {
                    ForEach(LabelColor.allCases) { color in Text(color.title).tag(color) }
                }
            }
        } footer: {
            if isDefault { Text("Everything that matches no other project.").foregroundStyle(.secondary) }
        }
        .onAppear { name = project }
        .confirmationDialog("Merge \(project) into \(merging ?? "")?", isPresented: Binding(get: { merging != nil }, set: { if !$0 { merging = nil } })) {
            Button("Merge") {
                if let merging { model.renameProject(project, to: merging); select(AppModel.projectKey(merging)) }
                merging = nil
            }
            Button("Cancel", role: .cancel) { name = project; merging = nil }
        } message: {
            Text("Its tasks, files, artifacts, sessions, folders and repositories join \(merging ?? ""). Undo puts them back.")
        }
        if !isDefault {
            Section("Folders") {
                ForEach(links.folders, id: \.self) { folder in
                    HStack(spacing: Space.sm) {
                        Text(folder).kitType(.key).lineLimit(1).truncationMode(.middle).help(folder)
                        Spacer()
                        if folder == links.folders.first { Text("Sessions start here").foregroundStyle(.secondary) }
                        if let other = model.otherProject(withFolder: folder, than: project) {
                            Text("Also in \(other)").foregroundStyle(Ink.needsYouText)
                        }
                        Button { model.setLinks(project, folders: links.folders.filter { $0 != folder }) } label: {
                            Label("Remove \(folder)", icon: .close).labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove this folder")
                    }
                }
                if let guess = model.guessedFolder(of: project), !links.folders.contains(guess) {
                    LabeledContent("\(guess), where its sessions ran") {
                        Button("Add") { model.setLinks(project, folders: links.folders + [guess]) }
                    }
                    .foregroundStyle(.secondary)
                }
                Button("Add Folder…") { chooseFolders(links.folders) }
            }
            Section("GitHub repositories") {
                ForEach(links.repos, id: \.self) { repo in
                    HStack {
                        Text(repo).kitType(.key)
                        Spacer()
                        Button { model.setLinks(project, repos: links.repos.filter { $0 != repo }) } label: {
                            Label("Remove \(repo)", icon: .close).labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove this repository")
                    }
                }
                HStack {
                    TextField("Repository", text: $repo, prompt: Text("owner/name or a GitHub link"))
                        .labelsHidden()
                        .onSubmit { addRepo(links.repos) }
                    Button("Add") { addRepo(links.repos) }
                        .disabled(AppModel.repoName(repo).isEmpty)
                }
            }
        }
        Section {
            Text(model.projectNowLine(key)).foregroundStyle(.secondary)
        }
    }

    private func rename() {
        let next = name.trimmingCharacters(in: .whitespaces)
        guard !next.isEmpty, next != project else { return name = project }
        if !isDefault, let taken = model.allProjects.first(where: { AppModel.projectKey($0) == AppModel.projectKey(next) && $0 != project }) {
            return merging = taken
        }
        model.renameProject(project, to: next)
        select(isDefault ? ProjectFilter.defaultKey : AppModel.projectKey(next))
    }

    private func addRepo(_ repos: [String]) {
        guard !AppModel.repoName(repo).isEmpty else { return }
        model.setLinks(project, repos: repos + [repo])
        repo = ""
    }

    private func chooseFolders(_ folders: [String]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Folders \(project)'s sessions run in"
        if panel.runModal() == .OK { model.setLinks(project, folders: folders + panel.urls.map(\.path)) }
    }
}

/// Delete asks where what names the project goes: Default, or another project (a merge).
private struct DeleteProjectSheet: View {
    let name: String
    let delete: (String?) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var target = ""

    var body: some View {
        let use = model.projectUse(name)
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Delete \(name)?").kitType(.titleStrong)
            Text("Its \(use.tasks) open task\(use.tasks == 1 ? "" : "s"), \(use.files) file\(use.files == 1 ? "" : "s"), \(use.artifacts) artifact\(use.artifacts == 1 ? "" : "s") and \(use.sessions) session\(use.sessions == 1 ? "" : "s") move to the project below. Its folders and repositories go with it. Undo puts it all back.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Move them to", selection: $target) {
                Text(model.defaultProjectName).tag("")
                ForEach(model.allProjects.filter { $0 != name }, id: \.self) { Text($0).tag($0) }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Delete", role: .destructive) {
                    delete(target.isEmpty ? nil : target)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: Metric.settingsWidth * 0.8)
    }
}

extension AppModel {
    /// What a project holds now, as the filter resolves it: open tasks and open sessions.
    func projectCounts(_ key: String) -> (tasks: Int, sessions: Int) {
        let lookup = ProjectLookup(self)
        return (tasks.count { $0.status != .done && lookup.task($0.id) == key }, gridSessions.count { lookup.session($0) == key })
    }

    /// Another project with the same folder, which matching then gives to the first by name.
    func otherProject(withFolder folder: String, than project: String) -> String? {
        allProjects.first { $0 != project && links(of: $0).folders.contains(folder) }
    }

    /// "Now in Registry: 31 open tasks · 4 sessions · 6 pull requests · 2 files · 1 artifact".
    func projectNowLine(_ key: String) -> String {
        let lookup = ProjectLookup(self)
        let tasks = tasks.count { $0.status != .done && lookup.task($0.id) == key }
        let sessions = gridSessions.count { lookup.session($0) == key }
        let prs = (github?.items ?? []).count { $0.kind == .pullRequest && ($0.state == .open || $0.state == .draft) && lookup.pullRequest($0) == key }
        let files = files.count { lookup.file($0) == key }, artifacts = artifacts.count { lookup.artifact($0) == key }
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        return "Now in \(projectName(ofKey: key)): " + [count(tasks, "open task"), count(sessions, "session"), count(prs, "pull request"),
                                                      count(files, "file"), count(artifacts, "artifact")].joined(separator: " · ")
    }
}
