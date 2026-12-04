import AppKit

/// The things HQ needs (DESIGN.md §15): the Claude plugin, Ghostty access, the vault.
extension AppModel {
    /// Checks all three without asking anything: at launch, when HQ becomes active, and every
    /// 2 s while the setup sheet is open.
    /// Asks in the background: macOS's answer on Ghostty can take seconds. `showSheet` opens the setup sheet if one is missing.
    func checkSetup(showSheet: Bool = false) {
        Task {
            let (plugin, access) = await Task.detached { (Self.pluginInstalled(), Ghostty.access()) }.value
            applySetup(plugin: plugin, ghostty: access)
            if showSheet { showSetup = !setup.isComplete }
        }
    }

    private func applySetup(plugin: (installed: Bool, version: String?, current: Bool), ghostty access: Ghostty.Access) {
        setup.pluginInstalled = plugin.installed
        setup.pluginVersion = plugin.version
        setup.pluginCurrent = plugin.current
        switch access {
        case .allowed: setup.ghosttyAllowed = true
        case .denied, .notAsked: setup.ghosttyAllowed = false
        case .notRunning: break
        }
        setup.vaultPath = vault?.root.deletingLastPathComponent().path
        guard !Store.isOverridden else { return }
        if !setup.pluginInstalled {
            problem = .pluginMissing
        } else if access == .denied {
            problem = .ghosttyAccess
        } else if problem == .pluginMissing || problem == .ghosttyAccess {
            problem = nil
        }
    }

    /// Whether Claude Code has hq@hq installed and not disabled, its version, and whether that is this HQ's.
    nonisolated static func pluginInstalled() -> (installed: Bool, version: String?, current: Bool) {
        let claude = URL.homeDirectory.appending(path: ".claude")
        func json(_ path: String) -> [String: Any]? {
            (try? Data(contentsOf: claude.appending(path: path))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
        guard let plugins = json("plugins/installed_plugins.json")?["plugins"] as? [String: Any], let entry = plugins["hq@hq"] else { return (false, nil, false) }
        let version = ((entry as? [[String: Any]])?.first)?["version"] as? String
        let enabled = (json("settings.json")?["enabledPlugins"] as? [String: Any])?["hq@hq"] as? Bool != false
        return (enabled, version, pluginCurrent(installed: version, bundled: bundledPluginVersion()))
    }

    /// The plugin's version is the app's, plus its build while unreleased (build.sh stamps the bundled plugin.json the same way).
    nonisolated static func pluginVersion(app: String, build: String) -> String {
        app.hasSuffix("-unreleased") ? "\(app).\(build)" : app
    }

    /// The version in the plugin bundled in HQ.app.
    nonisolated static func bundledPluginVersion() -> String? {
        guard let url = Bundle.main.resourceURL?.appending(path: "Plugin/plugin/.claude-plugin/plugin.json"),
              let json = (try? Data(contentsOf: url)).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { return nil }
        return json["version"] as? String
    }

    nonisolated static func pluginCurrent(installed: String?, bundled: String?) -> Bool {
        installed != nil && installed == bundled
    }

    /// Setup › Install and the banner's Install Plugin: runs the installer bundled in HQ.app.
    func installPlugin() {
        guard !pluginInstalling else { return }
        pluginInstalling = true
        pluginError = nil
        let script = Bundle.main.resourceURL?.appending(path: "Plugin/install.sh").path ?? ""
        Task {
            let result = await Task.detached { Self.run("/bin/zsh", [script]) }.value
            pluginInstalling = false
            if result.status != 0 {
                pluginError = result.output.split(separator: "\n").last.map(String.init) ?? "The installer failed"
            }
            checkSetup()
        }
    }

    /// Setup › Allow: macOS asks once for Automation of Ghostty. Ghostty has to run for the question.
    func allowGhostty() {
        Task {
            if !Ghostty.isRunning {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Ghostty.bundleID) {
                    _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
                try? await Task.sleep(for: .seconds(1))
            }
            let access = await Ghostty.requestAccess()
            if access == .denied, let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(pane)
            }
            checkSetup()
        }
    }

    /// Settings › Ghostty: the Automation pane, to change the answer.
    func openAutomationSettings() {
        if let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(pane)
        }
    }

    /// Setup › Choose…: another vault, saved for the next launches.
    func chooseVault() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use This Vault"
        panel.message = "Choose your Obsidian vault. HQ keeps its tasks and files in its hq folder."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Prefs.defaults.set(url.path, forKey: "vault.path")
        vault = Vault(vault: url)
        vaultCache = Vault.Cache()
        startVault()
        checkSetup()
    }

    /// The banner's Fix button.
    func fix(_ problem: Problem) {
        switch problem {
        case .pluginMissing: installPlugin()
        case .ghosttyAccess: openAutomationSettings()
        case .ghosttyUnreachable:
            self.problem = nil
            if modal == .start { startFromDraft() }
        case .githubSignedOut: Pasteboard.copy("gh auth login")
        case .githubMissing: Pasteboard.copy("brew install gh && gh auth login")
        case .githubFailing:
            self.problem = nil
            gitHubService?.poll()
        case .vaultUnreadable:
            self.problem = nil
            rescanVault()
        case .movedAside:
            self.problem = nil
            NSWorkspace.shared.activateFileViewerSelecting(movedAside.map { URL(fileURLWithPath: $0) })
        }
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let home = URL.homeDirectory.path
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["PATH": "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]) { _, new in new }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// A problem HQ shows in its banner (DESIGN.md §3).
enum Problem: String, CaseIterable {
    case pluginMissing, ghosttyAccess, ghosttyUnreachable, githubSignedOut, githubMissing, githubFailing, vaultUnreadable, movedAside

    var message: String {
        switch self {
        case .pluginMissing: "The hq plugin isn’t installed"
        case .ghosttyAccess: "HQ can’t control Ghostty"
        case .ghosttyUnreachable: "Ghostty didn’t open the tab"
        case .githubSignedOut: "GitHub CLI is signed out"
        case .githubMissing: "GitHub CLI isn’t installed"
        case .githubFailing: "GitHub isn’t answering"
        case .vaultUnreadable: "HQ can’t read the vault"
        case .movedAside: "HQ couldn’t read some of its own data"
        }
    }

    var detail: String {
        switch self {
        case .pluginMissing: "Claude sessions show up here once the plugin is installed. Sessions you start after that report to HQ."
        case .ghosttyAccess: "Allow HQ in System Settings › Privacy & Security › Automation."
        case .ghosttyUnreachable: "Nothing was lost: try again once Ghostty is running."
        case .githubSignedOut: "Run `gh auth login` in a terminal, then HQ shows your pull requests."
        case .githubMissing: "Install it with `brew install gh`, then run `gh auth login`."
        case .githubFailing: "HQ shows what it had and tries again in a few minutes."
        case .vaultUnreadable: "Your tasks and files stay as HQ last read them, and nothing is written over. HQ tries again every few seconds."
        case .movedAside: "It was moved aside, never written over: Show in Finder. HQ started that part fresh."
        }
    }

    var fixTitle: String {
        switch self {
        case .pluginMissing: "Install Plugin"
        case .ghosttyAccess: "Open Settings…"
        case .ghosttyUnreachable, .githubFailing, .vaultUnreadable: "Try Again"
        case .movedAside: "Show in Finder"
        case .githubSignedOut, .githubMissing: "Copy Command"
        }
    }
}

/// The things HQ needs (DESIGN.md §15).
struct SetupStatus: Hashable {
    var pluginInstalled = false
    /// The installed plugin's version, and whether it is the one bundled in this HQ.
    var pluginVersion: String?
    var pluginCurrent = false
    var ghosttyAllowed = false
    var vaultPath: String?
    /// GitHub: `gh` found, and the account it's signed in to.
    var ghPath: String?
    var githubAccount: String?

    var isComplete: Bool { pluginInstalled && ghosttyAllowed && vaultPath != nil }

    static let defaultVault = "~/Library/Mobile Documents/iCloud~md~obsidian/Documents/Notes"

    /// "“Notes” in iCloud Drive" for Obsidian’s iCloud folder, else the path.
    var vaultName: String? {
        guard let path = vaultPath else { return nil }
        let name = (path as NSString).lastPathComponent
        return path.contains("iCloud~md~obsidian") ? "“\(name)” in iCloud Drive" : path
    }
}
