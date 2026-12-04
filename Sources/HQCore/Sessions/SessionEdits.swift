import AppKit
import HQKit

extension AppModel {
    /// A new session's face, set apart from the open sessions' (`FaceSpec.salt(for:among:)`, T-293).
    func faceSalt(for id: String) -> Int {
        FaceSpec.salt(for: id, among: sessions.filter { $0.closedAt == nil && $0.id != id }.map(\.face), style: FaceChoice.style)
    }

    /// Settings › Appearance › Faces changed: every face draws again in the new style, cards, rows and menus alike.
    func refreshFaces() {
        sessions = sessions
    }

    // MARK: Editing

    /// The user's edit of one session, one Undo step.
    func changeSession(_ id: SessionItem.ID, _ action: String, _ change: (inout SessionItem) -> Void) {
        edit(\.sessions, id, action, change)
    }

    /// Randomize Face in a session's menu (T-334): another face at random, whatever the open sessions wear.
    func randomizeFace(_ id: String) {
        changeSession(id, "Randomize Face") { item in
            let old = item.faceSalt
            while item.faceSalt == old { item.faceSalt = Int.random(in: FaceSpec.tries...Int(Int32.max)) }
        }
    }

    /// Rename: the user's name, or Claude's again when empty.
    func renameSession(_ id: SessionItem.ID, to name: String) {
        changeSession(id, "Rename Session") { item in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            item.customName = trimmed.isEmpty || trimmed == item.title ? nil : trimmed
        }
    }
}
