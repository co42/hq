import AppKit

enum Pasteboard {
    /// The last text copied.
    static var copied: String?
    /// The clipboard: the user's, or a test copy's own.
    static var board: NSPasteboard { World.current.pasteboard }
    /// The board is the user's.
    static var isUsers: Bool { board == .general }

    static func copy(_ text: String) {
        copied = text
        board.clearContents()
        board.setString(text, forType: .string)
    }

    static var text: String? { board.string(forType: .string) }
}
