import AppKit
import HQKit
import Observation

/// What HQ holds while sessions run and forgets when it quits: the watches on their processes and transcripts, their
/// terminals waiting to close or restart, the hook events not yet in `sessions`, the Claude Code installed.
@Observable final class SessionRuntime {
    /// Each running Claude's exit, by its pid.
    @ObservationIgnored var exitWatchers: [Int32: DispatchSourceProcess] = [:]
    /// Close Session's terminals, by their Claude's pid: they close when it exits.
    @ObservationIgnored var closingTerminals: [Int32: String] = [:]
    /// Sessions asked to quit for Restart Session, by their Claude's pid: their terminal gets `claude --resume` once it quits.
    @ObservationIgnored var sessionRestarts: [Int32: (id: String, tty: String)] = [:]
    /// Sessions whose hook event named another open session's pid, logged once each (T-979).
    @ObservationIgnored var pidClashes: Set<SessionItem.ID> = []
    /// Background sessions (`claude --bg`) by their handle in `claude stop`, learnt when first reached.
    var backgroundHandles: [String: String] = [:]
    /// Each session's transcript, read on as Claude writes it (`TranscriptReader`, T-1074): its titles, last reply,
    /// interrupt and background tasks (T-830). Kept when its Claude quits, its tasks ended, so a resume reads on; gone with
    /// the session.
    @ObservationIgnored var transcripts: [SessionItem.ID: TranscriptReader] = [:]
    /// Sessions whose Claude didn't quit on a close from hq: it asked about its background work and HQ pressed Esc (T-830).
    @ObservationIgnored var keptRunning: Set<String> = []
    /// Running sessions' transcripts, watched for a /rename.
    @ObservationIgnored var titleWatchers: [String: DispatchSourceFileSystemObject] = [:]
    /// Sessions whose transcript changed, read again in a moment.
    @ObservationIgnored var titleReads: Set<String> = []
    /// Reads of sessions' files under way (`readSessionFiles`): the checks wait for them.
    @ObservationIgnored var sessionReads = 0
    /// Hook events that moved only a session's last activity, by session: not in `sessions` yet (`settleActivity`).
    @ObservationIgnored var activity: [String: Date] = [:]
    /// A working session's latest tool, kept aside with its activity: put back on its next event (T-986).
    @ObservationIgnored var heldTools: [String: SessionItem.HeldTool] = [:]
    /// The tab HQ opened for a session and what it typed there, typed once more when its Claude hasn't started by the deadline.
    @ObservationIgnored var startWatches: [SessionItem.ID: AppModel.StartWatch] = [:]
    /// Names for running sessions away from their prompt, typed as /rename once each reaches it (T-1062).
    @ObservationIgnored var queuedRenames: [SessionItem.ID: String] = [:]
    /// The sessions still open at launch, and until when one that ends joins the reopen offer: its end was kept while HQ was
    /// off, or its Claude was still quitting (T-505).
    @ObservationIgnored var openAtLaunch: (ids: Set<SessionItem.ID>, until: Date) = ([], .distantPast)
    /// Held while a session works: macOS doesn't nap HQ, so its commands and hooks are answered with the screen locked (T-1033).
    @ObservationIgnored var workActivity: NSObjectProtocol?
    /// While Ghostty is in front: reads the terminal the user looks at, every few seconds.
    @ObservationIgnored var focusTimer: Timer?
    @ObservationIgnored var focusChecking = false
    @ObservationIgnored var activationObserver: NSObjectProtocol?
    /// The Claude Code `claude` starts now, read every 10 minutes (T-454).
    var installedClaude: String?
    @ObservationIgnored var claudeCheckedAt = Date.distantPast

    /// A session's Claude exited: what HQ watched of it goes.
    func ended(_ id: SessionItem.ID) {
        titleWatchers.removeValue(forKey: id)?.cancel()
        backgroundHandles.removeValue(forKey: id)
        transcripts[id]?.ended()
        keptRunning.remove(id)
    }

    /// Sessions gone from the model, however they went: what HQ held for each goes, its transcript's reader too (T-1155).
    func keep(only ids: Set<SessionItem.ID>) {
        for id in titleWatchers.keys where !ids.contains(id) { titleWatchers.removeValue(forKey: id)?.cancel() }
        for id in backgroundHandles.keys where !ids.contains(id) { backgroundHandles.removeValue(forKey: id) }
        for id in transcripts.keys where !ids.contains(id) { transcripts.removeValue(forKey: id) }
        for id in startWatches.keys where !ids.contains(id) { startWatches.removeValue(forKey: id) }
        for id in queuedRenames.keys where !ids.contains(id) { queuedRenames.removeValue(forKey: id) }
        keptRunning.formIntersection(ids)
        pidClashes.formIntersection(ids)
    }
}
