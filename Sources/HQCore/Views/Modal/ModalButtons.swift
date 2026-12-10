import AppKit
import HQKit
import SwiftUI

/// ⋯ at the far right of a header: the item's right-click menu, from the same builder; its pickers open under it.
struct ModalMore<Items: View>: View {
    let anchor: String
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu { items() } label: { KitIcon.more.image }
            .fixedSize()
            .help("More")
            .menuPicks()
            .uiTestAnchor(anchor)
    }
}

/// Cancel and Save, prominent, while a note or a role is edited.
struct EditButtons: View {
    let cancelHelp: String
    let saveHelp: String
    /// The buttons' anchors: `<anchor>-cancel` and `<anchor>-save`.
    let anchor: String
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        Button("Cancel", action: cancel)
            .pushButton()
            .help(cancelHelp)
            .uiTestAnchor("\(anchor)-cancel")
        Button("Save", action: save)
            .mainButton()
            .help(saveHelp)
            .uiTestAnchor("\(anchor)-save")
    }
}

/// The page outside HQ, prominent: an artifact in the browser, a PR on GitHub (⇧⌘O).
struct OpenOutsideButton: View {
    let title: String
    let help: String
    let url: String
    let anchor: String
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(title) { if let link = URL(string: url) { model.world.open(link) } }
            .mainButton()
            .help("\(help) (⇧⌘O)")
            .uiTestAnchor(anchor)
    }
}

/// Loads the page again; it turns while the page loads.
struct ReloadButton: View {
    let page: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let loading = model.loadingPage == page
        Button { model.artifactReloads += 1 } label: {
            Label {
                Text("Reload")
            } icon: {
                if loading { SpinningIcon(icon: .reload, box: Metric.icon, color: Ink.secondaryText.ns) } else { KitIcon.reload.image }
            }
        }
            .labelStyle(.iconOnly)
            .help(loading ? "Loading…" : "Load the page again (⌘R)")
            .uiTestAnchor("reload")
    }
}

/// Copy (T-358): the open item's link when it has one, as Copy Link (a PR, an artifact; T-619), else its line, its kind,
/// key and title, for a session or a note; a checkmark says it's done.
struct CopyItemButton: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        let text = { model.link(of: route) ?? route.address ?? model.line(of: route) }
        CopyButton(text: text, title: "Copy", icon: .copy, done: "Copied", help: "Copy \u{201C}\(text())\u{201D}", anchor: "copy-item")
    }
}

/// Snooze on a PR window's header (2026-12-08, Co): a pull-down of Snooze ▸'s times, Custom… last.
struct SnoozeButton: View {
    let url: String

    var body: some View {
        Menu { SnoozeItems(url: url) } label: { KitIcon.reminder.image }
            .fixedSize()
            .help("Snooze it: back in its group at the time you pick")
            .uiTestAnchor("item-snooze")
    }
}

/// Remind Me… (T-343): a reminder linked to the open item.
struct RemindMeButton: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Remind Me…", icon: .reminder) { model.beginReminder(about: route) }
            .labelStyle(.iconOnly)
            .help("Set a reminder linked to it")
            .uiTestAnchor("item-remind-me")
    }
}
