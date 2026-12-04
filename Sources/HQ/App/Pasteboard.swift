import AppKit

enum Pasteboard {
    /// The last text copied.
    static var copied: String?
    /// The user's clipboard; a test run's own, so it never reads or overwrites theirs.
    static var board: NSPasteboard { Store.isOverridden ? NSPasteboard(name: testBoard) : .general }
    private static let testBoard = NSPasteboard.Name("io.github.co42.hq.test.\(getpid())")

    static func copy(_ text: String) {
        copied = text
        board.clearContents()
        board.setString(text, forType: .string)
    }

    static var text: String? { board.string(forType: .string) }
}
