import Foundation
import HQKit
@testable import HQCore

/// Preferences through their typed keys: each kind stored as before, nil removing it, an unknown stored value reading
/// as the default (T-1077). The run's own preferences, put back after.
extension SelfTest {
    static func prefsChecks() {
        let defaults = Prefs.defaults
        let names = [Prefs.wideNotes.name, Prefs.claudeNotified.name, Prefs.projectFilter.name, Prefs.prFilter.name, Prefs.folded.name]
        let saved = names.map { defaults.object(forKey: $0) }
        defer { for (name, value) in zip(names, saved) { defaults.set(value, forKey: name) } }

        Prefs.wideNotes.value = true
        check("Prefs: a Bool is stored as it is", defaults.object(forKey: Prefs.wideNotes.name) as? Bool == true && Prefs.wideNotes.value)
        Prefs.claudeNotified.value = "2.1.0"
        let notified = defaults.string(forKey: Prefs.claudeNotified.name)
        Prefs.claudeNotified.value = nil
        check("Prefs: an optional is stored as it is, and nil removes it",
              notified == "2.1.0" && defaults.object(forKey: Prefs.claudeNotified.name) == nil && Prefs.claudeNotified.value == nil, "\(notified ?? "nil")")
        Prefs.projectFilter.value = .only(["Registry"])
        check("Prefs: a JSON value comes back as it was", defaults.data(forKey: Prefs.projectFilter.name) != nil
              && Prefs.projectFilter.value == .only(["Registry"]), "\(Prefs.projectFilter.value)")
        defaults.set("sideways", forKey: Prefs.prFilter.name)
        check("Prefs: an unknown stored value reads as the default", Prefs.prFilter.value == .active, "\(Prefs.prFilter.value)")
        Prefs.folded.value = [.tasks, .files]
        check("Prefs: a set is stored as a sorted array", defaults.array(forKey: Prefs.folded.name) as? [String] == ["files", "tasks"]
              && Prefs.folded.value == [.tasks, .files], "\(defaults.array(forKey: Prefs.folded.name) ?? [])")
    }

    /// Settings as one value (4e): v21's keys read once with every value, a change saved at once, an unknown or missing field
    /// read as its default. The run's own preferences, put back after.
    static func settingsChecks(_ model: AppModel) {
        let defaults = Prefs.defaults
        let names = [Prefs.settings.name, Prefs.showBacklog.name, Prefs.showDone.name, Prefs.folded.name, Prefs.sectionOrder.name,
                     Prefs.wideNotes.name, Prefs.zoom.name, Prefs.prFilter.name, Prefs.reviewDrafts.name, Prefs.githubLookback.name,
                     Prefs.pinnedOnly.name, Prefs.fold.name, Prefs.storyFilter.name, Prefs.labelColors.name, Prefs.projectLinks.name,
                     Prefs.projectFilter.name, Prefs.defaultProjectName.name, Prefs.settingsTab.name]
        let saved = names.map { defaults.object(forKey: $0) }
        defer { for (name, value) in zip(names, saved) { defaults.set(value, forKey: name) } }

        // Every old key away from its default, as a user's v21 preferences.
        let expected = Settings()
        expected.showBacklog = true
        expected.showDone = true
        expected.folded = [.pullRequests, .files]
        expected.sectionOrder = [.tasks, .sessions, .files, .pullRequests]
        expected.wideNotes = true
        expected.zoom = 1.15
        expected.prFilter = .all
        expected.reviewDrafts = true
        expected.githubLookback = 30
        expected.pinnedOnly = true
        expected.fold = [12: .hidden, 40: .all]
        expected.storyFilter = [7, 51]
        expected.labelColors = ["tag:perf": "teal"]
        expected.projectLinks = ["registry": StoredProject(name: "Registry", links: ProjectLinks(folders: ["~/registry"], repos: ["acme/registry"]))]
        expected.projectFilter = .only(["registry"])
        expected.defaultProjectName = "Inbox"
        expected.settingsTab = .github
        Prefs.showBacklog.value = expected.showBacklog
        Prefs.showDone.value = expected.showDone
        Prefs.folded.value = expected.folded
        Prefs.sectionOrder.value = expected.sectionOrder
        Prefs.wideNotes.value = expected.wideNotes
        Prefs.zoom.value = Double(expected.zoom)
        Prefs.prFilter.value = expected.prFilter
        Prefs.reviewDrafts.value = expected.reviewDrafts
        Prefs.githubLookback.value = expected.githubLookback
        Prefs.pinnedOnly.value = expected.pinnedOnly
        Prefs.fold.value = expected.fold
        Prefs.storyFilter.value = expected.storyFilter
        Prefs.labelColors.value = expected.labelColors
        Prefs.projectLinks.value = expected.projectLinks
        Prefs.projectFilter.value = expected.projectFilter
        Prefs.defaultProjectName.value = expected.defaultProjectName
        Prefs.settingsTab.value = expected.settingsTab
        defaults.removeObject(forKey: Prefs.settings.name)

        let fields = { (settings: Settings) in
            (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(settings))) as? [String: NSObject] ?? [:]
        }
        let wanted = fields(expected), plain = fields(Settings())
        let unset = Settings.CodingKeys.allCases.map(\.rawValue).filter { wanted[$0] == nil || wanted[$0] == plain[$0] }
        check("Settings: the check sets every field away from its default", unset.isEmpty, "\(unset)")
        let loaded = fields(Settings.load())
        let lost = Settings.CodingKeys.allCases.map(\.rawValue).filter { loaded[$0] != wanted[$0] }
        check("Settings: a store with only v21's keys comes out with every value", lost.isEmpty,
              lost.map { "\($0): \(loaded[$0].map(String.init(describing:)) ?? "none")" }.joined(separator: ", "))
        check("Settings: v21's keys are saved as one value, and kept", Prefs.settings.value.map(fields) == wanted
              && defaults.object(forKey: Prefs.showBacklog.name) as? Bool == true)

        // A change is in Prefs before the next turn: a quit right after keeps it.
        let wide = model.settings.wideNotes
        model.settings.wideNotes = !wide
        check("Settings: a change is saved at once", Prefs.settings.value?.wideNotes == !wide)
        model.settings.wideNotes = wide

        defaults.set(Data(#"{"prFilter":"sideways","zoom":1.15,"retired":true}"#.utf8), forKey: Prefs.settings.name)
        let odd = Prefs.settings.value
        check("Settings: an unknown value or a missing field reads as its default, a known one as saved",
              odd?.prFilter == .active && odd?.zoom == 1.15 && odd?.sectionOrder == PageSection.allCases && odd?.defaultProjectName == "Default",
              "\(odd.map(fields) ?? [:])")
        loginChecks(model)
    }

    /// Settings › General's Open at login reads back what macOS says (T-1067): on, waiting for the user's yes, refused.
    static func loginChecks(_ model: AppModel) {
        let (kept, answer) = (RecordedWorld.loginItem, RecordedWorld.loginAnswer)
        defer { (RecordedWorld.loginItem, RecordedWorld.loginAnswer) = (kept, answer) }
        RecordedWorld.loginAnswer = .on
        let on = model.world.loginItem(true)
        check("Open at login turned on reads back on, with nothing under it", on == .on && on.isOn && on.note == nil
              && model.world.loginItem(nil) == .on, "\(on)")
        RecordedWorld.loginAnswer = .needsApproval
        let waits = model.world.loginItem(true)
        check("while macOS waits for the user's yes the switch stays on and says where", waits.isOn
              && waits.note == "macOS waits for your yes in Login Items.", "\(waits)")
        RecordedWorld.loginAnswer = .refused("Operation not permitted")
        let refused = model.world.loginItem(true)
        check("a refusal turns it back off and says why", !refused.isOn && refused.note == "macOS refused: Operation not permitted", "\(refused)")
        check("turned off it reads off", model.world.loginItem(false) == .off && model.world.loginItem(nil) == .off)
    }
}
