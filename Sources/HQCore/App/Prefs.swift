import Foundation

/// HQ's preferences. A test, snapshot or preview run keeps its own, emptied at launch: it never reads or writes the
/// user's, nor another run's. HQ_PREFS=copy starts it from a copy of the user's (tools/preview.sh).
enum Prefs {
    static let defaults: UserDefaults = {
        guard Store.isOverridden else { return .standard }
        let suite = suiteName
        guard let defaults = UserDefaults(suiteName: suite) else { return .standard }
        defaults.removePersistentDomain(forName: suite)
        if ProcessInfo.processInfo.environment["HQ_PREFS"] == "copy", let user = UserDefaults.standard.persistentDomain(forName: "io.github.co42.hq") {
            defaults.setPersistentDomain(user, forName: suite)
        }
        return defaults
    }()

    /// Removes a test run's preferences file as it quits.
    static func forget() {
        guard Store.isOverridden else { return }
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(atPath: suiteName + ".plist")
    }

    /// A test run's preferences file, beside its store in /tmp: none lands in ~/Library/Preferences.
    private static var suiteName: String { Store.url.deletingPathExtension().path + "-prefs" }
}
