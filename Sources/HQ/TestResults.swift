import Foundation

/// What a test copy judged and measured, in `$APP_STORE.results.tsv` for the tools to read (tools/gate-report.sh), a line
/// each, tab-separated: `PASS|FAIL|SKIP name detail`, `GROUP name seconds`, `METRIC name value unit`, `LOG file line`, and
/// `END harness` once the run finished. Each line is also printed as the run's log has always shown it.
enum TestResults {
    /// The file, added to (the tool that starts the copy removes it first); none outside a test copy.
    private static let file: FileHandle? = {
        guard let store = ProcessInfo.processInfo.environment["APP_STORE"], !store.isEmpty else { return nil }
        let path = store + ".results.tsv"
        guard FileManager.default.fileExists(atPath: path) || FileManager.default.createFile(atPath: path, contents: nil) else { return nil }
        return FileHandle(forWritingAtPath: path)
    }()

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
        write(ok ? "PASS" : "FAIL", name, detail)
    }

    static func skip(_ name: String, because reason: String) {
        print("SKIP \(name): \(reason)")
        write("SKIP", name, reason)
    }

    /// A group of checks and how long it took; `note` goes in the log only.
    static func group(_ name: String, seconds: Double, note: String = "") {
        print(String(format: "GROUP %@ %.1fs", name, seconds) + (note.isEmpty ? "" : ", \(note)"))
        write("GROUP", name, String(format: "%.1f", seconds))
    }

    /// A measure a tool judges against its budget (tools/perf.sh): not printed, the run's own lines say it.
    static func metric(_ name: String, _ value: Double, _ unit: String) {
        write("METRIC", name, String(format: "%.3f", value), unit)
    }

    /// A line a log got in a test copy: one in outline.log is a defect found at run time.
    static func log(_ name: String, _ line: String) {
        write("LOG", name, line)
    }

    /// The run finished: a file without this line is a copy that crashed or hung.
    static func end(_ harness: String) {
        write("END", harness)
        try? file?.synchronize()
    }

    private static func write(_ fields: String...) {
        let line = fields.map { $0.replacing(/[\t\n\r]+/, with: " ") }.joined(separator: "\t") + "\n"
        // At the end: a tool may add its own lines meanwhile (tools/perf.sh's measures).
        _ = try? file?.seekToEnd()
        file?.write(Data(line.utf8))
    }
}
