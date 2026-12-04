import Foundation

/// Runs a tool and waits for it, off the main thread: its exit status, what it printed and what it said on stderr,
/// both read at once so neither pipe fills. The live World's processes go through it; a test copy runs none.
nonisolated enum Shell {
    struct Result: Sendable {
        /// The tool's exit status; -1 when it didn't start, `errors` saying why.
        let status: Int32
        let output: Data
        let errors: Data

        var ok: Bool { status == 0 }
        var out: String { String(decoding: output, as: UTF8.self) }
        var err: String { String(decoding: errors, as: UTF8.self) }
    }

    /// `environment` adds to this process's own.
    static func run(_ tool: String, _ arguments: [String], environment: [String: String] = [:]) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch { return Result(status: -1, output: Data(), errors: Data(error.localizedDescription.utf8)) }
        let errors = Collected()
        let stderr = err.fileHandleForReading
        let read = DispatchGroup()
        DispatchQueue.global().async(group: read) { errors.data = stderr.readDataToEndOfFile() }
        let output = out.fileHandleForReading.readDataToEndOfFile()
        read.wait()
        process.waitUntilExit()
        return Result(status: process.terminationStatus, output: output, errors: errors.data)
    }

    /// What stderr said, written by its reader before the group it leaves is waited on.
    private final class Collected: @unchecked Sendable {
        var data = Data()
    }
}
