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
}
