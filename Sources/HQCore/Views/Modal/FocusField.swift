import AppKit
import HQKit
import SwiftUI

// MARK: Fields

/// A field that says when it takes the keyboard: its delegate hears of an edit only from the first key typed.
class FocusField: NSTextField {
    var onFocus: () -> Void = {}

    override func becomeFirstResponder() -> Bool {
        let taken = super.becomeFirstResponder()
        // Once its field editor has the keyboard.
        if taken { DispatchQueue.main.async { [weak self] in self?.onFocus() } }
        return taken
    }
}
