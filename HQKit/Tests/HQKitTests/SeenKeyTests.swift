import Testing
@testable import HQKit

struct SeenKeyTests {
    let pr = "https://github.com/acme/registry/pull/418"

    @Test func storedAsBefore() {
        #expect(SeenKey.read(pr).rawValue == "read:\(pr)")
        #expect(SeenKey.dismissed(pr).rawValue == "dismiss:\(pr)")
        #expect(SeenKey.blink("5d0c2e7a").rawValue == "blink:5d0c2e7a")
    }

    @Test func readBackWithTheColonsOfItsAddress() {
        for key in [SeenKey.read(pr), .dismissed(pr), .blink("5d0c2e7a")] {
            #expect(SeenKey(rawValue: key.rawValue) == key)
        }
    }

    @Test func aKindNoLongerKeptReadsAsNone() {
        #expect(SeenKey(rawValue: "review:\(pr)") == nil)
        #expect(SeenKey(rawValue: "read") == nil)
    }
}
