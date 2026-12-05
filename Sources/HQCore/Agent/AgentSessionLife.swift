import Foundation
import HQKit

// A team's sessions closed and resumed from hq (T-450): only the sessions under the caller, at any depth.
extension AgentCommands {
    static func closeSessionCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        let session = try sessionUnderCaller(args, model, "close")
        let short = session.id.prefix(8)
        guard session.closedAt == nil else {
            throw AgentError.invalid("“\(session.name)” (\(short)) is closed already: hq session resume \(short) brings it back")
        }
        if session.isRunning, case .waiting = session.status.state {
            throw AgentError.invalid("“\(session.name)” (\(short)) waits on the user: \(session.reason ?? session.stateWords). hq types nothing into "
                                     + "its prompt: the user answers it or presses Esc in its terminal, then close it")
        }
        let force = try args.bool("force") == true
        let typesExit = session.isRunning && !model.neverReported(session) && session.tty != nil && model.runtime.backgroundHandles[session.id] == nil
        if typesExit, let refused = model.terminalRefusal(session, action: "close it") { throw AgentError.invalid(refused) }
        if typesExit, !force, let running = model.runningBackgroundTasks(session.id) {
            throw AgentError.invalid("“\(session.name)” (\(short)) has \(BackgroundTasks.phrase(running)) running: closing it stops "
                                     + "\(running == 1 ? "it" : "them"). hq session close \(short) --force closes it anyway")
        }
        let note: String
        if !session.isRunning {
            note = "“\(session.name)” had ended: it's in Closed Sessions now. hq session resume \(short) brings it back"
        } else if model.neverReported(session) {
            note = "“\(session.name)” never started: it's gone, with nothing to resume"
        } else if model.runtime.backgroundHandles[session.id] != nil {
            note = "Stopping “\(session.name)” with claude stop. Its conversation stays: hq session resume \(short) brings it back"
        } else {
            let working = session.status.state == .working || session.status.state == .compacting
            note = "Closing “\(session.name)”: \(working ? "Escape to stop its turn, then " : "")its input emptied and /exit typed in its terminal, "
                + "which closes once Claude quits" + (force ? ", HQ answering Exit and stop tasks if it asks about background work" : "")
                + ". Its conversation stays: hq session resume \(short) brings it back"
        }
        model.closeSession(session.id, quietly: true, force: force)
        var json = (model.session(session.id) ?? session).agentJSON(model)
        json["note"] = note
        // The command waits for it to quit: Claude may still ask about background work its transcript didn't show.
        if typesExit, !force, model.session(session.id)?.isRunning == true { json["quitting"] = true }
        return .session(json)
    }

    static func clearSessionCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        let session = try sessionUnderCaller(args, model, "clear")
        if let blocked = model.promptBlocked(session) {
            throw AgentError.invalid("“\(session.name)” (\(session.id.prefix(8))) can't be cleared now: \(blocked)")
        }
        if let refused = model.terminalRefusal(session, action: "clear it") { throw AgentError.invalid(refused) }
        model.clearConversation(session.id)
        var json = session.agentJSON(model)
        json["note"] = "Clearing “\(session.name)”: its input emptied and /clear typed. It goes on under a new id on the same card, with its name, "
            + "role, team and tasks not done: message it by its name as before, and give it its next task. Its old id still names it"
        // The command waits for the new id, which comes with its next SessionStart (T-1044).
        json["clearing"] = true
        return .session(json)
    }

    static func resumeSessionCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        // A conversation /clear ended resumes as itself.
        let session = try sessionUnderCaller(args, model, "resume", followingClear: false)
        let short = session.id.prefix(8)
        guard !session.isRunning else {
            throw AgentError.invalid("“\(session.name)” (\(short)) is running: nothing to resume. Message it with SendMessage, to “\(session.name)”")
        }
        guard !model.neverReported(session) else {
            throw AgentError.invalid("“\(session.name)” (\(short)) never started: it has no conversation to resume. hq session new starts a fresh one")
        }
        let window = model.windowTTY(forChildOf: model.parentSession(of: session.id)?.id)
        model.resume(session.id, behind: true)
        var json = (model.session(session.id) ?? session).agentJSON(model)
        json["note"] = "Resuming “\(session.name)”: claude --resume in a new tab of " + (window == nil ? "Ghostty's front window" : "its parent's Ghostty window")
            + ", its place in your team kept" + (model.role(named: session.role).map { ", its \($0.name) text sent again" } ?? "")
        return .session(json)
    }

    /// The <session> close and resume act on: one the calling session started, or one of theirs, at any depth. Anything
    /// else is refused, naming it.
    static func sessionUnderCaller(_ args: Args, _ model: AppModel, _ verb: String, allowingSelf: Bool = false,
                                  followingClear: Bool = true) throws -> SessionItem {
        let session = try Self.session(args.required("session"), model, for: "<session>", followingClear: followingClear)
        guard let caller = args.caller(model) else {
            throw AgentError.usage("hq session \(verb) acts on the sessions a session started: run it from that Claude session")
        }
        guard (allowingSelf && session.id == caller.id) || model.sessionTree.descendants(of: caller.id).contains(session.id) else {
            let place = session.id == caller.id ? "it's this session"
                : model.parentSession(of: session.id).map { "it's under “\($0.name)”" } ?? "it's at the top level"
            throw AgentError.notUnder("“\(session.name)” (\(session.id.prefix(8))) isn't under this session: \(place). "
                                     + "hq session \(verb) acts only on the sessions you started and theirs (hq ctx lists them)")
        }
        return session
    }
}
