import AppKit

/// Watches the main thread from a thread of its own (T-683): when an ask goes unanswered for 2 s, HQ samples itself once into
/// hang-<time>.txt beside its logs; once it answers, hangs.log says how long it held and where its stack is. A main thread
/// macOS throttled (HQ napped off screen) only waited for the CPU: its line says so, with no sample (T-995).
final class HangWatch: @unchecked Sendable {
    nonisolated static let shared = HangWatch()
    /// How long the main thread may stay silent, and how long its sample runs: shorter in the self-test.
    nonisolated(unsafe) static var limit: TimeInterval = 2
    nonisolated(unsafe) static var sampleSeconds = 2
    /// The hang samples kept: the oldest go.
    nonisolated static let kept = 10
    /// A throttled thread's highest priority (MAXPRI_THROTTLE): an app napped or in the background.
    nonisolated static let throttled: Int32 = 4
    /// The stalls seen, for the self-test: how long each held, its sample and the sample(1) writing it, and whether napped.
    static var stalls: [(seconds: Double, sample: URL?, sampler: Process?, napped: Bool)] = []

    private let lock = NSLock()
    nonisolated(unsafe) private var answered = CACurrentMediaTime()
    /// A stall: when the main thread was asked, its sample and the sample(1) writing it.
    typealias Stall = (since: Double, sample: URL?, sampler: Process?)
    nonisolated(unsafe) private var stalled: Stall?
    nonisolated(unsafe) private var late: TimeInterval = 0

    /// The stall going on, from the moment it passes the limit until the main thread answers again.
    nonisolated var current: Stall? { lock.withLock { stalled } }

    /// The watch's next sleep overruns by this much, as a napped app's coalesced timer does: for the self-test.
    nonisolated func oversleep(_ seconds: TimeInterval) { lock.withLock { late = seconds } }

    func start() {
        let folder = Store.isOverridden ? Store.directory : URL.libraryDirectory.appending(path: "Logs/HQ", directoryHint: .isDirectory)
        let main = pthread_mach_thread_np(pthread_self())
        Thread.detachNewThread { [self] in watch(main, samplesIn: folder) }
    }

    /// The silence runs from the ask, never from the last answer: the watch waking late is no silence of the main thread's.
    nonisolated private func watch(_ main: thread_act_t, samplesIn folder: URL) {
        var asked: Double?, cpu = 0.0, napped = false
        while true {
            Thread.sleep(forTimeInterval: 0.25 + lock.withLock { defer { late = 0 }; return late })
            let thread = Self.state(of: main), now = CACurrentMediaTime(), last = lock.withLock { answered }
            let throttled = (thread?.priority ?? .max) <= Self.throttled
            if let since = asked, last >= since {
                asked = nil
                if let stall = current {
                    lock.withLock { stalled = nil }
                    report(seconds: last - since, cpu: (thread?.cpu ?? cpu) - cpu, napped: napped, stall: stall)
                }
            }
            guard let since = asked else {
                (asked, cpu, napped) = (now, thread?.cpu ?? 0, throttled)
                DispatchQueue.main.async { [self] in lock.withLock { answered = CACurrentMediaTime() } }
                continue
            }
            napped = napped || throttled
            if current == nil, now - since >= Self.limit {
                let sample = napped ? nil : Self.sample(in: folder)
                lock.withLock { stalled = (since, sample?.file, sample?.process) }
            }
        }
    }

    nonisolated private func report(seconds: Double, cpu: Double, napped: Bool, stall: Stall) {
        var load = 0.0
        getloadavg(&load, 1)
        let held = String(format: "%.1f", seconds), how = String(format: "%.1f s on the CPU, load %.0f on %d cores", cpu, load,
                                                                  ProcessInfo.processInfo.activeProcessorCount)
        let line = napped ? "main thread napped \(held) s: macOS throttled it, so it waited for the CPU (\(how)); not a stall"
            : "main thread stalled \(held) s (\(how)); its stack: \(stall.sample?.path ?? "no sample")"
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                Self.stalls.append((seconds, stall.sample, stall.sampler, napped))
                AppLog.write(line, to: "hangs.log")
            }
        }
    }

    /// The main thread's CPU time so far and its scheduling priority now.
    nonisolated private static func state(of thread: thread_act_t) -> (cpu: Double, priority: Int32)? {
        var info = thread_extended_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_extended_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { thread_info(thread, thread_flavor_t(THREAD_EXTENDED_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return (Double(info.pth_user_time + info.pth_system_time) / 1e9, info.pth_curpri)
    }

    /// `sampleSeconds` of HQ's threads from sample(1), every 10 ms, written in the background: the main thread's stack while it hangs.
    nonisolated private static func sample(in folder: URL) -> (file: URL, process: Process)? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("hang-") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in old.dropLast(kept - 1) { try? FileManager.default.removeItem(at: file) }
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let file = folder.appending(path: "hang-\(stamp).txt")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        process.arguments = ["\(ProcessInfo.processInfo.processIdentifier)", "\(sampleSeconds)", "10", "-mayDie", "-file", file.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        return (file, process)
    }
}
