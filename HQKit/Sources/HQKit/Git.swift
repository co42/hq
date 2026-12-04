import Foundation

/// The repository and branch of a directory, read from `.git` without running git.
public enum GitInfo {
    public static func describe(_ cwd: String) -> (repo: String, branch: String) {
        var dir = URL(fileURLWithPath: (cwd as NSString).expandingTildeInPath).standardizedFileURL
        let fallback = dir.lastPathComponent
        let files = FileManager.default
        while dir.path != "/" {
            let dotGit = dir.appending(path: ".git")
            var isDirectory: ObjCBool = false
            if files.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                var gitDir = dotGit
                var repo = dir.lastPathComponent
                if !isDirectory.boolValue {
                    // A worktree: "gitdir: <main>/.git/worktrees/<name>".
                    let line = (try? String(contentsOf: dotGit, encoding: .utf8)) ?? ""
                    guard line.hasPrefix("gitdir:") else { return (repo, "") }
                    let path = line.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
                    gitDir = URL(fileURLWithPath: path, relativeTo: dir).standardizedFileURL
                    let parts = gitDir.pathComponents
                    if let index = parts.lastIndex(of: ".git"), index > 0 { repo = parts[index - 1] }
                }
                return (repo, branch(gitDir))
            }
            dir.deleteLastPathComponent()
        }
        return (fallback, "")
    }

    private static func branch(_ gitDir: URL) -> String {
        let head = ((try? String(contentsOf: gitDir.appending(path: "HEAD"), encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst(16)) }
        return String(head.prefix(7))
    }
}

extension GitInfo {
    /// `owner/name` of the `origin` remote, read from the repository's config.
    public static func origin(_ cwd: String) -> String? {
        var dir = URL(fileURLWithPath: (cwd as NSString).expandingTildeInPath).standardizedFileURL
        let files = FileManager.default
        while dir.path != "/" {
            let dotGit = dir.appending(path: ".git")
            var isDirectory: ObjCBool = false
            if files.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                var config = dotGit.appending(path: "config")
                if !isDirectory.boolValue {
                    let line = (try? String(contentsOf: dotGit, encoding: .utf8)) ?? ""
                    let path = line.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
                    let gitDir = URL(fileURLWithPath: path, relativeTo: dir).standardizedFileURL
                    // A worktree's config is the main repository's: <main>/.git/worktrees/<name> → <main>/.git/config.
                    config = gitDir.deletingLastPathComponent().deletingLastPathComponent().appending(path: "config")
                }
                return remote(in: (try? String(contentsOf: config, encoding: .utf8)) ?? "")
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }

    /// The origin's `owner/name`, from `git@github.com:owner/name.git` or `https://github.com/owner/name`.
    public static func remote(in config: String) -> String? {
        var inOrigin = false
        for line in config.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { inOrigin = trimmed == "[remote \"origin\"]"; continue }
            guard inOrigin, trimmed.hasPrefix("url") else { continue }
            let url = trimmed.split(separator: "=", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            guard let range = url.range(of: "github.com") else { return nil }
            var path = url[range.upperBound...].drop { $0 == ":" || $0 == "/" }
            if path.hasSuffix(".git") { path = path.dropLast(4) }
            return path.isEmpty ? nil : String(path)
        }
        return nil
    }
}
