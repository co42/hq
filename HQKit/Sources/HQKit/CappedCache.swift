import Foundation

/// A cache that keeps its newest `limit` entries: one more, and the oldest goes.
public struct CappedCache<Key: Hashable, Value> {
    public let limit: Int
    private var values: [Key: Value] = [:]
    /// The keys, oldest first.
    private var order: [Key] = []

    public init(limit: Int) {
        self.limit = max(1, limit)
    }

    public var count: Int { values.count }

    public mutating func removeAll() {
        values.removeAll()
        order.removeAll()
    }

    /// Writing a key again makes it the newest; writing nil takes it out.
    public subscript(key: Key) -> Value? {
        get { values[key] }
        set {
            let had = newValue.map { values.updateValue($0, forKey: key) != nil } ?? (values.removeValue(forKey: key) != nil)
            if had { order.removeAll { $0 == key } }
            guard newValue != nil else { return }
            order.append(key)
            if order.count > limit { values.removeValue(forKey: order.removeFirst()) }
        }
    }
}

extension CappedCache: Sendable where Key: Sendable, Value: Sendable {}
