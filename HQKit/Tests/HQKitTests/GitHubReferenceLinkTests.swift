import Foundation
import Testing
@testable import HQKit

/// `owner/repo#43` in text links to its issue or PR on GitHub (T-987): as words, never in code, addresses or links.
struct GitHubReferenceLinkTests {
    private func links(_ text: String) -> [String] {
        Markdown.blocks(text).flatMap { block -> [String] in
            guard case .paragraph(let parsed) = block else { return [] }
            return parsed.runs.compactMap { $0.link?.absoluteString }
        }
    }

    @Test func aReferenceAsAWordLinks() {
        #expect(links("Fixed in acme/registry#43 and (acme/cdn.edge#7).")
                == ["https://github.com/acme/registry/issues/43", "https://github.com/acme/cdn.edge/issues/7"])
    }

    @Test func itsWordsStayTheReference() {
        guard case .paragraph(let parsed)? = Markdown.blocks("See acme/registry#43.").first else { return #expect(Bool(false)) }
        #expect(parsed.runs.filter { $0.link != nil }.map { String(parsed[$0.range].characters) }.joined() == "acme/registry#43")
    }

    @Test func notInCodeAddressesOrLinks() {
        let text = "Code `a/b#1`, https://github.com/a/b#2, [a/b#3](https://x.y), [see](https://x.y/a/b#4), x@a/b#5, a/b#6x"
        #expect(links(text) == ["https://github.com/a/b#2", "https://x.y", "https://x.y/a/b#4"])
        #expect(links("```\na/b#7\n```").isEmpty)
    }

    @Test func besideATaskKey() {
        #expect(links("T-12 waits on a/b#9") == ["hq-task:12", "https://github.com/a/b/issues/9"])
    }
}
