import Testing
@testable import HQKit

private let pr = GitHubRef(owner: "acme", repo: "registry", number: 418, kind: .pullRequest)
private let issue = GitHubRef(owner: "acme", repo: "image-sync", number: 77, kind: .issue)

@Test(arguments: [
    ("https://github.com/acme/registry/pull/418", pr),
    ("https://github.com/acme/registry/pull/418/files", pr),
    ("https://github.com/acme/registry/pull/418?w=1#diff", pr),
    ("https://github.com/acme/image-sync/issues/77", issue),
    ("https://github.com/acme/registry/pull/418x", nil),
    ("https://github.com/acme/registry/pulls", nil),
    ("https://github.com/acme/registry", nil),
    ("http://github.com/acme/registry/pull/418", nil),
    ("https://example.com/acme/registry/pull/418", nil),
    ("T-12", nil),
] as [(String, GitHubRef?)])
func gitHubRefReadsAPage(_ url: String, _ ref: GitHubRef?) {
    #expect(GitHubRef(url: url) == ref)
}

@Test func gitHubRefReadsTheAPIAndWritesItsPage() {
    #expect(GitHubRef(api: "https://api.github.com/repos/acme/registry/pulls/418") == pr)
    #expect(GitHubRef(api: "https://api.github.com/repos/acme/image-sync/issues/77") == issue)
    #expect(GitHubRef(api: "https://api.github.com/repos/acme/registry/commits/abc") == nil)
    #expect(pr.url == "https://github.com/acme/registry/pull/418")
    #expect(issue.url == "https://github.com/acme/image-sync/issues/77")
    #expect(pr.key == "acme/registry#418")
}

@Test(arguments: [
    ("git@github.com:acme/registry.git", "acme/registry"),
    ("https://github.com/acme/registry", "acme/registry"),
    ("https://github.com/acme/registry/pull/4", "acme/registry"),
    ("github.com/acme/registry", "acme/registry"),
    (" acme/registry.git ", "acme/registry"),
    ("https://github.com/", nil),
    ("registry", nil),
] as [(String, String?)])
func gitHubRefReadsARepository(_ text: String, _ name: String?) {
    #expect(GitHubRef.repository(text) == name)
}
