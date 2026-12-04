import Testing
@testable import HQKit

struct CappedCacheTests {
    @Test func keepsItsNewestEntries() {
        var cache = CappedCache<String, Int>(limit: 3)
        for (n, key) in ["a", "b", "c", "d"].enumerated() { cache[key] = n }
        #expect(cache.count == 3)
        #expect(cache["a"] == nil)
        #expect(cache["b"] == 1 && cache["c"] == 2 && cache["d"] == 3)
    }

    @Test func aKeyWrittenAgainIsTheNewest() {
        var cache = CappedCache<String, Int>(limit: 2)
        cache["a"] = 1
        cache["b"] = 2
        cache["a"] = 10
        cache["c"] = 3
        #expect(cache["a"] == 10 && cache["b"] == nil && cache["c"] == 3)
        #expect(cache.count == 2)
    }

    @Test func nilTakesAnEntryOut() {
        var cache = CappedCache<String, Int>(limit: 2)
        cache["a"] = 1
        cache["b"] = 2
        cache["a"] = nil
        cache["c"] = 3
        #expect(cache.count == 2)
        #expect(cache["b"] == 2 && cache["c"] == 3)
        cache["missing"] = nil
        #expect(cache.count == 2)
    }

    @Test func emptiedItKeepsItsLimit() {
        var cache = CappedCache<String, Int>(limit: 2)
        cache["a"] = 1
        cache["b"] = 2
        cache.removeAll()
        #expect(cache.count == 0 && cache["b"] == nil)
        for (n, key) in ["c", "d", "e"].enumerated() { cache[key] = n }
        #expect(cache.count == 2 && cache["c"] == nil && cache["e"] == 2)
    }

    @Test func holdsAtLeastOne() {
        var cache = CappedCache<Int, Int>(limit: 0)
        cache[1] = 1
        #expect(cache[1] == 1)
        cache[2] = 2
        #expect(cache.count == 1 && cache[2] == 2)
    }
}
