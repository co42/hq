import AppKit

/// Where HQ keeps its data: ~/Library/Application Support/HQ/. APP_STORE moves it (tests, snapshots).
enum Store {
    /// APP_STORE, read once at launch: another store than the user's.
    nonisolated private static let overridden: String? = ProcessInfo.processInfo.environment["APP_STORE"].flatMap { $0.isEmpty ? nil : $0 }
    nonisolated static let isOverridden = overridden != nil

    /// Test runs stay behind the user's windows, never take focus and have no Dock icon, unless HQ_FOREGROUND=1.
    static let background = isOverridden && ProcessInfo.processInfo.environment["HQ_FOREGROUND"] != "1"

    nonisolated static var url: URL {
        if let path = overridden {
            return URL(fileURLWithPath: path)
        }
        return directory.appending(path: "HQ.store")
    }

    /// Where HQ keeps its files: Application Support, or beside a test store in /tmp.
    nonisolated static var directory: URL {
        if let path = overridden {
            let dir = URL(fileURLWithPath: path + ".d", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let dir = URL.applicationSupportDirectory.appending(path: "HQ", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A file HQ can't read, renamed beside itself (`notifications.unreadable-20261111-0930.json`) so nothing writes
    /// over it; with its SQLite companions for the store. Nil when it couldn't be moved.
    static func moveAside(_ url: URL) -> URL? {
        let stamp = Date.now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
                                                 timeZone: .current, calendar: .current))
        let ext = url.pathExtension
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp)").appendingPathExtension(ext)
        guard (try? FileManager.default.moveItem(at: url, to: aside)) != nil else { return nil }
        for suffix in ["-shm", "-wal"] {
            try? FileManager.default.moveItem(atPath: url.path + suffix, toPath: aside.path + suffix)
        }
        AppLog.write("moved \(url.lastPathComponent) aside to \(aside.lastPathComponent): HQ couldn't read it", to: "store.log")
        return aside
    }
}
