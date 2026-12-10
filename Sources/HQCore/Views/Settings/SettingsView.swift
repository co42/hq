import AppKit
import HQKit
import ServiceManagement
import SwiftUI

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, projects, claude, ghostty, github, slack, keys

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .projects: "Projects"
        case .claude: "Claude"
        case .ghostty: "Ghostty"
        case .github: "GitHub"
        case .slack: "Slack"
        case .keys: "Keys"
        }
    }

    var icon: KitIcon {
        switch self {
        case .general: .general
        case .appearance: .appearance
        case .projects: .project
        case .claude: .sessions
        case .ghostty: .ghostty
        case .github: .pullRequest
        case .slack: .slack
        case .keys: .keyboard
        }
    }
}

/// The Settings window (⌘,): one tab per topic, one grouped form each, only what works.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        // Sizes and fonts read the zoom and the theme, which SwiftUI doesn't observe: each change makes Settings again.
        let type = model.typeKey
        TabView(selection: $settings.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, icon: tab.icon, size: Metric.iconToolbar) }
                    .tag(tab)
            }
        }
        .hqWindow()
        .controlSize(Zoom.controlSize(type.zoom))
        .id(type)
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        // Projects: a list beside the selected project, its own size (T-863).
        if tab == .projects { ProjectsSettings() } else { form(tab) }
    }

    private func form(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .projects: EmptyView()
            case .claude: ClaudeSettings()
            case .ghostty: GhosttySettings()
            case .github: GitHubSettings()
            case .slack: SlackSettings()
            case .keys: KeysSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: Metric.settingsWidth)
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    /// What macOS says, read when the pane shows and after each switch (T-1067).
    @State private var login: LoginItem?

    var body: some View {
        Section {
            Toggle("Open HQ at login", isOn: Binding(get: { login?.isOn ?? false }, set: { login = model.world.loginItem($0) }))
                .controlSize(.mini)
        } footer: {
            if let login, let note = login.note {
                HStack(spacing: Space.xs) {
                    Text(note).foregroundStyle(login == .needsApproval ? AnyShapeStyle(.secondary) : AnyShapeStyle(Ink.attention.text))
                    if login == .needsApproval {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
                            .pushButton()
                    }
                }
            }
        }
        .onAppear { login = model.world.loginItem(nil) }
        Section {
            LabeledContent("Vault") {
                HStack(spacing: Space.sm) {
                    Text(model.setup.vaultPath ?? "Not found")
                        .kitType(.key)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(model.setup.vaultPath ?? "")
                    Button("Choose…") { model.chooseVault() }
                        .pushButton()
                }
            }
        } header: {
            Text("Obsidian")
        } footer: {
            Text("Tasks live in hq/tasks/ and files in hq/files/. HQ writes only the properties it owns.")
                .foregroundStyle(.secondary)
        }
    }
}

/// How the page looks (DESIGN.md §12, Look): each light on or off, and how strong.
struct AppearanceSettings: View {
    @Bindable private var look = Look.shared
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            PopUp("Appearance", selection: $look.appearance) {
                ForEach(Look.Appearance.allCases) { Text($0.title).tag($0) }
            }
            PopUp("Theme", selection: $look.theme) {
                ForEach(Look.Theme.allCases) { Text($0.title).tag($0) }
            }
            if ThemeSpec.of(look.theme).sky.textures != nil {
                PopUp("Texture", selection: $look.texture) {
                    ForEach(Look.Texture.allCases) { Text($0.title).tag($0) }
                }
            }
        } footer: {
            Text(look.theme == .synthwave
                 ? "Synthwave turns the page a night violet under an 80s sky: violet, pink and cyan while calm, a sunset while something needs you. Film grain or a CRT’s scanlines run through its light."
                 : "Synthwave turns the page a night violet under an 80s sky: violet, pink and cyan while calm, a sunset while something needs you.")
                .foregroundStyle(.secondary)
        }
        Section {
            PopUp("Faces", selection: $look.faces) {
                Text("Animals").tag(FaceStyle.animals)
                Text("People").tag(FaceStyle.people)
            }
            .onChange(of: look.faces) { model.refreshFaces() }
        } footer: {
            Text("Each session keeps its face: switching turns it into its animal, or back into its person.")
                .foregroundStyle(.secondary)
        }
        Section {
            ForEach(model.settings.sectionOrder, id: \.self) { SectionOrderRow(section: $0) }
            Button("Reset to Default") { model.settings.sectionOrder = PageSection.allCases }
                .pushButton()
                .disabled(model.settings.sectionOrder == PageSection.allCases)
        } header: {
            Text("Sections")
        } footer: {
            Text("The page’s sections, top to bottom: drag one to move it. The section bar, Tab and View’s Show and Hide follow this order.")
                .foregroundStyle(.secondary)
        }
        Section {
            PopUp("Sky", selection: $look.sky) {
                ForEach(Look.Sky.allCases) { Text($0.title).tag($0) }
            }
            strength($look.skyStrength, on: look.sky != .none)
        } header: {
            Text("Sky")
        } footer: {
            Text("The day’s colors behind the page: calm when nothing waits, warm while something needs you. Top and Bottom also lights the window’s foot.")
                .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Light when it needs you", isOn: $look.stateLight)
            strength($look.stateStrength, on: look.stateLight)
            Toggle("Light while it works", isOn: $look.workingLight)
            strength($look.workingStrength, on: look.workingLight)
            Toggle("Lit cards", isOn: $look.litCards)
            strength($look.litStrength, on: look.litCards)
            Toggle("Frosted cards", isOn: $look.frosted)
            strength($look.frostStrength, on: look.frosted)
        } header: {
            Text("Cards")
        } footer: {
            Text("A card that needs you lights up orange from its face’s side and glows, red when it failed; while it or its team works, it takes the accent the same way, without the glow. Lit cards catch the light along their top edge and cast a softer, deeper shadow. Frosted cards and the task list’s blocks let the sky show through.")
                .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Richer marks", isOn: $look.richMarks)
        } footer: {
            Text("Section tiles with a gloss, progress bars lit from above, and the faces on session cards raised a little.")
                .foregroundStyle(.secondary)
        }
    }

    /// A strength in steps of 5%, its value beside it.
    private func strength(_ value: Binding<Double>, on: Bool) -> some View {
        HStack(spacing: Space.sm) {
            Slider(value: value, in: Look.strengths, step: Look.step) {
                Text("Strength")
            } minimumValueLabel: {
                Text("Faint")
            } maximumValueLabel: {
                Text("Strong")
            }
            Text(verbatim: "\(Int((value.wrappedValue * 100).rounded()))%")
                .kitType(.meta)
                .foregroundStyle(.secondary)
                .frame(width: Metric.settingsValue, alignment: .trailing)
        }
        .disabled(!on)
    }
}

/// A section in Settings › Appearance › Sections: dragged onto another, it takes that one's place (T-924).
private struct SectionOrderRow: View {
    let section: PageSection
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    var body: some View {
        Label {
            Text(section.title)
        } icon: {
            SectionTile(icon: section.icon, size: Metric.kindTile)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(targeted ? Ink.dropFill.color : .clear, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .draggable(section.rawValue)
        .dropDestination(for: String.self) { names, _ in
            names.first.flatMap(PageSection.init(rawValue:)).map { model.dropSection($0, onto: section) } ?? false
        } isTargeted: { targeted = $0 }
        .help("Drag to move \(section.title) on the page")
        .uiTestAnchor("order-\(section.rawValue)")
    }
}

struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            LabeledContent("Plugin") {
                HStack(spacing: Space.sm) {
                    StatusText(ok: SetupCheck.plugin.ready(model.setup), yes: "Installed",
                               no: model.setup.pluginInstalled ? "Version \(model.setup.pluginVersion ?? "unknown") installed" : "Not installed")
                    Button(model.pluginInstalling ? "Installing…" : model.setup.pluginInstalled ? "Update" : "Install") { model.installPlugin() }
                        .pushButton()
                        .disabled(model.pluginInstalling)
                        .help("Install the hq plugin for every Claude session, or update it to this version of HQ")
                }
            }
            if let error = model.pluginError {
                Text(error).kitType(.callout).foregroundStyle(Ink.danger.text)
            }
            LabeledContent("Last hook event") {
                Text(model.lastHookEvent.map { model.ago($0) } ?? "None since HQ started")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("The hq plugin reports each session’s state to HQ through hooks, and teaches Claude the hq command. Sessions started before it was installed don’t report.")
                .foregroundStyle(.secondary)
        }
    }
}

struct GhosttySettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            LabeledContent("Automation") {
                HStack(spacing: Space.sm) {
                    StatusText(ok: SetupCheck.ghostty.ready(model.setup), yes: "Allowed", no: "Not allowed")
                    if model.setup.ghosttyAllowed {
                        Button("Open System Settings…") { model.openAutomationSettings() }
                            .pushButton()
                    } else {
                        Button("Allow…") { model.allowGhostty() }
                            .pushButton()
                    }
                }
            }
        } footer: {
            Text("HQ asks Ghostty to focus a session’s terminal, open a tab to start or resume one, and type /exit, then close its terminal, to close one. It never reads what’s on screen.")
                .foregroundStyle(.secondary)
        }
    }
}

struct GitHubSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            LabeledContent("GitHub CLI") {
                StatusText(ok: model.setup.ghPath != nil, yes: model.setup.ghPath ?? "Found", no: "Not found")
            }
            LabeledContent("Account") {
                HStack(spacing: Space.sm) {
                    StatusText(ok: SetupCheck.github.ready(model.setup), yes: model.setup.githubAccount ?? "", no: "Signed out")
                    if model.setup.githubAccount == nil {
                        Button("Copy Command") { Pasteboard.copy("gh auth login") }
                            .pushButton()
                            .help("Copy gh auth login, to run in a terminal")
                    }
                }
            }
            LabeledContent("Last update") {
                Text(model.githubUpdated.map { model.ago($0) } ?? "Not yet")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("HQ reads your pull requests, the reviews asked of you, and the PRs and issues your tasks link, with the token of gh auth token. It never writes to GitHub.")
                .foregroundStyle(.secondary)
        }
        Section {
            @Bindable var settings = model.settings
            PopUp("Look back", selection: $settings.githubLookback) {
                ForEach(AppModel.lookbackChoices, id: \.self) { Text("\($0) days").tag($0) }
            }
            .uiTestAnchor("github-lookback")
        } header: {
            Text("Replies and reviews")
        } footer: {
            Text("Mentions and replies from this far back show in Replies, and a review asked of you this recently has its banner once, so HQ catches up after it was off.")
                .foregroundStyle(.secondary)
        }
    }
}

/// The Slack user token, in the Keychain (T-312): it names a linked message by who wrote it, where, and its first line.
struct SlackSettings: View {
    @Environment(AppModel.self) private var model
    @State private var token = ""

    var body: some View {
        Section {
            LabeledContent("Account") {
                HStack(spacing: Space.sm) {
                    StatusText(ok: model.slackAccount != nil, yes: model.slackAccount.map { "\($0.user) · \($0.team)" } ?? "",
                               no: model.slackError ?? "No token")
                    if model.slackAccount != nil || model.slackError != nil {
                        Button("Remove") { model.setSlackToken(nil) }
                            .pushButton()
                            .help("Forget the token: Slack links show as links")
                            .uiTestAnchor("slack-remove")
                    }
                }
            }
            LabeledContent("User token") {
                HStack(spacing: Space.sm) {
                    SecureField("User token", text: $token, prompt: Text("xoxp-…"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: Metric.settingsField)
                        .labelsHidden()
                        .onSubmit(save)
                        .uiTestAnchor("slack-token")
                    Button("Save", action: save)
                        .pushButton()
                        .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .uiTestAnchor("slack-save")
                }
            }
        } footer: {
            Text("HQ reads a Slack message once, when it’s linked to a task or a reminder, to show who wrote it, where, and its first line. It never writes to Slack. The token needs these scopes: channels:history, groups:history, im:history, mpim:history, channels:read, groups:read, im:read, mpim:read, users:read.")
                .foregroundStyle(.secondary)
        }
        Section {
            Text("Copy a message’s link in Slack, then New Task or New Reminder…: it comes with the link, named after the message.")
                .foregroundStyle(.secondary)
        } header: {
            Text("Links")
        }
    }

    private func save() {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        model.setSlackToken(value)
        token = ""
    }
}

struct KeysSettings: View {
    static let keys: [(String, String)] = [
        ("Next or previous section: Sessions, Pull Requests, Tasks, Files", "Tab  ⇧Tab"),
        ("Select in a section, open", "↑  ↓, Return or Space"),
        ("Copy the selected item’s line", "⌘C"),
        ("Reminders", "⌘J"),
        ("New Reminder…", "⌃⌘R"),
        ("New Task…", "⌘N"),
        ("New Backlog Task…", "⌥⌘N"),
        ("New File…", "⌃⌘N"),
        ("New Session…", "⇧⌘N"),
        ("Quick Open", "⌘K  ⌘P"),
        ("Show or hide the backlog in Tasks", "⌃⌘B"),
        ("Show the HQ window", "⌘0"),
        ("Zoom in, zoom out; an expanded diagram’s, while it shows", "⌘+  ⌘−"),
        ("Fit an expanded diagram to the sheet", "⌘9"),
        ("Back, in the modal", "⌘["),
        ("Focus the session's terminal", "⌘O"),
        ("Open the item outside HQ", "⇧⌘O"),
        ("Copy the item’s link", "⇧⌘C"),
        ("Edit the file, or the role picked in Roles", "⌘E"),
        ("Reload the page", "⌘R"),
        ("Find, next, previous", "⌘F  ⌘G  ⇧⌘G"),
        ("Search", "⌥⌘F"),
    ]
    static let rowKeys: [(String, String)] = [
        ("Next or previous task; past the last, the new task", "↓  ↑"),
        ("Edit the title", "Return, or double-click"),
        ("Show or hide the description", "⇧Return"),
        ("Edit the description", "Double-click where to type"),
        ("New task below, new subtask", "N  ⇧N"),
        ("Indent, outdent", "⇧→  ⇧←"),
        ("Move up or down", "⇧↑  ⇧↓"),
        ("Hide or show the subtasks", "←  →, or click the chevron"),
        ("Hide or show the subtasks of every task under it", "⌥←  ⌥→"),
        ("Next status", "⌘Return, or click the status"),
        ("Status menu", "⌥-click the status"),
        ("Add or remove a task, select a range", "⌘-click  ⇧-click"),
        ("Add or remove the focused task", "X"),
        ("Back to one task, then unselect", "Escape"),
        ("Open the task", "Space  ⌘I, or double-click the row"),
        ("Block or unblock, blocked by, after", "B  ⇧B  A"),
        ("To the backlog or out of it", "⇧⌘B"),
        ("To the Archive or out of it", "⌃⌘A"),
        ("Open the Archive", "⇧⌘A"),
        ("Start Session…", "⌥⌘Return"),
        ("Delete", "⌫  ⌘⌫"),
    ]
    static let cardKeys: [(String, String)] = [
        ("Its terminal, its details", "Return  Space"),
        ("Walk the cards, an open team's rows", "←  →  ↑  ↓"),
        ("Show or hide a team's sessions", "⌘↓  ⌘↑, or click its toggle"),
        ("Move up or down, indent, outdent; on two columns, a card left or right", "⇧↑  ⇧↓  ⇧→  ⇧←"),
        ("Hide them", "Escape, or click outside"),
    ]
    static let titleKeys: [(String, String)] = [
        ("New task below", "Return"),
        ("Edit the description", "Tab  ⇧Return"),
        ("Edit the previous title", "⇧Tab"),
        ("Back to the rows", "Escape  ↑  ↓"),
        ("Outdent at its start, indent at its end", "⇧←  ⇧→"),
        ("Next status", "⌘Return"),
        ("Open, to the backlog or out of it, Archive, Start Session…", "⌘I  ⇧⌘B  ⌃⌘A  ⌥⌘Return"),
        ("Delete", "⌘⌫"),
    ]
    static let descriptionKeys: [(String, String)] = [
        ("Save, back to the row", "Escape  ⌘Return"),
        ("Next list item, or end the list on an empty one", "Return"),
        ("Nest a list item, take it out", "Tab  ⇧Tab"),
        ("Edit the next title, this title, off a list", "Tab  ⇧Tab"),
        ("Bold, italic, link", "⌘B  ⌘I  ⌘K"),
        ("Link words to a copied address", "⌘V over them"),
        ("Tick a checkbox", "Click it"),
    ]
    static let quickOpenKeys: [(String, String)] = [
        ("Next or previous", "↓  ↑"),
        ("Open it in HQ", "Return, or click"),
        ("Focus, Resume, or open it outside HQ", "⌘Return"),
        ("Show all of its kind, or three again", "Tab"),
        ("Close", "Escape"),
    ]
    /// Every list, for the self-test that holds them to the menus.
    static var all: [(String, String)] { keys + rowKeys + cardKeys + titleKeys + descriptionKeys + quickOpenKeys }

    var body: some View {
        Section("Everywhere") { rows(Self.keys) }
        Section("On a selected task") { rows(Self.rowKeys) }
        Section("On a session card") { rows(Self.cardKeys) }
        Section {
            rows(Self.titleKeys)
        } header: {
            Text("In a task’s title")
        } footer: {
            Text("A task left with no title and no description is deleted; Undo brings it back.").foregroundStyle(.secondary)
        }
        Section {
            rows(Self.descriptionKeys)
        } header: {
            Text("In a task’s description")
        } footer: {
            Text("A note’s editor has the same keys; a double-click on a description or a note edits it where you clicked.").foregroundStyle(.secondary)
        }
        Section("In Quick Open") { rows(Self.quickOpenKeys) }
    }

    private func rows(_ list: [(String, String)]) -> some View {
        ForEach(list, id: \.0) { title, key in
            LabeledContent(title) {
                Text(key).kitType(.key).foregroundStyle(.secondary)
            }
        }
    }
}
