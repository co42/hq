import SwiftUI

/// First launch: the three things HQ needs, each with a live status and one button.
/// It closes itself once all three are ready.
struct SetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Set Up HQ").kitType(.section)
                Text("HQ needs three things to follow your Claude sessions, and GitHub for your pull requests.")
                    .kitType(.callout)
                    .foregroundStyle(.secondary)
            }
            .gridProbe("title", area: "setup")

            VStack(spacing: 0) {
                let setup = model.setup
                row(.plugin, icon: .plugin, title: "Claude plugin",
                    detail: SetupCheck.plugin.ready(setup) ? "Installed for every session"
                        : setup.pluginInstalled ? "Version \(setup.pluginVersion ?? "unknown") installed: Update brings this HQ’s"
                        : model.pluginError ?? "Reports each session’s state to HQ, and teaches Claude the hq command",
                    action: model.pluginInstalling ? "Installing…" : setup.pluginInstalled ? "Update" : "Install") { model.installPlugin() }
                Divider().padding(.leading, Space.section + Space.md)
                row(.ghostty, icon: .ghostty, title: "Ghostty access",
                    detail: setup.ghosttyAllowed ? "Allowed" : "Lets HQ focus a session’s terminal. macOS asks once.",
                    action: "Allow…") { model.allowGhostty() }
                Divider().padding(.leading, Space.section + Space.md)
                row(.vault, icon: .vault, title: "Obsidian vault",
                    detail: setup.vaultName.map { "Found \($0)" } ?? "Not found at the default path",
                    action: "Choose…") { model.chooseVault() }
                Divider().padding(.leading, Space.section + Space.md)
                row(.github, icon: .pullRequest, title: "GitHub (optional)",
                    detail: setup.githubAccount.map { "Signed in as \($0) with gh" } ?? (setup.ghPath == nil ? "Install gh, then run gh auth login" : "Run gh auth login in a terminal"),
                    action: "Copy Command") { Pasteboard.copy("gh auth login") }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .gridProbe("rows", area: "setup")

            HStack {
                Spacer()
                Button(model.setup.isComplete ? "Done" : "Later") { dismiss() }
                    .pushButton()
                    .keyboardShortcut(.cancelAction)
            }
            .gridProbe("buttons", area: "setup")
        }
        .padding(Space.xl)
        .gridArea("setup")
        .frame(width: Metric.sheetWidth)
        .hqWindow()
        .onChange(of: model.setup.isComplete) { if model.setup.isComplete { dismiss() } }
        // Grants happen in System Settings and nothing calls back: check every 2 s while open.
        .task {
            guard model.world.watchesMac else { return }
            while !Task.isCancelled {
                model.checkSetup()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func row(_ check: SetupCheck, icon: KitIcon, title: String, detail: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: Space.md) {
            icon.image(Metric.iconField)
                .foregroundStyle(.secondary)
                .frame(width: Space.section)
            VStack(alignment: .leading, spacing: Metric.lineGap) {
                Text(title).kitType(.titleStrong)
                Text(detail)
                    .kitType(.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Spacer(minLength: Space.sm)
            if check.ready(model.setup) {
                StatusText(ok: true, yes: "Ready", no: "")
                    .kitType(.callout)
            } else {
                Button(action, action: perform).disabled(model.pluginInstalling && check == .plugin)
                    .pushButton()
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.md)
    }
}
