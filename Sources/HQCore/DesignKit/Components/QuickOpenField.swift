import AppKit
import HQKit
import SwiftUI

/// Quick Open's field, and the Archive's (T-471): an NSTextField, so ↑↓, Return and Escape reach the results while it
/// has focus.
struct QuickOpenField: NSViewRepresentable {
    enum Command { case up, down, open, show, tab, cancel }

    @Binding var text: String
    let prompt: String
    /// What makes it take the keyboard again once in its window, which it takes on arriving there.
    var focus: Notification.Name?
    /// Tab is a command, not the next field's.
    var takesTab = false
    let onCommand: (Command) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = KitType.field.nsFont
        field.placeholderString = prompt
        field.delegate = context.coordinator
        field.cell?.lineBreakMode = .byTruncatingTail
        context.coordinator.observe(field, focus)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    /// Takes the keyboard as it arrives in its window: a focus asked for before then finds no field (T-684).
    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in if let self, let window = self.window { window.makeFirstResponder(self) } }
        }

        /// ⌘Return, from the keyboard or the keypad, while it's typed in: the text view never makes it a newline.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard currentEditor() != nil, [36, 76].contains(event.keyCode),
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]) == .command,
                  let coordinator = delegate as? Coordinator else { return super.performKeyEquivalent(with: event) }
            coordinator.parent.onCommand(.show)
            return true
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QuickOpenField
        private var token: NSObjectProtocol?

        init(_ parent: QuickOpenField) {
            self.parent = parent
        }

        func observe(_ field: NSTextField, _ name: Notification.Name?) {
            guard let name else { return }
            token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak field] _ in
                MainActor.assumeIsolated { _ = field?.window?.makeFirstResponder(field) }
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): parent.onCommand(.down)
            case #selector(NSResponder.insertNewline(_:)): parent.onCommand(.open)
            case #selector(NSResponder.cancelOperation(_:)): parent.onCommand(.cancel)
            case #selector(NSResponder.insertTab(_:)) where parent.takesTab: parent.onCommand(.tab)
            default: return false
            }
            return true
        }
    }
}
