import Foundation
import Testing
@testable import HQKit

// MARK: Addresses

/// What an address is: its PR's own address, its item line's kind and key, a Slack link, an item's own address.
@Test(arguments: [
    ("https://github.com/acme/registry/pull/7", "https://github.com/acme/registry/pull/7", "PR acme/registry#7", false, true),
    (" https://github.com/acme/registry/pull/7/files?w=1#diff \n", "https://github.com/acme/registry/pull/7", nil, false, false),
    ("https://github.com/acme/registry/pull/7/files", "https://github.com/acme/registry/pull/7", "PR acme/registry#7", false, false),
    ("https://github.com/acme/registry/pull/7/commits", "https://github.com/acme/registry/pull/7", "PR acme/registry#7", false, false),
    ("https://github.com/acme/registry/issues/77", nil, "Issue acme/registry#77", false, true),
    ("https://github.com/acme/registry/pull/7x", nil, nil, false, false),
    ("https://github.com/acme/registry/pulls", nil, nil, false, false),
    ("https://github.com/acme/registry", nil, nil, false, false),
    ("http://github.com/acme/registry/pull/7", nil, nil, false, false),
    ("https://example.com/acme/registry/pull/7", nil, nil, false, false),
    ("T-12", nil, nil, false, false),
    ("not a link", nil, nil, false, false),
    ("https://example.slack.com/archives/C05ABC123/p1730971234000100", nil, nil, true, false),
    ("https://example.slack.com/archives/C05ABC123", nil, nil, true, false),
    ("https://slack.com/help/articles/1", nil, nil, false, false),
    ("https://example.slack.com/archives/C05ABC123/abc", nil, nil, false, false),
    ("https://example.slack.com/client/T01/C05ABC123", nil, nil, false, false),
    ("http://example.slack.com/archives/C05ABC123/p1730971234000100", nil, nil, false, false),
] as [(String, String?, String?, Bool, Bool)])
func urlKinds(_ url: String, _ pullRequest: String?, _ item: String?, _ slack: Bool, _ isItem: Bool) {
    #expect(GitHubLinks.pullRequestURL(url) == pullRequest)
    #expect(ItemLine.github(url).map { "\($0.kind) \($0.key)" } == item)
    #expect((SlackLink(url) != nil) == slack)
    #expect(GitHubLinks.isItem(url) == isItem)
}

@Test func itemLines() {
    #expect(ItemLine.line("Task", "T-12", "Retry budget for blob uploads") == "Task T-12: Retry budget for blob uploads")
    #expect(ItemLine.line("Task", "T-12", "  ") == "Task T-12")
    #expect(ItemLine.line("Link", "https://example.com", "https://example.com") == "Link https://example.com")
    #expect(ItemLine.file("2026-11-09 - Jobs network.md") == "File \"2026-11-09 - Jobs network\"")
    #expect(ItemLine.file("plans/Push") == "File \"plans/Push\"")
}

// MARK: Slack

@Test func slackMessageLinks() {
    let message = SlackLink("https://example.slack.com/archives/C05ABC123/p1730971234000100")
    #expect(message?.host == "example.slack.com")
    #expect(message?.channel == "C05ABC123")
    #expect(message?.ts == "1730971234.000100")
    #expect(message?.threadTS == nil)
    #expect(message?.isReply == false)

    let reply = SlackLink("https://example.slack.com/archives/C05ABC123/p1730971299000200?thread_ts=1730971234.000100&cid=C05ABC123")
    #expect(reply?.ts == "1730971299.000200")
    #expect(reply?.threadTS == "1730971234.000100")
    #expect(reply?.isReply == true)

    let channel = SlackLink("https://example.slack.com/archives/C05ABC123")
    #expect(channel?.channel == "C05ABC123")
    #expect(channel?.ts == nil)

    #expect(SlackLink("https://example.slack.com/archives/D012/p1730971234000100")?.channel == "D012")
}

@Test func slackLinkInText() {
    let text = "look at https://example.slack.com/archives/C05ABC123/p1730971234000100 please"
    let found = SlackLink.find(in: text)
    #expect(found?.url == "https://example.slack.com/archives/C05ABC123/p1730971234000100")
    #expect(found.map { String(text[$0.range]) } == found?.url)
    #expect(SlackLink.find(in: "see https://github.com/acme/hq") == nil)
}

@Test func slackMessageText() {
    let message = SlackMessage(channel: "infra", author: "Noor",
                               text: "\n<@U123> can you look at <https://x.dev/a|the dashboard> in <#C1|infra> &amp; <!here>?\nmore")
    #expect(message.firstLine == "@someone can you look at the dashboard in #infra & @here?")
    #expect(message.title == "Noor in #infra: @someone can you look at the dashboard in #infra & @here?")
    #expect(SlackMessage(channel: nil, author: "Noor", text: "hi").title == "Noor: hi")
    #expect(SlackMessage(channel: nil, author: nil, text: "").title == "Slack message")
    #expect(SlackMessage(channel: "infra", author: nil, text: "").title == "#infra")
    #expect(SlackMessage.plain("<@U1|noor> <!channel> <https://a.b>") == "@noor @channel https://a.b")
}

// MARK: Links in text

/// A link the viewer draws: its words and its address.
struct Link: Equatable, Sendable, CustomStringConvertible {
    var words: String
    var url: String

    init(_ words: String, _ url: String) {
        self.words = words
        self.url = url
    }

    var description: String { "[\(words)](\(url))" }

    /// Every link in the text's blocks, in order; runs that share a link make one.
    static func all(in text: String) -> [Link] {
        var links: [Link] = []
        func add(_ text: AttributedString) {
            var last: URL?
            for run in text.runs {
                guard let url = run.link else { last = nil; continue }
                let words = String(text[run.range].characters)
                if url == last, !links.isEmpty { links[links.count - 1].words += words } else { links.append(Link(words, url.absoluteString)) }
                last = url
            }
        }
        func walk(_ blocks: [MarkdownBlock]) {
            for block in blocks {
                switch block {
                case .heading(_, let text), .paragraph(let text): add(text)
                case .list(_, _, let items): items.forEach { walk($0.blocks) }
                case .quote(let inner), .callout(_, _, _, let inner): walk(inner)
                case .table(_, let rows): rows.joined().forEach(add)
                case .code, .rule, .image, .embed: break
                }
            }
        }
        walk(Markdown.blocks(text))
        return links
    }
}

/// Task keys (T-368), GitHub references (T-987) and `[[notes]]` link as words, never in code, addresses or links.
@Test(arguments: [
    ("Split into T-47 and (T-48).", [Link("T-47", "hq-task:47"), Link("T-48", "hq-task:48")]),
    ("Code `T-1`, https://x.y/T-2, [T-3](https://x.y), [[T-4 plan]], AT-5, T-6x",
     [Link("https://x.y/T-2", "https://x.y/T-2"), Link("T-3", "https://x.y"), Link("T-4 plan", "hq-note:T-4%20plan")]),
    ("See [the canary for T-12](https://x.y) and T-13.", [Link("the canary for T-12", "https://x.y"), Link("T-13", "hq-task:13")]),
    ("Fixed in acme/registry#43 and (acme/cdn.edge#7).",
     [Link("acme/registry#43", "https://github.com/acme/registry/issues/43"), Link("acme/cdn.edge#7", "https://github.com/acme/cdn.edge/issues/7")]),
    ("Code `a/b#1`, https://github.com/a/b#2, [a/b#3](https://x.y), [see](https://x.y/a/b#4), x@a/b#5, a/b#6x",
     [Link("https://github.com/a/b#2", "https://github.com/a/b#2"), Link("a/b#3", "https://x.y"), Link("see", "https://x.y/a/b#4")]),
    ("```\na/b#7\nT-7\n```", []),
    ("T-12 waits on a/b#9", [Link("T-12", "hq-task:12"), Link("a/b#9", "https://github.com/a/b/issues/9")]),
    ("See [[T-12]] and [[T-12|the story]].", [Link("T-12", "hq-note:T-12"), Link("the story", "hq-note:T-12")]),
    ("- [ ] ship T-5\n> after acme/cdn#2", [Link("T-5", "hq-task:5"), Link("acme/cdn#2", "https://github.com/acme/cdn/issues/2")]),
] as [(String, [Link])])
func textLinks(_ text: String, _ expected: [Link]) {
    #expect(Link.all(in: text) == expected)
}

@Test func noteLinksNameTheirNote() throws {
    #expect(Markdown.noteName(try #require(URL(string: "hq-note:T-12"))) == "T-12")
    #expect(Markdown.noteName(try #require(URL(string: "hq-note:T-4%20plan"))) == "T-4 plan")
    #expect(Markdown.noteName(try #require(URL(string: "hq-task:12"))) == nil)
}
