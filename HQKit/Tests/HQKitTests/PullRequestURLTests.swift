import Testing
@testable import HQKit

@Suite struct PullRequestURLTests {
    @Test func aPullRequestKeepsItsOwnAddress() {
        let pr = "https://github.com/acme/registry/pull/7"
        #expect(GitHubLinks.pullRequestURL(pr) == pr)
        #expect(GitHubLinks.pullRequestURL(" \(pr)/files?w=1#diff \n") == pr)
        #expect(GitHubLinks.pullRequestURL("\(pr)/commits") == pr)
    }

    @Test func anythingElseIsNotOne() {
        #expect(GitHubLinks.pullRequestURL("https://github.com/acme/registry/issues/7") == nil)
        #expect(GitHubLinks.pullRequestURL("https://github.com/acme/registry/pull/7x") == nil)
        #expect(GitHubLinks.pullRequestURL("https://github.com/acme/registry/pulls") == nil)
        #expect(GitHubLinks.pullRequestURL("http://github.com/acme/registry/pull/7") == nil)
        #expect(GitHubLinks.pullRequestURL("https://example.com/acme/registry/pull/7") == nil)
        #expect(GitHubLinks.pullRequestURL("T-12") == nil)
    }
}
