import AppKit
import SwiftUI

extension View {
    /// A field that takes no line break (T-780): ⌥Return or a pasted break turns into a space as it's typed.
    func oneLine(_ text: Binding<String>) -> some View {
        onChange(of: text.wrappedValue) { _, value in
            let folded = value.foldingBreaks
            if folded != value { text.wrappedValue = folded }
        }
    }
}

extension String {
    /// Its lines joined by a space.
    var foldingBreaks: String { split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: " ") }
}

extension Selector {
    /// ⌥Return and ⌃Return in a field: a line break the one-line fields refuse (T-780).
    var breaksLine: Bool {
        self == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) || self == #selector(NSResponder.insertLineBreak(_:))
            || self == #selector(NSResponder.insertParagraphSeparator(_:))
    }
}
