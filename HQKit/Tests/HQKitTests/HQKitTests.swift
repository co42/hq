import Foundation
import Testing
@testable import HQKit

@Test func fuzzyMatchesInOrder() throws {
    let match = try #require(Fuzzy.match("rph", in: "registry: push hardening"))
    #expect(match.offsets == [0, 10, 15])
    #expect(Fuzzy.match("xyz", in: "registry") == nil)
    // A word start further on must not hide a match: "a" at "a" would leave no "b".
    #expect(Fuzzy.match("ab", in: "xab a")?.offsets == [1, 2])
    let start = try #require(Fuzzy.match("reg", in: "registry"))
    let middle = try #require(Fuzzy.match("reg", in: "the cdn origin aggregate"))
    #expect(start.score > middle.score)
}

@Test func claudeProcessReadsTheKernel() {
    let me = getpid()
    #expect(ClaudeProcess.path(of: me) != nil)
    #expect(!ClaudeProcess.isClaude(me))
    #expect(ClaudeProcess.ancestors(of: me).first == getppid())
    #expect(ClaudeProcess.current(["CLAUDE_PID": "\(me)"])?.pid == me)
    #expect(!ClaudeProcess.isRunningClaude(me))
}

@Test func gitInfoReadsBranchAndWorktree() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "hq-git-\(UUID().uuidString)")
    let main = root.appending(path: "registry")
    let tree = root.appending(path: "_wt/registry-push")
    let files = FileManager.default
    try files.createDirectory(at: main.appending(path: ".git/worktrees/push"), withIntermediateDirectories: true)
    try files.createDirectory(at: tree.appending(path: "src"), withIntermediateDirectories: true)
    try "ref: refs/heads/main\n".write(to: main.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
    try "ref: refs/heads/push-hardening\n".write(to: main.appending(path: ".git/worktrees/push/HEAD"), atomically: true, encoding: .utf8)
    try "gitdir: \(main.path)/.git/worktrees/push\n".write(to: tree.appending(path: ".git"), atomically: true, encoding: .utf8)
    try "[remote \"origin\"]\n\turl = git@github.com:acme/registry.git\n".write(to: main.appending(path: ".git/config"), atomically: true, encoding: .utf8)
    let stray = root.appending(path: "stray")
    try files.createDirectory(at: stray, withIntermediateDirectories: true)
    try "not a gitdir line\n".write(to: stray.appending(path: ".git"), atomically: true, encoding: .utf8)
    defer { try? files.removeItem(at: root) }
    #expect(GitInfo.describe(main.path) == ("registry", "main"))
    #expect(GitInfo.describe(tree.appending(path: "src").path) == ("registry", "push-hardening"))
    #expect(GitInfo.describe(root.path).branch == "")
    #expect(GitInfo.origin(main.path) == "acme/registry")
    #expect(GitInfo.origin(tree.appending(path: "src").path) == "acme/registry", "a worktree reads the main repository's config")
    #expect(GitInfo.describe(stray.path) == ("stray", ""))
    #expect(GitInfo.origin(stray.path) == nil)
}
