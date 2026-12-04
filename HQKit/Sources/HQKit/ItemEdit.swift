import Foundation

/// One field of an item: compared, and copied from another copy of the item. An edit's Undo puts back the fields
/// it changed only, so it never reverts what a session or Obsidian changed since.
public struct ItemField<Item> {
    public let name: String
    public let differs: (Item, Item) -> Bool
    public let copy: (inout Item, Item) -> Void

    public init<Value: Equatable>(_ name: String, _ path: WritableKeyPath<Item, Value>) {
        self.name = name
        differs = { $0[keyPath: path] != $1[keyPath: path] }
        copy = { $0[keyPath: path] = $1[keyPath: path] }
    }
}

/// An item the user edits with Undo: a task, file, artifact, session or reminder.
public protocol Editable: Identifiable where ID: Hashable {
    /// Every field an edit can change. Undo puts back the ones it changed.
    static var editFields: [ItemField<Self>] { get }
    /// Fields that are one value: a change to one puts back all of them (a place is its parent and order).
    static var fieldGroups: [Set<String>] { get }
    /// Marks a copy an edit changed (a task's modified date).
    mutating func edited()
}

extension Editable {
    public static var fieldGroups: [Set<String>] { [] }
    public mutating func edited() {}

    /// The same in every field an edit can change: for a note, everything hq writes back.
    public func sameFields(as other: Self) -> Bool {
        !Self.editFields.contains { $0.differs(self, other) }
    }
}

/// One edit of a list of items, one Undo step: each item it changed, as it was, with the fields it changed.
public struct ItemEdit<Item: Editable> {
    public struct Change {
        public let old: Item
        public let fields: [ItemField<Item>]
    }

    public let changes: [Change]

    public var isEmpty: Bool { changes.isEmpty }
    public var ids: [Item.ID] { changes.map(\.old.id) }

    /// What `edited` changes of `items`: items in both, the fields that differ and their groups, in the list's order.
    public init(_ items: [Item], edited: [Item.ID: Item]) {
        changes = items.compactMap { old in
            guard let new = edited[old.id] else { return nil }
            let changed = Set(Item.editFields.filter { $0.differs(old, new) }.map(\.name))
            guard !changed.isEmpty else { return nil }
            let names = Item.fieldGroups.filter { !$0.isDisjoint(with: changed) }.reduce(changed) { $0.union($1) }
            return Change(old: old, fields: Item.editFields.filter { names.contains($0.name) })
        }
    }

    /// `items` with the edited copies of the items this edit changed, each marked `edited()`; the others as they are.
    public func applied(_ edited: [Item.ID: Item], to items: [Item]) -> [Item] {
        let changed = Set(ids)
        return items.map { item in
            guard changed.contains(item.id), var new = edited[item.id] else { return item }
            new.edited()
            return new
        }
    }

    /// Undo: the items it changed that are still there take back the old values of the fields it changed; every other
    /// item and field stays as it is now.
    public func undo(_ items: inout [Item.ID: Item]) {
        for change in changes {
            guard var item = items[change.old.id] else { continue }
            for field in change.fields { field.copy(&item, change.old) }
            items[change.old.id] = item
        }
    }
}
