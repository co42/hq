import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Numbers

    /// Numbers show in the mono face (DESIGN.md §12): the runs `Text(numbers:in:)` sets, and identifiers whole in every locale.
    static func numberChecks(_ model: AppModel) {
        let lines: [(String, [String])] = [
            ("registry #5849 · co42", ["#5849"]), ("acme/registry#5849", ["#5849"]), ("Working · 44m", ["44m"]),
            ("Opus VH · 442k", ["442k"]), ("Waiting · <1m", ["<1m"]), ("12mo", ["12mo"]), ("Sat 9:00", ["9:00"]),
            ("3 of 12", ["3", "12"]), ("+3 more", ["+3"]), ("T-1209, deleted", ["T-1209"]), ("Strength 60%", ["60%"]),
            ("v23-mono", []), ("2fa", []), ("467c794d", []), ("AT-12", []), ("x-2", []),
        ]
        let wrong = lines.compactMap { line, want -> String? in
            let found = KitType.numbers(in: line).map { String(line[$0]) }
            return found == want ? nil : "\(line): \(found)"
        }
        check("the numbers in a line are its keys, PR numbers, counts, times and sizes, not a word's digits", wrong.isEmpty, wrong.joined(separator: "; "))

        let text = KitType.secondary.numbered("registry #5849 · co42")
        let mono = text.runs.filter { $0.font == KitType.secondary.monoFont }.map { String(text[$0.range].characters) }
        check("a number's run is in the role's mono font, the rest in the role's", mono == ["#5849"], "\(mono)")

        let item = GitHubItem(url: "https://github.com/acme/registry/pull/5849", kind: .pullRequest, number: 5849, repo: "acme/registry",
                              title: "Retry budget", author: "noor", state: .open, updatedAt: .now)
        var french = EnvironmentValues()
        french.locale = Locale(identifier: "fr_FR")
        let byline = PRByline.text(item, on: 5848)._resolveText(in: french)
        check("a PR's byline keeps its numbers whole where the locale groups digits (T-1211)",
              byline == "registry #5849 · noor · on #5848", byline)

        let mono11 = KitType.meta.nsFont, sans11 = KitType.secondary.nsFont
        check("mono beside its role sits on the same baseline at the same size",
              mono11.pointSize == sans11.pointSize && abs(mono11.capHeight - sans11.capHeight) < 0.01 && abs(mono11.ascender - sans11.ascender) < 0.01,
              "mono \(mono11.pointSize) cap \(mono11.capHeight), sans \(sans11.pointSize) cap \(sans11.capHeight)")
    }
}
