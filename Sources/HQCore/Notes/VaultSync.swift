import Foundation
import Observation

/// The open vault's reading and writing: its scans, the notes they couldn't read or iCloud still holds, and the notes HQ
/// wrote since. One per vault opened: another vault starts afresh.
@Observable final class VaultSync {
    @ObservationIgnored var watcher: VaultWatcher?
    /// What the last scan read, by path: the next one reads only the notes that changed.
    @ObservationIgnored var cache = Vault.Cache()
    @ObservationIgnored var scanning = false
    /// A change came while a scan ran: one more follows it.
    @ObservationIgnored var rescanAgain = false
    /// Task notes the last scan couldn't read, logged once.
    @ObservationIgnored var unreadable: Set<String> = []
    /// A scan has finished since the vault was opened.
    var read = false
    /// Notes iCloud evicted, asked for and not in yet.
    var downloading = 0
    /// Set while a scan replaces tasks and files: nothing to write back.
    @ObservationIgnored var applyingScan = false
    /// When HQ last wrote each note, by path: a scan that read it earlier keeps HQ's copy.
    @ObservationIgnored var writes: [String: Date] = [:]
    /// Writes queued or running on the background writer, by path.
    @ObservationIgnored var pendingWrites: [String: Int] = [:]
    /// Launch dated every task's status: from now on a scan dates an undated one with the time it saw it.
    @ObservationIgnored var statusesDated = false
    /// A scan left launch's dating for when the edit log is read.
    @ObservationIgnored var datingWaits = false

    /// A write to `path` goes on the background writer.
    func queued(_ path: String) {
        pendingWrites[path, default: 0] += 1
    }

    /// It landed.
    func written(_ path: String) {
        writes[path] = .now
        pendingWrites[path] = (pendingWrites[path] ?? 1) > 1 ? pendingWrites[path]! - 1 : nil
    }
}
