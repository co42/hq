import Foundation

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
}
