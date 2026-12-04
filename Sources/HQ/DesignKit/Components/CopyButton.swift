import AppKit
import HQKit
import SwiftUI

/// An icon button that copies; a checkmark says it's done. As wide either way: the glass doesn't move.
struct CopyButton: View {
    let text: () -> String
    let title: String
    let icon: KitIcon
    let done: String
    let help: String
    let anchor: String
    @State private var copied = false

    var body: some View {
        Button {
            Pasteboard.copy(text())
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(Motion.copiedSeconds))
                copied = false
            }
        } label: {
            Label {
                Text(title)
            } icon: {
                ZStack {
                    icon.image.hidden()
                    KitIcon.copied.image.hidden()
                    (copied ? KitIcon.copied : icon).image
                        .contentTransition(.symbolEffect(.replace))
                }
            }
        }
        .labelStyle(.iconOnly)
        .help(copied ? "Copied" : help)
        .uiTestAnchor(anchor)
    }
}
