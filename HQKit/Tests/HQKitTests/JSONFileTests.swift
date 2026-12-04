import Foundation
import Synchronization
import Testing
@testable import HQFiles

private struct Box: Codable, Sendable, Equatable {
    var names: [String]
}

private func folder() -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "jsonfile-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func jsonFileRoundTrip() {
    let file = JSONFile<Box>(folder().appending(path: "box.json"), delay: 60)
    guard case .missing = file.read() else { return #expect(Bool(false), "a new file reads as missing") }
    file.save(Box(names: ["a"]))
    file.save(Box(names: ["a", "b"]))
    file.flush()
    guard case .read(let box) = file.read() else { return #expect(Bool(false), "the file reads back") }
    #expect(box == Box(names: ["a", "b"]))
}

@Test func jsonFileWritesAfterItsDelay() async throws {
    let file = JSONFile<Box>(folder().appending(path: "box.json"), delay: 0.05)
    file.save(Box(names: ["later"]))
    #expect(!FileManager.default.fileExists(atPath: file.url.path))
    try await Task.sleep(for: .milliseconds(300))
    guard case .read(let box) = file.read() else { return #expect(Bool(false), "written after the delay") }
    #expect(box.names == ["later"])
}

@Test func jsonFileThatDoesNotDecodeGoesAside() throws {
    let dir = folder()
    let url = dir.appending(path: "box.json")
    try Data("not json".utf8).write(to: url)
    let file = JSONFile<Box>(url)
    guard case .unreadable(let aside, _) = file.read(), let aside else { return #expect(Bool(false), "unreadable, moved aside") }
    #expect(!FileManager.default.fileExists(atPath: url.path))
    #expect(aside.lastPathComponent.hasPrefix("box.unreadable-") && aside.pathExtension == "json")
    #expect((try? String(contentsOf: aside, encoding: .utf8)) == "not json")
}

@Test func jsonFileWriteFailureIsReported() {
    let blocker = folder().appending(path: "blocker")
    try? Data().write(to: blocker)
    let lines = Lines()
    let file = JSONFile<Box>(blocker.appending(path: "box.json"), failed: { lines.add($0) })
    file.save(Box(names: []))
    file.flush()
    #expect(lines.all.first?.hasPrefix("couldn't save box.json") == true)
}

private final class Lines: Sendable {
    private let lines = Mutex<[String]>([])
    func add(_ line: String) { lines.withLock { $0.append(line) } }
    var all: [String] { lines.withLock { $0 } }
}
