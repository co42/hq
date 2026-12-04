import AppKit
import HQKit

extension AppModel {
    /// One Undo step, named after the action.
    func registerUndo(_ name: String, _ action: @escaping (AppModel) -> Void) {
        guard let undo = undoManager else { return }
        undo.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { action(model) } }
        if !undo.isUndoing && !undo.isRedoing { undo.setActionName(name) }
    }

    /// Applies an edit to any items of one kind as one Undo step named after it. Undo puts back the fields it changed on
    /// the items still there, never what a session or Obsidian changed since, nor an item added since. `undoable: false`: a
    /// repair HQ makes on its own, out of Undo.
    func edit<Item: Editable>(_ list: ReferenceWritableKeyPath<AppModel, [Item]>, _ action: String, undoable: Bool = true,
                              _ change: (inout [Item.ID: Item]) -> Void) {
        let items = self[keyPath: list]
        var byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        change(&byID)
        let edit = ItemEdit(items, edited: byID)
        guard !edit.isEmpty else { return }
        self[keyPath: list] = edit.applied(byID, to: items)
        guard undoable else { return }
        registerUndo(action) { model in model.edit(list, action) { edit.undo(&$0) } }
    }

    /// One item's edit, one Undo step.
    func edit<Item: Editable>(_ list: ReferenceWritableKeyPath<AppModel, [Item]>, _ id: Item.ID, _ action: String, _ change: (inout Item) -> Void) {
        edit(list, action) { items in
            guard var item = items[id] else { return }
            change(&item)
            items[id] = item
        }
    }
}
