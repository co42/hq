import Foundation
import HQKit

/// HQ's preferences. A test, snapshot or perf run keeps its own, emptied at launch: it never reads or writes the
/// user's, nor another run's. HQ_PREFS=copy starts it from a copy of the user's (tools/perf.sh).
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

    /// A preference: its name and how its value is stored (T-1077). HQ keeps every one in the list below, but the window's
    /// frame, one per screen arrangement (`WindowFrame`).
    struct Key<Value> {
        let name: String
        fileprivate let read: @MainActor (Any?) -> Value
        /// What is stored for a value; nil removes it.
        fileprivate let write: @MainActor (Value) -> Any?

        /// What it is, or its default when never set.
        var value: Value {
            get { read(Prefs.defaults.object(forKey: name)) }
            nonmutating set {
                if let stored = write(newValue) { Prefs.defaults.set(stored, forKey: name) } else { Prefs.defaults.removeObject(forKey: name) }
            }
        }

        fileprivate init(name: String, read: @escaping @MainActor (Any?) -> Value, write: @escaping @MainActor (Value) -> Any?) {
            (self.name, self.read, self.write) = (name, read, write)
        }

        /// Stored as it is: a Bool, a number, a string, or an array or a dictionary of them.
        init(_ name: String, default fallback: Value) {
            self.init(name: name, read: { $0 as? Value ?? fallback }, write: { $0 })
        }

        /// Stored as another value: an enum as its raw value, a set as a sorted array.
        func map<Shown>(_ read: @escaping @MainActor (Value) -> Shown, _ write: @escaping @MainActor (Shown) -> Value) -> Key<Shown> {
            Key<Shown>(name: name, read: { [self] in read(self.read($0)) }, write: { [self] in self.write(write($0)) })
        }
    }
}

extension Prefs.Key {
    /// Absent until set; nil removes it.
    init<Wrapped>(_ name: String) where Value == Wrapped? {
        self.init(name: name, read: { $0 as? Wrapped }, write: { $0 })
    }

    /// Stored as JSON; absent or unreadable, its default.
    init(json name: String, default fallback: Value) where Value: Codable {
        self.init(name: name, read: { ($0 as? Data).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } ?? fallback },
                  write: { try? JSONEncoder().encode($0) })
    }

    /// Stored as JSON, absent until set; nil removes it.
    init<Wrapped: Codable>(json name: String) where Value == Wrapped? {
        self.init(name: name, read: { ($0 as? Data).flatMap { try? JSONDecoder().decode(Wrapped.self, from: $0) } },
                  write: { $0.flatMap { try? JSONEncoder().encode($0) } })
    }
}

extension Prefs {
    /// What the user sets (`Settings`), as one JSON value.
    static let settings = Key<Settings?>(json: "settings")

    // Tasks
    static let givenHighestKey = Key("tasks.highestKey", default: 0)
    static let archivedHighestKey = Key("archive.highestKey", default: 0)
    /// The one-time dating of every task's status is done (2026-12-07).
    static let statusesDated = Key("tasks.statusesDated", default: false)

    // Files and artifacts
    static let archivedArtifactLinksAdopted = Key("artifacts.archivedLinksAdopted", default: false)

    // Sessions
    static let reopenOffer = Key<ReopenOffer?>(json: "sessions.reopen")
    static let claudeNotified = Key<String?>("claude.notified")
    static let shippedRoles = Key("roles.shipped", default: [String]())

    // Setup
    static let vaultPath = Key<String?>("vault.path")
    static let loginRegistered = Key("login.registered", default: false)

    // Settings › Appearance
    static let sky = Key("look.sky", default: "").map({ Look.Sky(rawValue: $0) ?? .topAndBottom }, \.rawValue)
    static let skyStrength = Key("look.skyStrength", default: 0.8)
    static let stateLight = Key("look.stateLight", default: true)
    static let stateStrength = Key("look.stateStrength", default: 0.5)
    static let workingLight = Key("look.workingLight", default: true)
    static let workingStrength = Key("look.workingStrength", default: 1.3)
    static let litCards = Key("look.litCards", default: true)
    static let litStrength = Key("look.litStrength", default: 0.4)
    static let frosted = Key("look.frosted", default: false)
    static let frostStrength = Key("look.frostStrength", default: 1.0)
    static let richMarks = Key("look.richMarks", default: false)
    static let faces = Key("look.faces", default: "").map({ FaceStyle(rawValue: $0) ?? .animals }, \.rawValue)
    static let theme = Key("look.theme", default: "").map({ Look.Theme(rawValue: $0) ?? .slate }, \.rawValue)
    static let texture = Key("look.texture", default: "").map({ Look.Texture(rawValue: $0) ?? .scanlines }, \.rawValue)
    static let appearance = Key("look.appearance", default: "").map({ Look.Appearance(rawValue: $0) ?? .system }, \.rawValue)
}

/// The keys each setting had before v22, read once into `Settings`; they go in v23.
extension Prefs {
    static let showBacklog = Key("tasks.showBacklog", default: false)
    static let showDone = Key("tasks.showDone", default: false)
    static let fold = Key("outline.fold", default: [String: String]()).map({ saved in
        Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in Int(key).flatMap { id in FoldMode(rawValue: value).map { (id, $0) } } })
    }, { fold in Dictionary(uniqueKeysWithValues: fold.map { (String($0.key), $0.value.rawValue) }) })
    static let storyFilter = Key("outline.filter", default: [Int]()).map({ Set($0) }, { $0.sorted() })
    static let folded = Key("page.folded", default: [String]()).map({ Set($0.compactMap(PageSection.init(rawValue:))) }, { $0.map(\.rawValue).sorted() })
    static let sectionOrder = Key<[String]?>("page.order").map(PageSection.ordered, { $0.map(\.rawValue) })
    static let wideNotes = Key("notes.wide", default: false)
    static let zoom = Key("view.zoom", default: 1.0)
    static let settingsTab = Key("settings.tab", default: "").map({ SettingsTab(rawValue: $0) ?? .general }, \.rawValue)
    static let prFilter = Key("prs.filter", default: "").map({ PRFilter(rawValue: $0) ?? .active }, \.rawValue)
    static let reviewDrafts = Key("prs.reviewDrafts", default: false)
    static let githubLookback = Key("github.lookbackDays", default: AppModel.defaultLookback)
    static let pinnedOnly = Key("files.pinnedOnly", default: false)
    static let labelColors = Key("labels.colors", default: [String: String]())
    static let projectLinks = Key(json: "projects.links", default: [String: StoredProject]())
    static let projectFilter = Key(json: "projects.filter", default: ProjectFilter.all)
    static let defaultProjectName = Key("projects.defaultName", default: "Default")
}
