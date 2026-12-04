import AppKit
import HQKit

extension AppModel {
    /// A new Ghostty tab running `claude --resume`, in the session's directory and its parent's Ghostty window when that one
    /// runs there; a top-level card joins the end of the grid, a team's session keeps its place in the team.
    func resume(_ id: SessionItem.ID, behind: Bool = false) {
        guard var item = session(id), !item.isRunning else { return }
        let before = (closedAt: item.closedAt, order: item.order)
        let parent = parentSession(of: id)?.id
        item.closedAt = nil
        item.startTrouble = nil
        item.startedBySession = behind
        if parent == nil { item.order = nextGridOrder }
        put(item)
        // No tab: the card goes back where it was.
        newTab(in: item.cwd, command: item.resumeCommand, beside: windowTTY(forChildOf: parent), behind: behind) { [weak self] started, opened in
            if started { self?.awaitStart(id, opened: opened, typing: Self.typing(item.resumeCommand, in: item.cwd)) }
            guard !started, var back = self?.session(id), !back.isRunning else { return }
            (back.closedAt, back.order) = before
            self?.put(back)
        }
    }

    /// Start a session: a Ghostty tab running Claude with an id and a name HQ gives it, its first
    /// message read from a file so any shell takes it whole. Linked to the task it starts for.
    @discardableResult
    func startSession(named name: String, in directory: String, task taskID: Int? = nil, pullRequest: String? = nil, message: String = "",
                      parent: SessionItem.ID? = nil, role: String? = nil, history: SessionItem.ID? = nil, model: String? = nil,
                      effort: String? = nil, project: String? = nil, behind: Bool = false,
                      done: @escaping (Bool) -> Void = { _ in }) -> SessionItem.ID {
        let id = UUID().uuidString.lowercased()
        var item = newSession(id, named: name, in: directory)
        item.project = project
        // A review session shows on its PR from the start.
        if let pullRequest { item.links.append(pullRequest) }
        item.parent = session(parent)?.id
        item.role = role
        // Its card says what it starts on until its first reply: what it was asked for, else Claude Code's own (T-930).
        if model == nil || effort == nil { readClaudeDefaults() }
        (item.model, item.effort) = (model ?? claudeDefaults.model, effort ?? claudeDefaults.effort)
        item.startRequest = StartRequest(name: name, directory: directory, task: taskID, pullRequest: pullRequest, message: message, parent: parent,
                                         role: role, history: history, model: model, effort: effort)
        item.startedBySession = behind
        put(item)
        if let taskID, task(taskID) != nil { link(task: taskID, session: id) }
        var command = "claude --session-id \(id) --name \(Self.shellQuoted(name))"
        // History from another session: its conversation so far, as Claude's fork.
        if let history = session(history)?.id { command = "claude --resume \(history) --fork-session --session-id \(id) --name \(Self.shellQuoted(name))" }
        // Its model and effort, else Claude Code's own (T-446).
        if let model { command += " --model \(Self.shellQuoted(model))" }
        if let effort { command += " --effort \(Self.shellQuoted(effort))" }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, let file = writePrompt(text, id: id) {
            command += " \"$(cat \(Self.shellQuoted(file.path)))\""
        }
        newTab(in: directory, command: command, beside: windowTTY(forChildOf: item.parent), behind: behind) { [weak self] started, opened in
            if started { self?.awaitStart(id, opened: opened, typing: Self.typing(command, in: directory)) } else { self?.sessions.removeAll { $0.id == id } }
            done(started)
        }
        return id
    }

    /// Where a session started under `parent` opens: the tty of the parent's Ghostty terminal, whose window gets its tab;
    /// nil for a new tab in the front window (no parent, or one that isn't running in Ghostty).
    func windowTTY(forChildOf parent: SessionItem.ID?) -> String? {
        guard let item = session(parent), item.isRunning, item.inGhostty else { return nil }
        return item.tty
    }

    /// A session HQ starts, before Claude reports it: at the end of the grid, with a face no open session shares.
    private func newSession(_ id: SessionItem.ID, named name: String, in directory: String) -> SessionItem {
        var item = SessionItem(id: id, customName: name, status: SessionStatus(state: .idle, since: .now), cwd: directory,
                               repo: "", branch: "", origin: nil, started: .now, order: nextGridOrder)
        readSessionFiles(id, git: directory)
        item.faceSalt = faceSalt(for: id)
        return item
    }

    /// `~/Library/Application Support/HQ/Prompts/<id>.md`, read by the shell when Claude starts.
    private func writePrompt(_ text: String, id: String) -> URL? {
        let dir = Store.directory.appending(path: "Prompts", directoryHint: .isDirectory)
        let file = dir.appending(path: "\(id).md")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: .atomic)
            return file
        } catch {
            NSSound.beep()
            AppLog.write("couldn't write \(file.path): \(error)", to: "sessions.log")
            return nil
        }
    }

    /// A task's first message: the task holds the context, not the chat that started it.
    static func taskPrompt(_ task: TaskItem) -> String {
        "Work on HQ task \(task.key), \(task.title). Start with `hq task show \(task.key)`: its description holds the context. "
            + "Move it to doing and keep it current as the hq skill says."
    }

    /// A review's first message.
    static func reviewPrompt(_ item: GitHubItem) -> String {
        "Review PR \(item.url) (\(item.title)). Read it with `gh pr view \(item.number) --repo \(item.repo)` and its diff, "
            + "then tell me what you think before posting anything."
    }

    /// One shell word for fish, zsh and bash alike: single quotes, with none inside.
    nonisolated static func shellQuoted(_ text: String) -> String {
        let clean = text.replacingOccurrences(of: "'", with: "’").replacingOccurrences(of: "\\", with: "/")
            .components(separatedBy: .newlines).joined(separator: " ")
        return "'\(clean)'"
    }

    /// `command` typed in a new tab once its shell is at its prompt: Ghostty and the wait run off the main thread.
    private func newTab(in directory: String, command: String, beside tty: String? = nil, behind: Bool, done: @escaping (Bool, Ghostty.Opened?) -> Void) {
        if Store.isOverridden {
            ghosttyLog.append("new tab \(tty.map { "in the window of \($0), " } ?? "")in \(directory): \(command)\(behind ? " (behind)" : "")")
            done(!ghosttyFails, Self.newTabTTYInTest.map { Ghostty.Opened(tty: $0, waited: 0, atPrompt: true) })
            if ghosttyFails { problem = .ghosttyUnreachable }
            return
        }
        let typing = Self.typing(command, in: directory)
        Task {
            let outcome = await Task.detached { () -> Result<Ghostty.Opened?, Ghostty.Failure> in
                do throws(Ghostty.Failure) {
                    return .success(try Ghostty.newTab(in: directory, typing: typing, beside: tty, behind: behind))
                } catch {
                    return .failure(error)
                }
            }.value
            ghostty { if case .failure(let failure) = outcome { throw failure } }
            if case .success(let made) = outcome { done(true, made) } else { done(false, nil) }
        }
    }

    // MARK: A start that doesn't report (T-507)

    /// Seconds a tab HQ opened has for its Claude to report.
    static var startDeadline: TimeInterval = Store.isOverridden ? 600 : 30
    /// A test copy's answer to "does Claude run on its terminal?".
    static var claudeRunsInTest = false
    /// The tty a test copy's new tab gets, nil by default.
    static var newTabTTYInTest: String?

    /// The tab HQ opened for a session (its tty, nil when Ghostty didn't say) and what started it there, typed once more
    /// at the deadline; nil once typed again.
    struct StartWatch {
        let tty: String?
        var typing: String?
    }

    /// The text that starts a session in a shell in any folder.
    static func typing(_ command: String, in directory: String) -> String {
        "cd \(shellQuoted((directory as NSString).expandingTildeInPath)) && \(command)"
    }

    /// A tab HQ opened and typed its command in: how long its shell took to reach its prompt goes in sessions.log.
    func awaitStart(_ id: SessionItem.ID, opened: Ghostty.Opened?, typing: String) {
        let prompt = opened.map { opened in
            opened.atPrompt ? String(format: ", its shell at its prompt in %.1f s", opened.waited)
                : String(format: ", its shell not at its prompt in %.0f s, its command typed anyway", opened.waited)
        }
        awaitStart(id, tty: opened?.tty, typing: typing, prompt: prompt ?? "")
    }

    /// HQ opened its tab on `tty`: its Claude has `startDeadline` to report, else it didn't start, or runs without reporting.
    /// The card takes that tty: a resume's old one was its previous tab's (T-1000).
    /// `typing`: what started it, typed once more at the deadline when no Claude runs there (a loaded machine can lose it).
    func awaitStart(_ id: SessionItem.ID, tty: String?, typing: String? = nil, prompt: String = "") {
        guard var item = session(id) else { return }
        startWatches[id] = StartWatch(tty: tty, typing: typing)
        let since = Date.now
        item.awaitingStart = since
        item.tty = tty
        put(item)
        AppLog.write("\(id.prefix(8)) \(item.name): its tab opened\(tty.map { " on \($0)" } ?? "")\(prompt), waiting for Claude", to: "sessions.log")
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.startDeadline))
            await self?.judgeStart(id, since: since)
        }
    }

    private func judgeStart(_ id: SessionItem.ID, since: Date) async {
        guard session(id)?.awaitingStart == since, let watch = startWatches[id] else { return }
        let tty = watch.tty ?? ""
        let runs = Store.isOverridden ? Self.claudeRunsInTest : await Task.detached { Self.claudeRuns(on: tty) }.value
        guard var item = session(id), item.awaitingStart == since else { return }
        if !runs, let typing = watch.typing, !tty.isEmpty {
            if let other = sessions.first(where: { $0.id != id && $0.isRunning && $0.closedAt == nil && $0.tty == tty }) {
                AppLog.write("\(id.prefix(8)) \(item.name): no Claude on \(tty) \(Int(Self.startDeadline)) s after its tab opened, "
                             + "typed nothing: \(other.id.prefix(8)) \(other.name) runs there", to: "sessions.log")
            } else {
                AppLog.write("\(id.prefix(8)) \(item.name): no Claude on \(tty) \(Int(Self.startDeadline)) s after its tab opened, its command typed again", to: "sessions.log")
                typeAgain(typing, tty: tty)
                return awaitStart(id, tty: tty)
            }
        }
        startWatches[id] = nil
        let trouble: StartTrouble = runs ? .notReporting : .didntStart
        item.awaitingStart = nil
        item.startTrouble = trouble
        put(item)
        AppLog.write("\(id.prefix(8)) \(item.name): \(trouble.because), \(Int(Self.startDeadline)) s after its command was typed", to: "sessions.log")
        // Its card says it (red); a banner when the user started it (T-893: no row).
        guard !item.startedBySession else { return }
        let then = trouble == .didntStart ? "Start Again from its card." : "Close it from its card."
        postBanner(sessionBanner(item, id: "start-\(id)", body: trouble.because.prefix(1).uppercased() + trouble.because.dropFirst() + ". " + then))
    }

    /// The shell's line emptied (Control-C), then `text` and Return.
    private func typeAgain(_ text: String, tty: String) {
        if Store.isOverridden { return ghosttyLog.append("type again \(text) in \(tty)") }
        Task {
            let typed = await Task.detached { () -> Result<Bool, Ghostty.Failure> in
                do throws(Ghostty.Failure) { return .success(try Ghostty.type(text, tty: tty, clearing: true)) } catch { return .failure(error) }
            }.value
            ghostty { if case .failure(let failure) = typed { throw failure } }
        }
    }

    /// A `claude` process runs on the terminal `tty` (/dev/ttys012): off the main thread.
    nonisolated static func claudeRuns(on tty: String) -> Bool {
        guard tty.hasPrefix("/dev/") else { return false }
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-t", String(tty.dropFirst(5)), "-o", "comm="]
        let pipe = Pipe()
        ps.standardOutput = pipe
        ps.standardError = FileHandle.nullDevice
        guard (try? ps.run()) != nil else { return false }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ps.waitUntilExit()
        return out.split(separator: "\n").contains { ($0 as Substring).split(separator: "/").last?.hasPrefix("claude") == true }
    }

    /// A session that reported: whatever HQ judged of its start no longer holds.
    func startReported(_ item: inout SessionItem) {
        guard item.awaitingStart != nil || item.startTrouble != nil || item.restarting else { return }
        item.restarting = false
        let after = item.awaitingStart.map { String(format: " %.1f s after its tab opened", Date.now.timeIntervalSince($0)) } ?? ", late"
        AppLog.write("\(item.id.prefix(8)) \(item.name): Claude reported\(after)", to: "sessions.log")
        item.awaitingStart = nil
        item.startTrouble = nil
        startWatches[item.id] = nil
    }

    /// Start Again on a session that didn't start: a fresh tab as it was asked for, its card replaced; a resume, resumed again.
    func startAgain(_ id: SessionItem.ID) {
        guard let item = session(id), item.startTrouble == .didntStart else { return }
        guard let ask = item.startRequest else { return resume(id, behind: item.startedBySession) }
        forget(id)
        startSession(named: ask.name, in: ask.directory, task: ask.task, pullRequest: ask.pullRequest, message: ask.message, parent: ask.parent,
                     role: ask.role, history: ask.history, model: ask.model, effort: ask.effort, behind: item.startedBySession)
    }

    /// Folders for Start a session: the project's own, the task's sessions', the project's sessions', then recent ones.
    func recentDirectories(for taskID: Int? = nil) -> [String] {
        let byActivity = sessions.sorted { lastActivity($0) > lastActivity($1) }
        let task = task(taskID)
        let project = project(ofTask: taskID)
        let ofTask = task.map { task in byActivity.filter { task.sessions.contains($0.id) } } ?? []
        let ofProject = project.map { project in
            byActivity.filter { session in tasks(of: session.id).contains { $0.project == project } }
        } ?? []
        let linked = project.flatMap { links(of: $0).folder }.map { [($0 as NSString).expandingTildeInPath] } ?? []
        var seen = Set<String>()
        return (linked + (ofTask + ofProject + byActivity).map(\.cwd)).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(8).map { $0 }
    }

    /// A local clone of a repository, from the sessions that ran in one.
    func clone(of repo: String) -> String? {
        sessions.sorted { lastActivity($0) > lastActivity($1) }
            .first { $0.origin?.caseInsensitiveCompare(repo) == .orderedSame }?.cwd
    }

    func setInGhostty(_ id: SessionItem.ID, _ found: Bool) {
        guard var item = session(id), item.inGhostty != found else { return }
        item.inGhostty = found
        put(item)
    }
}

/// The Start a session form, before it starts.
struct StartDraft: Hashable {
    var name: String
    var folder: String
    var message: String
    var task: Int?
    var pullRequest: String?
    /// The session it starts under: nil, the top level.
    var parent: String?
    /// The name of its role.
    var role: String?
    /// The session whose conversation it starts with.
    var history: String?
    /// The user picked the role: a new parent no longer changes it.
    var roleChosen = false
    /// Its model and effort, from its role until the user picks them; nil, Claude Code's own (T-446).
    var model: String?
    var effort: String?
    var modelChosen = false
    /// Its own project: the one the Projects filter shows, for a session that starts on nothing (T-916).
    var project: String?
}

extension AppModel {
    /// The sessions on the page in its order, each team's under its top card with its depth: the form's pop-ups, the menu
    /// bar's Focus ▸.
    var sessionRows: [(session: SessionItem, depth: Int)] {
        let tree = sessionTree
        return tree.roots.compactMap { session($0) }.flatMap { [($0, 0)] + team(of: $0.id, in: tree) }
    }

    /// The form's Parent: its folder follows, and its role, until the user picks one.
    func setStartParent(_ parent: SessionItem.ID?) {
        guard var draft = startDraft else { return }
        draft.parent = parent
        if let folder = session(parent)?.cwd { draft.folder = folder }
        if !draft.roleChosen { draft.role = siblingsRole(under: parent) }
        followRole(&draft)
        startDraft = draft
    }

    func setStartRole(_ role: String?) {
        guard var draft = startDraft else { return }
        draft.role = role
        draft.roleChosen = true
        followRole(&draft)
        startDraft = draft
    }

    /// The form's model and effort are its role's until the user picks them (T-446).
    func followRole(_ draft: inout StartDraft) {
        guard !draft.modelChosen else { return }
        let role = role(named: draft.role)
        (draft.model, draft.effort) = (role?.model, role?.effort)
    }
}
