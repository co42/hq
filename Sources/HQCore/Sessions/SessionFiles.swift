import Foundation
import HQFiles
import HQKit

/// What a session's files say, read off the main thread (T-683): its repository and branch, and its transcript read on
/// from where the last read stopped (`TranscriptReader`).
nonisolated struct SessionFiles: Sendable {
    var repo: String?
    var branch: String?
    var origin: String?
    var transcript: TranscriptReader?

    static func read(git cwd: String?, transcript path: String?, reader: TranscriptReader?) -> SessionFiles {
        var found = SessionFiles()
        if let cwd {
            (found.repo, found.branch) = GitInfo.describe(cwd)
            found.origin = GitInfo.origin(cwd)
        }
        if let path {
            var reader = reader ?? TranscriptReader(path: path)
            reader.read(path: path)
            found.transcript = reader
        }
        return found
    }
}

extension AppModel {
    /// Reads a session's files in the background, then puts what changed on it. `git`: its folder's repository;
    /// `transcript`: what its transcript gained, and with `interrupt`, an Esc that no Stop reported.
    func readSessionFiles(_ id: String, git cwd: String? = nil, transcript path: String? = nil, interrupt: Bool = false) {
        guard cwd != nil || path != nil else { return }
        runtime.sessionReads += 1
        let base = path == nil ? nil : runtime.transcripts[id]
        Task {
            let found = await Task.detached(priority: .userInitiated) { SessionFiles.read(git: cwd, transcript: path, reader: base) }.value
            runtime.sessionReads -= 1
            // Another read or its Claude's exit came first: theirs stays, and the next read goes on from it.
            if let read = found.transcript, runtime.transcripts[id] == base, session(id) != nil { runtime.transcripts[id] = read }
            guard var item = session(id) else { return }
            var changed = false
            if let repo = found.repo, let branch = found.branch, (item.repo, item.branch, item.origin) != (repo, branch, found.origin) {
                (item.repo, item.branch, item.origin) = (repo, branch, found.origin)
                changed = true
            }
            if let facts = found.transcript?.facts {
                changed = Self.apply(facts, since: base?.facts, interrupt: interrupt, to: &item) || changed
            }
            if changed { put(item) }
        }
    }

    /// At launch, the whole transcript of each running session, once: a /rename however long ago, its last reply's model,
    /// effort and context, its background tasks. Reads after go on from there.
    func readRunningTranscripts() {
        let paths = sessions.filter(\.isRunning).compactMap { item in item.transcriptPath.map { (item.id, $0) } }
        guard !paths.isEmpty else { return }
        Task.detached(priority: .utility) {
            let found = paths.map { id, path in
                var reader = TranscriptReader(path: path)
                reader.read(path: path)
                return (id, reader)
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                for (id, reader) in found where runtime.transcripts[id] == nil {
                    guard var item = self.session(id) else { continue }
                    runtime.transcripts[id] = reader
                    if Self.apply(reader.facts, since: nil, interrupt: false, to: &item) { self.put(item) }
                }
            }
        }
    }

    /// What a transcript says, on its session: Claude's title when it changed since the read `before`, a new /rename, the
    /// last reply's model, effort and context, and with `interrupt` the user's Esc.
    @discardableResult
    static func apply(_ facts: TranscriptFacts, since before: TranscriptFacts?, interrupt: Bool, to item: inout SessionItem) -> Bool {
        var changed = false
        if let title = facts.title, title != before?.title, title != item.title {
            item.title = title
            changed = true
        }
        if let renamed = facts.renamed { changed = applyRename(renamed, to: &item) || changed }
        changed = applyUsage(facts.usage, to: &item) || changed
        if interrupt, let stopped = facts.interrupt, item.live.interrupt(at: stopped, now: .now) { changed = true }
        return changed
    }

    /// A /rename names the session, over a name HQ gave it or the user's earlier one; the same /rename read again doesn't
    /// undo a name the user gave in HQ since.
    @discardableResult
    static func applyRename(_ renamed: String, to item: inout SessionItem) -> Bool {
        guard renamed != item.renamed else { return false }
        item.renamed = renamed
        item.customName = renamed
        return true
    }

    /// The model, effort and context its last reply shows, a later /effort's effort.
    @discardableResult
    static func applyUsage(_ usage: ClaudeModel.Usage?, to item: inout SessionItem) -> Bool {
        guard let usage else { return false }
        let before = (item.model, item.effort, item.contextTokens)
        item.contextTokens = usage.contextTokens ?? item.contextTokens
        // HQ's own Model ▸ or Effort ▸ holds until a reply or /effort written after it.
        if let changed = item.runChangedAt {
            guard let at = usage.at, at > changed else { return before != (item.model, item.effort, item.contextTokens) }
            item.runChangedAt = nil
        }
        item.model = usage.model ?? item.model
        item.effort = usage.effort ?? item.effort
        return before != (item.model, item.effort, item.contextTokens)
    }
}
