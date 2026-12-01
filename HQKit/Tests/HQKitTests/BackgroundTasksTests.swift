import Foundation
import Testing
@testable import HQKit

private let lines = [
    #"{"type":"user","toolUseResult":{"stdout":"","backgroundTaskId":"bkokex8jp"}}"#,
    #"{"type":"user","toolUseResult":{"stdout":"","backgroundTaskId":"bd6kqf7fg","timedOutAfterMs":120000}}"#,
    #"{"type":"user","toolUseResult":{"taskId":"b6emd4t3y","timeoutMs":300000,"persistent":false}}"#,
    #"{"type":"user","toolUseResult":{"isAsync":true,"status":"async_launched","agentId":"ae810fd68b52dc819"}}"#,
    #"{"type":"user","toolUseResult":{"status":"completed","agentId":"a71395aa9b92fd750"}}"#,
    #"{"type":"assistant","message":{"content":[{"type":"text","text":"<task-notification><task-id>bkokex8jp</task-id>"}]}}"#,
]

@Test func backgroundTasksLaunchedAndNotEnded() {
    var tasks = BackgroundTasks()
    tasks.read(Data((lines.joined(separator: "\n") + "\n").utf8))
    #expect(tasks.launched == ["bkokex8jp", "bd6kqf7fg", "b6emd4t3y", "ae810fd68b52dc819"])
    #expect(tasks.running == 4)
    let ends = [
        #"{"type":"queue-operation","operation":"enqueue","content":"<task-notification>\n<task-id>bkokex8jp</task-id>\n<status>completed</status>"}"#,
        #"{"type":"attachment","attachment":{"type":"queued_command","prompt":"<task-notification>\n<task-id>ae810fd68b52dc819</task-id>\n<status>killed</status>"}}"#,
        #"{"type":"user","toolUseResult":{"message":"Successfully stopped task: b6emd4t3y (sleep 9)","task_id":"b6emd4t3y","task_type":"local_bash"}}"#,
    ]
    tasks.read(Data((ends.joined(separator: "\n") + "\n").utf8))
    #expect(tasks.running == 1)
    #expect(BackgroundTasks.phrase(tasks.running) == "1 background task")
    #expect(BackgroundTasks.phrase(2) == "2 background tasks")
    tasks.endAll()
    #expect(tasks.running == 0)
    tasks.read(Data((lines[0] + "\n").utf8))
    #expect(tasks.running == 0)
}

@Test func backgroundTasksReadOnlyWholeNewLines() throws {
    let path = NSTemporaryDirectory() + "transcript-\(UUID().uuidString).jsonl"
    defer { try? FileManager.default.removeItem(atPath: path) }
    try (lines[0] + "\n" + lines[1].prefix(30)).write(toFile: path, atomically: true, encoding: .utf8)
    var tasks = BackgroundTasks()
    tasks.read(path: path)
    #expect(tasks.running == 1)
    #expect(tasks.offset == UInt64(lines[0].utf8.count + 1))
    try (lines[0] + "\n" + lines[1] + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    tasks.read(path: path)
    #expect(tasks.launched == ["bkokex8jp", "bd6kqf7fg"])
    // Rewritten shorter: read again from its start.
    try (lines[2] + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    tasks.read(path: path)
    #expect(tasks.launched == ["b6emd4t3y"])
    tasks.read(path: path + ".none")
    #expect(tasks.running == 1)
}
