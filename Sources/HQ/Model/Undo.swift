import AppKit
import HQKit

extension AppModel {
    /// One Undo step, named after the action.
    func registerUndo(_ name: String, _ action: @escaping (AppModel) -> Void) {
        guard let undo = undoManager else { return }
        undo.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { action(model) } }
        if !undo.isUndoing && !undo.isRedoing { undo.setActionName(name) }
    }
}
