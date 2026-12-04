import Foundation
import HQKit
import SwiftData
@testable import HQCore

/// HQ's store: sessions, artifacts and seen marks as JSON files, read back as they were; one that doesn't read goes aside;
/// v21's SwiftData store imported once.
extension SelfTest {
    static func storageChecks() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "hq-selftest-store-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date.now
        let sessions = (0..<3).map { index in
            SessionItem(id: "5eed0485-0000-4000-8000-00000000000\(index)", customName: "Stored \(index)",
                        live: SessionLive(status: SessionStatus(state: index == 0 ? .waiting(.plan) : .idle, since: now), question: "Go?"),
                        cwd: "~/code", repo: "repo", branch: "main", started: now, faceSalt: 7, links: ["https://github.com/acme/repo/pull/1"],
                        parent: index == 2 ? "5eed0485-0000-4000-8000-000000000000" : nil, project: "Registry")
        }
        let artifacts = [ArtifactItem(id: URL(string: "https://claude.ai/artifact/1")!, title: "Plan", published: now, tasks: [12], pinned: true)]
        let seen: [SeenKey: Date] = [.read("https://github.com/acme/repo/pull/1"): now]
        let storage = Storage(directory: dir)
        let missing = dir.appending(path: "no-store")
        check("a new store loads empty", storage.load(importing: missing).sessions.isEmpty)
        storage.save(sessions: sessions, artifacts: artifacts, seen: seen)
        storage.flush()
        let loaded = Storage(directory: dir).load(importing: missing)
        check("sessions, artifacts and seen marks read back as they were saved", loaded.sessions == sessions && loaded.artifacts == artifacts
              && loaded.seen == seen && loaded.aside.isEmpty, "\(loaded.sessions.count) sessions, \(loaded.artifacts.count) artifacts, \(loaded.seen.count) marks")

        try? Data("{".utf8).write(to: dir.appending(path: "sessions.json"))
        AppLog.expected.append("moved sessions.json aside")
        let broken = Storage(directory: dir).load(importing: missing)
        check("a file that doesn't read goes aside, the others still read", broken.sessions.isEmpty && broken.artifacts == artifacts
              && broken.aside.count == 1 && broken.aside.allSatisfy { FileManager.default.fileExists(atPath: $0) }, "\(broken.aside)")
        importChecks(now)
        logChecks()
    }

    /// v21's store, a session in two rows: imported once, the newer row kept, the store left as it was.
    private static func importChecks(_ now: Date) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "hq-selftest-import-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = dir.appending(path: "HQ.store")
        do {
            let container = try ModelContainer(for: SessionRecord.self, ArtifactRecord.self, SeenRecord.self, configurations: ModelConfiguration(url: store))
            let context = ModelContext(container)
            for (index, name) in ["Old", "New", "Other"].enumerated() {
                let record = SessionRecord(sessionID: index == 2 ? "5eed0485-0000-4000-8000-0000000000ff" : "5eed0485-0000-4000-8000-0000000000ee")
                record.customName = name
                record.lastActivity = now.addingTimeInterval(Double(index) * 60)
                record.stateKey = index == 2 ? "ended" : "idle"
                context.insert(record)
            }
            let artifact = ArtifactRecord(url: "https://claude.ai/artifact/2")
            artifact.title = "Imported"
            context.insert(artifact)
            context.insert(SeenRecord(key: "read:https://github.com/acme/repo/pull/2", seenAt: now))
            context.insert(SeenRecord(key: "review:gone", seenAt: now))
            try context.save()
        } catch {
            return check("a v21 store is made for the import", false, "\(error)")
        }
        AppLog.expected.append("imported 2 sessions")
        let imported = Storage(directory: dir).load(importing: store)
        let ended = imported.sessions.first { $0.id.hasSuffix("ff") }
        check("v21's store is imported: one session per id, the newer row, an ended one closed, its artifacts and marks",
              imported.sessions.count == 2 && imported.sessions.first { $0.id.hasSuffix("ee") }?.customName == "New" && ended?.closedAt != nil
              && imported.artifacts.map(\.title) == ["Imported"] && imported.seen.keys.map(\.rawValue) == ["read:https://github.com/acme/repo/pull/2"],
              "\(imported.sessions.map { $0.customName ?? "" }), \(imported.artifacts.count), \(imported.seen.keys.map(\.rawValue))")
        check("and written to the files at once, the store left in place", FileManager.default.fileExists(atPath: dir.appending(path: "sessions.json").path)
              && FileManager.default.fileExists(atPath: store.path))
        let files = Storage(directory: dir)
        files.save(sessions: [])
        files.flush()
        check("the next launch reads the files, not the store", Storage(directory: dir).load(importing: store).sessions.isEmpty)
    }


    /// HQ's logs stay small: a line repeated is written once with its count, and a log past its cap keeps its newest half (T-512).
    private static func logChecks() {
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "hq-selftest-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: file) }
        for _ in 0..<500 { AppLog.record("Working ends", at: .now, in: file) }
        AppLog.record("Another line", at: .now, in: file)
        let lines: [Substring] = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n")
        check("a line repeated 500 times is written once, then its count", lines.count == 3 && lines[1].hasSuffix("(the line above 499 more times)"),
              lines.joined(separator: " | "))
        let line = Data((String(repeating: "x", count: 99) + "\n").utf8)
        for _ in 0..<1000 { AppLog.append(line, to: file, cap: 10_000) }
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? -1
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let kept: [Substring] = text.split(separator: "\n")
        check("a log past its cap keeps its newest half, whole lines, and says older ones went", size > 0 && size <= 10_000
              && text.hasPrefix("(older lines dropped") && kept.dropFirst().allSatisfy { $0.count == 99 }, "\(size) bytes")
    }
}

extension SelfTest {
    /// A v21 store (HQ_OLD_STORE, a copy of the user's) imports, with its sessions, artifacts and seen marks.
    static func oldStore() {
        guard let path = ProcessInfo.processInfo.environment["HQ_OLD_STORE"], !path.isEmpty else { return }
        switch StoreImport.read(URL(fileURLWithPath: path)) {
        case .success(let old):
            check("an older store imports with its sessions", !old.sessions.isEmpty,
                  "\(old.sessions.count) sessions, \(old.artifacts.count) artifacts, \(old.seen.count) seen marks")
            check("its ended sessions are closed", old.sessions.filter { $0.status.state == .ended }.allSatisfy { $0.closedAt != nil })
        case .failure(let error):
            check("an older store imports with its sessions", false, "\(error)")
        }
    }
}
