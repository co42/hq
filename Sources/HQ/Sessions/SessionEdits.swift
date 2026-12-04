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

    /// Randomize Face in a session's menu (T-334): another face at random, whatever the open sessions wear. One Undo.
    func randomizeFace(_ id: String) {
        guard var item = session(id) else { return }
        let old = item.faceSalt
        var salt = old
        while salt == old { salt = Int.random(in: FaceSpec.tries...Int(Int32.max)) }
        item.faceSalt = salt
        put(item)
        registerUndo("Randomize Face") { model in
            guard var back = model.session(id) else { return }
            back.faceSalt = old
            model.put(back)
        }
    }

    // MARK: Editing

    /// Rename: the user's name, or Claude's again when empty.
    func renameSession(_ id: SessionItem.ID, to name: String) {
        guard var item = session(id) else { return }
        let old = item.customName
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let new: String? = trimmed.isEmpty || trimmed == item.title ? nil : trimmed
        guard new != old else { return }
        item.customName = new
        put(item)
        registerUndo("Rename Session") { $0.renameSession(id, to: old ?? "") }
    }
}
