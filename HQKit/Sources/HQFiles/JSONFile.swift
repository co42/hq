import Foundation
import Synchronization

/// One JSON file of HQ's (sessions.json, reminders.json…): read once at launch, written whole and atomically on a queue of
/// its own, a while after the last change, so the main thread never encodes or writes it.
public final class JSONFile<Value: Codable & Sendable>: Sendable {
    public enum Read: Sendable {
        case missing
        case read(Value)
        /// It didn't decode: moved aside (nil when it couldn't be), so nothing writes over it.
        case unreadable(movedTo: URL?, error: String)

        /// What it read, if it did.
        public var value: Value? {
            if case .read(let value) = self { value } else { nil }
        }
    }

    public let url: URL
    private let encode: @Sendable (Value) throws -> Data
    private let decode: @Sendable (Data) throws -> Value
    private let delay: Double
    private let failed: @Sendable (String) -> Void
    private let queue: DispatchQueue
    private let pending = Mutex<Pending>(Pending())

    private struct Pending: Sendable {
        var value: Value?
        var scheduled = false
    }

    /// `failed` gets a line for the store's log when a write fails.
    public init(_ url: URL, encoder: JSONEncoder = JSONEncoder(), decoder: JSONDecoder = JSONDecoder(), delay: Double = 1,
                failed: @escaping @Sendable (String) -> Void = { _ in }) {
        self.url = url
        encode = { try encoder.encode($0) }
        decode = { try decoder.decode(Value.self, from: $0) }
        self.delay = delay
        self.failed = failed
        queue = DispatchQueue(label: "hq.json.\(url.lastPathComponent)", qos: .utility)
    }

    /// What the file holds. A file that doesn't decode goes aside.
    public func read() -> Read {
        guard let data = try? Data(contentsOf: url) else { return .missing }
        do {
            return .read(try decode(data))
        } catch {
            return .unreadable(movedTo: Self.moveAside(url), error: "\(error)")
        }
    }

    /// Writes `value` after the delay; a newer one given meanwhile takes its place.
    public func save(_ value: Value) {
        let schedule = pending.withLock { pending in
            pending.value = value
            defer { pending.scheduled = true }
            return !pending.scheduled
        }
        guard schedule else { return }
        queue.asyncAfter(deadline: .now() + delay) { self.write() }
    }

    /// Writes what waits now and returns once it's on disk: at quit, or before a check reads the file.
    public func flush() {
        queue.sync { write() }
    }

    private func write() {
        let value = pending.withLock { pending in
            defer { pending = Pending() }
            return pending.value
        }
        guard let value else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encode(value).write(to: url, options: .atomic)
        } catch {
            failed("couldn't save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// A file HQ can't read, renamed beside itself (`reminders.unreadable-20261111-0930.json`) with its `companions` (a
    /// store's `-wal`, `-shm`). Nil when it couldn't be moved.
    public static func moveAside(_ url: URL, companions: [String] = [], now: Date = .now) -> URL? {
        let stamp = now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
                                            timeZone: .current, calendar: .current))
        let ext = url.pathExtension
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp)").appendingPathExtension(ext)
        guard (try? FileManager.default.moveItem(at: url, to: aside)) != nil else { return nil }
        for suffix in companions {
            try? FileManager.default.moveItem(atPath: url.path + suffix, toPath: aside.path + suffix)
        }
        return aside
    }
}
