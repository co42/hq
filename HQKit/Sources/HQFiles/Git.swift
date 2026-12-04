import Foundation
import HQKit

/// The repository and branch of a directory, read from `.git` without running git.
public enum GitInfo {
    /// The checkout a directory is in.
    struct Checkout {
        /// The repository's folder: the main one's for a worktree.
        var name: String
        /// Where its HEAD is; nil for a `.git` file that names no repository.
        var gitDir: URL?
        /// Where its config is, shared by its worktrees.
        var commonDir: URL?
    }

    /// The checkout `cwd` is in, found up from it: a `.git` folder, or a worktree's `.git` file
    /// (`gitdir: <main>/.git/worktrees/<name>`). Nil outside one.
    static func checkout(_ cwd: String) -> Checkout? {
        var dir = URL(fileURLWithPath: (cwd as NSString).expandingTildeInPath).standardizedFileURL
        while dir.path != "/" {
            let dotGit = dir.appending(path: ".git")
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                if isDirectory.boolValue { return Checkout(name: dir.lastPathComponent, gitDir: dotGit, commonDir: dotGit) }
                let line = (try? String(contentsOf: dotGit, encoding: .utf8)) ?? ""
                guard line.hasPrefix("gitdir:") else { return Checkout(name: dir.lastPathComponent) }
                let gitDir = URL(fileURLWithPath: line.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: dir).standardizedFileURL
                let parts = gitDir.pathComponents
                let name = parts.lastIndex(of: ".git").flatMap { $0 > 0 ? parts[$0 - 1] : nil } ?? dir.lastPathComponent
                return Checkout(name: name, gitDir: gitDir, commonDir: gitDir.deletingLastPathComponent().deletingLastPathComponent())
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    public static func describe(_ cwd: String) -> (repo: String, branch: String) {
        guard let found = checkout(cwd) else {
            return (URL(fileURLWithPath: (cwd as NSString).expandingTildeInPath).standardizedFileURL.lastPathComponent, "")
        }
        return (found.name, found.gitDir.map(branch) ?? "")
    }

    private static func branch(_ gitDir: URL) -> String {
        let head = ((try? String(contentsOf: gitDir.appending(path: "HEAD"), encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst(16)) }
        return String(head.prefix(7))
    }

    /// `owner/name` of the `origin` remote, read from the repository's config.
    public static func origin(_ cwd: String) -> String? {
        guard let config = checkout(cwd)?.commonDir?.appending(path: "config") else { return nil }
        return remote(in: (try? String(contentsOf: config, encoding: .utf8)) ?? "")
    }

    /// The origin's `owner/name`, from `git@github.com:owner/name.git` or `https://github.com/owner/name`.
    public static func remote(in config: String) -> String? {
        var inOrigin = false
        for line in config.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { inOrigin = trimmed == "[remote \"origin\"]"; continue }
            guard inOrigin, trimmed.hasPrefix("url") else { continue }
            let url = trimmed.split(separator: "=", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return url.contains("github.com") ? GitHubRef.repository(url) : nil
        }
        return nil
    }
}
