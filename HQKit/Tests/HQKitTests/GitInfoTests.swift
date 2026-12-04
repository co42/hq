import Foundation
import Testing
@testable import HQFiles
@testable import HQKit

@Test func gitInfoReadsBranchAndWorktree() throws {
    try Scratch.with { scratch in
        let main = scratch.folder.appending(path: "registry")
        let tree = scratch.folder.appending(path: "_wt/registry-push")
        try scratch.write("ref: refs/heads/main\n", to: "registry/.git/HEAD")
        try scratch.write("ref: refs/heads/push-hardening\n", to: "registry/.git/worktrees/push/HEAD")
        try scratch.write("[remote \"origin\"]\n\turl = git@github.com:acme/registry.git\n", to: "registry/.git/config")
        try scratch.write("gitdir: \(main.path)/.git/worktrees/push\n", to: "_wt/registry-push/.git")
        try FileManager.default.createDirectory(at: tree.appending(path: "src"), withIntermediateDirectories: true)
        let stray = try scratch.write("not a gitdir line\n", to: "stray/.git").deletingLastPathComponent()
        #expect(GitInfo.describe(main.path) == ("registry", "main"))
        #expect(GitInfo.describe(tree.appending(path: "src").path) == ("registry", "push-hardening"))
        #expect(GitInfo.describe(scratch.folder.path).branch == "")
        #expect(GitInfo.origin(main.path) == "acme/registry")
        #expect(GitInfo.origin(tree.appending(path: "src").path) == "acme/registry", "a worktree reads the main repository's config")
        #expect(GitInfo.describe(stray.path) == ("stray", ""))
        #expect(GitInfo.origin(stray.path) == nil)
    }
}

@Test func gitInfoReadsTheOriginRemote() {
    #expect(GitInfo.remote(in: "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = git@github.com:acme/registry.git\n") == "acme/registry")
    #expect(GitInfo.remote(in: "[remote \"origin\"]\n\turl = https://github.com/acme/storage-core\n") == "acme/storage-core")
}
