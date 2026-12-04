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

    /// The clipboard's text, read only when it holds a link, so macOS asks about pasting only then; nil once another copy replaced
    /// the one asked about (`change`, the board's change count); `orLinks`: a link in rich text counts too.
    static func copiedLink(orLinks: Bool = false, change: Int? = nil) async -> String? {
        nonisolated(unsafe) let pasteboard = board // NSPasteboard is thread-safe; detectedPatterns runs off the main actor
        let found = try? await (orLinks ? pasteboard.detectedPatterns(for: [\.probableWebURL, \.links]) : pasteboard.detectedPatterns(for: [\.probableWebURL]))
        guard let found, !found.isEmpty,
              change.map({ $0 == pasteboard.changeCount }) ?? true else { return nil }
        return pasteboard.string(forType: .string)
    }
}
