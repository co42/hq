import AppKit

/// The keys HQ reads by their place on the keyboard, whatever the layout.
enum KeyCode {
    static let b: UInt16 = 11
    static let i: UInt16 = 34
    static let returnKey: UInt16 = 36
    static let tab: UInt16 = 48
    static let space: UInt16 = 49
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let enter: UInt16 = 76
    static let forwardDelete: UInt16 = 117
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126
}

extension NSEvent {
    /// Return or the keypad's Enter.
    var isReturn: Bool { keyCode == KeyCode.returnKey || keyCode == KeyCode.enter }
    /// The modifiers a chord reads: ⌘ ⇧ ⌥ ⌃, without Caps Lock, Fn or the keypad's.
    var chordFlags: NSEvent.ModifierFlags { modifierFlags.intersection([.command, .shift, .option, .control]) }
}

/// The Task menu's chords, the same on selected rows and in a title being edited (DESIGN.md §7).
enum TaskChord {
    /// ⌘↩
    case nextStatus
    /// ⌘⌥↩
    case startSession
    /// ⇧↩: rows show or hide their descriptions; a title goes into its own.
    case description
    /// ⌘⇧B
    case backlog
    /// ⌘⌃A
    case archive
    /// ⌘I
    case open
    /// ⌘⌫
    case delete

    init?(_ event: NSEvent) {
        let flags = event.chordFlags
        if event.isReturn {
            switch flags {
            case .command: self = .nextStatus
            case [.command, .option]: self = .startSession
            case .shift: self = .description
            default: return nil
            }
            return
        }
        switch (event.keyCode, flags) {
        case (KeyCode.b, [.command, .shift]): self = .backlog
        case (_, [.command, .control]) where event.charactersIgnoringModifiers?.lowercased() == "a": self = .archive
        case (KeyCode.i, .command): self = .open
        case (KeyCode.delete, .command): self = .delete
        default: return nil
        }
    }
}
