import HQKit
@testable import HQCore

/// The Slack messages seed data and test runs link to, and what they say.
extension SlackService {
    static let fixtureLink = "https://example.slack.com/archives/C0EXAMPLE1/p1762500000000100"
    /// A message whose first line runs for a paragraph (T-877).
    static let longFixtureLink = "https://example.slack.com/archives/C0EXAMPLE1/p1762500000000200"
    static let fixtures: [String: SlackMessage] = [
        fixtureLink: SlackMessage(channel: "registry", author: "Noor", text: "Can you check the eu-west upload retries before Monday?\nThe canary is red again."),
        longFixtureLink: SlackMessage(channel: "registry", author: "Noor", text: "Before we freeze on Thursday, could someone look at why the eu-west canary keeps retrying large layer uploads three times even with the new budget, and whether the S3 client timeout should move with it, since p99 complete times climb every afternoon"),
    ]
    static let fixtureAccount = SlackAccount(user: "tester", team: "Example")
}
