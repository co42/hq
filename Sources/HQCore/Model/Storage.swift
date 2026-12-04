import Foundation
import HQFiles
import HQKit

/// HQ's store (PLAN.md §2): what has no note of its own, as JSON files in `Store.directory`, each written whole and
/// atomically off the main thread a second after its last change. The app is their only writer.
final class Storage {
    let sessions: JSONFile<[SessionItem]>
    let artifacts: JSONFile<[ArtifactItem]>
    /// Seen marks by their key's raw value.
    let seen: JSONFile<[String: Date]>
    /// Pings and reminders (`NoticeStore`).
    let reminders: JSONFile<NoticeStore>
    /// GitHub's last answer, shown while the next one comes.
    let github: JSONFile<GitHubSnapshot>
    let slack: JSONFile<SlackCache>

    init(directory: URL = Store.directory) {
        sessions = Self.file(directory, "sessions.json")
        artifacts = Self.file(directory, "artifacts.json")
        seen = Self.file(directory, "seen.json")
        reminders = Self.file(directory, AppModel.noticesFile, encoder: AppModel.noticeEncoder, decoder: AppModel.noticeDecoder)
        github = Self.file(directory, "github.json")
        slack = Self.file(directory, "slack.json")
    }

    /// One of HQ's files: a write that fails says so in store.log.
    static func file<Value>(_ directory: URL, _ name: String, encoder: JSONEncoder = JSONEncoder(),
                            decoder: JSONDecoder = JSONDecoder()) -> JSONFile<Value> {
        JSONFile(directory.appending(path: name), encoder: encoder, decoder: decoder) { line in
            Task { @MainActor in AppLog.write(line, to: "store.log") }
        }
    }

    struct Loaded {
        var sessions: [SessionItem] = []
        var artifacts: [ArtifactItem] = []
        var seen: [SeenKey: Date] = [:]
        /// Files that didn't read, moved aside.
        var aside: [String] = []
    }

    /// What the files hold, at launch. With no sessions.json, v21's store once (`StoreImport`), written to the files at once.
    func load(importing store: URL = Store.url) -> Loaded {
        let stored = sessions.read()
        if case .missing = stored, FileManager.default.fileExists(atPath: store.path) { // io: ok once at launch
            return importStore(store)
        }
        var loaded = Loaded()
        loaded.sessions = value(stored, sessions.url, &loaded.aside) ?? []
        loaded.artifacts = value(artifacts.read(), artifacts.url, &loaded.aside) ?? []
        // A mark of a kind HQ no longer keeps is left out, and goes at the next save.
        loaded.seen = Dictionary((value(seen.read(), seen.url, &loaded.aside) ?? [:]).compactMap { key, date in SeenKey(rawValue: key).map { ($0, date) } },
                                 uniquingKeysWith: max)
        return loaded
    }

    private func importStore(_ store: URL) -> Loaded {
        switch StoreImport.read(store) {
        case .success(let old):
            save(sessions: old.sessions, artifacts: old.artifacts, seen: old.seen)
            flush()
            AppLog.write("imported \(old.sessions.count) sessions, \(old.artifacts.count) artifacts and \(old.seen.count) seen marks from \(store.lastPathComponent)",
                         to: "store.log")
            return Loaded(sessions: old.sessions, artifacts: old.artifacts, seen: old.seen)
        case .failure(let error):
            AppLog.write("couldn't import \(store.lastPathComponent): \(error)", to: "store.log")
            return Loaded()
        }
    }

    private func value<Value>(_ read: JSONFile<Value>.Read, _ url: URL, _ aside: inout [String]) -> Value? {
        switch read {
        case .missing: return nil
        case .read(let value): return value
        case .unreadable(let moved, let error):
            AppLog.write("moved \(url.lastPathComponent) aside\(moved.map { " to \($0.lastPathComponent)" } ?? ""): HQ couldn't read it: \(error)",
                         to: "store.log")
            if let moved { aside.append(moved.path) }
            return nil
        }
    }

    func save(sessions: [SessionItem]? = nil, artifacts: [ArtifactItem]? = nil, seen: [SeenKey: Date]? = nil) {
        if let sessions { self.sessions.save(sessions) }
        if let artifacts { self.artifacts.save(artifacts) }
        if let seen { self.seen.save(Dictionary(uniqueKeysWithValues: seen.map { ($0.key.rawValue, $0.value) })) }
    }

    /// What waits written now: HQ quits, or a check reads the files.
    func flush() {
        sessions.flush()
        artifacts.flush()
        seen.flush()
        reminders.flush()
        github.flush()
        slack.flush()
    }
}
