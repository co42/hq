import Foundation
import Testing
@testable import HQKit

@Test("Elapsed times stay short", arguments: [
    (20, "<1m", "less than a minute"), (60, "1m", "1 minute"), (240, "4m", "4 minutes"), (7_200, "2h", "2 hours"),
    (86_399, "23h", "23 hours"), (86_400, "1d", "1 day"), (3 * 86_400, "3d", "3 days"), (13 * 86_400, "13d", "13 days"),
    (21 * 86_400, "3w", "3 weeks"), (59 * 86_400, "8w", "8 weeks"), (60 * 86_400, "2mo", "2 months"),
    (364 * 86_400, "12mo", "12 months"), (365 * 86_400, "1y", "1 year"), (800 * 86_400, "2y", "2 years"),
] as [(TimeInterval, String, String)])
func elapsed(_ seconds: TimeInterval, short: String, long: String) {
    let now = Date.now
    #expect(Elapsed.short(from: now.addingTimeInterval(-seconds), to: now) == short)
    #expect(Elapsed.long(from: now.addingTimeInterval(-seconds), to: now) == long)
}

/// The next change is the first moment the short text reads otherwise: never a tick before it, never one past it.
@Test("A row's clock moves when its text does", arguments: [
    20, 59, 60, 61, 3_599, 3_600, 7_000, 86_399, 86_400, 12 * 86_400 + 5, 13 * 86_400, 20 * 86_400, 58 * 86_400, 59 * 86_400 + 9,
    60 * 86_400, 200 * 86_400, 364 * 86_400, 365 * 86_400, 400 * 86_400,
] as [TimeInterval])
func elapsedNextChange(_ seconds: TimeInterval) {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let now = start.addingTimeInterval(seconds)
    let next = Elapsed.nextChange(from: start, after: now)
    #expect(next > now)
    #expect(Elapsed.short(from: start, to: next) != Elapsed.short(from: start, to: now))
    #expect(Elapsed.short(from: start, to: next.addingTimeInterval(-1)) == Elapsed.short(from: start, to: now))
}
