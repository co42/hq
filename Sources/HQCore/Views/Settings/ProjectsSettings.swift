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
                .fill(model.projectColor(row).base)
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
    /// The name the field started from: what a rename renames, the selection having moved on by the time it leaves.
    @State private var base = ""
    @FocusState private var typing: Bool
    @State private var repo = ""
    @State private var merging: String?

    private var isDefault: Bool { key == ProjectFilter.defaultKey }
    private var project: String { model.projectName(ofKey: key) }

    var body: some View {
        let links = model.links(of: project)
        Section {
            TextField("Name", text: $name)
                .focused($typing)
                .onSubmit { rename() }
                .onChange(of: typing) { if !typing { rename() } }
            if !isDefault {
                Picker("Color", selection: Binding(get: { model.ownLabelColor(.project, project) }, set: { model.setLabelColor($0, .project, project) })) {
                    Text("Automatic").tag(LabelColor?.none)
                    Divider()
                    ForEach(LabelColor.allCases) { color in color.menuLabel.tag(Optional(color)) }
                }
            }
        } footer: {
            if isDefault { Text("Everything that matches no other project.").foregroundStyle(.secondary) }
        }
        .onAppear { (name, base) = (project, project) }
        // Leaving for another project or closing Settings keeps the name typed, as leaving the field does (T-1067).
        .onDisappear { rename(selecting: false) }
        .confirmationDialog("Merge \(project) into \(merging ?? "")?", isPresented: Binding(get: { merging != nil }, set: { if !$0 { merging = nil } })) {
            Button("Merge") {
                if let merging { model.renameProject(base, to: merging); select(AppModel.projectKey(merging)) }
                merging = nil
            }
            Button("Cancel", role: .cancel) { name = base; merging = nil }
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
                            Text("Also in \(other)").foregroundStyle(Ink.attention.text)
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
                        .disabled(GitHubRef.repository(repo) == nil)
                }
            }
        }
        Section {
            Text(model.projectNowLine(key)).foregroundStyle(.secondary)
        }
    }

    /// Return or leaving the field: a new name renames, one in use asks to merge; gone from view, a merge is dropped.
    private func rename(selecting: Bool = true) {
        let next = name.trimmingCharacters(in: .whitespaces)
        guard !next.isEmpty, next != base else { return name = base }
        if !isDefault, let taken = model.allProjects.first(where: { AppModel.projectKey($0) == AppModel.projectKey(next) && $0 != base }) {
            if selecting { merging = taken }
            return
        }
        model.renameProject(base, to: next)
        base = next
        if selecting { select(isDefault ? ProjectFilter.defaultKey : AppModel.projectKey(next)) }
    }

    private func addRepo(_ repos: [String]) {
        guard GitHubRef.repository(repo) != nil else { return }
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
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Delete \(name)?").kitType(.titleStrong)
            Text("Its \(model.projectUseText(name)) move to the project below. Its folders and repositories go with it. Undo puts it all back.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Move them to", selection: $target) {
                Text(model.settings.defaultProjectName).tag("")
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
        .hqWindow()
    }
}
