import AppKit
import HQKit

extension AppModel {
    // MARK: The grid

    /// Model › and Effort › reach a session that runs in a Ghostty terminal and waits for its next message: never one at
    /// work or asking something, where the keys would land in its queue or answer it (T-446).
    func canChangeRun(_ item: SessionItem) -> Bool {
        guard item.isRunning, item.inGhostty, item.tty != nil, backgroundHandles[item.id] == nil else { return false }
        return item.status.state == .idle || item.status.state == .done || item.status.state == .failed
    }

    /// /model or /effort typed in its terminal, its input emptied first as Close Session does; the card says it at once
    /// and its next reply confirms it.
    func changeRun(_ id: String, model picked: String? = nil, effort: String? = nil) {
        guard let item = session(id), canChangeRun(item) else { return }
        whenTheirs(item) { [weak self] in self?.typeRun(id, model: picked, effort: effort) }
    }

    private func typeRun(_ id: String, model picked: String?, effort: String?) {
        guard var item = session(id), canChangeRun(item), let tty = item.tty,
              let command = picked.map({ "/model \($0)" }) ?? effort.map({ "/effort \($0)" }) else { return }
        if let picked { item.model = picked }
        if let effort { item.effort = effort }
        item.runChangedAt = .now
        put(item)
        if Store.isOverridden { return ghosttyLog.append("clear the input, then type \(command) in \(tty)") }
        Task.detached {
            let typed = (try? Ghostty.type(command, tty: tty, clearing: true)) ?? false
            await MainActor.run { AppLog.write("\(command) in \(tty): \(typed ? "typed" : "no terminal")", to: "clicks.log") }
        }
    }

    /// Role ▸ (T-666): its role changed, and one line typed in its terminal while it waits for its next message, saying so
    /// and how to read the new role. Model and effort stay.
    func changeRole(_ id: String, to name: String?) {
        guard let item = session(id), canChangeRun(item), item.role != name else { return }
        whenTheirs(item) { [weak self] in self?.typeRole(id, to: name) }
    }

    private func typeRole(_ id: String, to name: String?) {
        guard var item = session(id), canChangeRun(item), let tty = item.tty, item.role != name else { return }
        let old = item.role
        item.role = name
        put(item)
        let message = Self.roleMessage(to: name, from: old)
        if Store.isOverridden { return ghosttyLog.append("clear the input, then type \(message) in \(tty)") }
        Task.detached {
            let typed = (try? Ghostty.type(message, tty: tty, clearing: true)) ?? false
            await MainActor.run { AppLog.write("role \(name ?? "none") in \(tty): \(typed ? "typed" : "no terminal")", to: "clicks.log") }
        }
    }

    /// One line: Return in Claude's input sends, so a second line would go as another message.
    nonisolated static func roleMessage(to name: String?, from old: String?) -> String {
        let was = old.map { " (it was \($0))" } ?? ""
        guard let name else { return "HQ removed your role\(was); your model and effort stay. Work without a role from now on." }
        return "HQ changed your role to \(name)\(was); your model and effort stay. Read your new role with `hq role show \(name)` and work by it from now on."
    }
}
