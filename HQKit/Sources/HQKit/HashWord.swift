import Foundation

/// The word typed right after a `#` at the caret, as a task title completes it.
public enum HashWord {
    /// Its text and range in UTF-16 units, without the `#`; nil unless the `#` starts the title or follows a space.
    public static func at(_ caret: Int, in string: String) -> (text: String, range: NSRange)? {
        let text = string as NSString
        guard caret <= text.length else { return nil }
        var start = caret
        while start > 0, Self.inWord(text.character(at: start - 1)) { start -= 1 }
        guard start > 0, caret > start, text.character(at: start - 1) == UInt16(UInt8(ascii: "#")) else { return nil }
        if start > 1, !Self.isSpace(text.character(at: start - 2)) { return nil }
        let range = NSRange(location: start, length: caret - start)
        return (text.substring(with: range), range)
    }

    private static func inWord(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.alphanumerics.contains(scalar) || "_-/".unicodeScalars.contains(scalar)
    }

    private static func isSpace(_ unit: unichar) -> Bool {
        Unicode.Scalar(unit).map { CharacterSet.whitespaces.contains($0) } ?? false
    }
}
