import SwiftUI

/// Scrolls the page to a rect of its content; the one a page makes stays the same for its views.
struct PageReveal: Equatable {
    let scroll: (CGRect) -> Void

    static func == (_: PageReveal, _: PageReveal) -> Bool { true }
}

extension EnvironmentValues {
    /// The find in the note a markdown view draws, to mark its matches.
    @Entry var markdownFind: MarkdownFind?
    /// Scrolls the page to a rect of its content (`.modalPage`) when it isn't in view.
    @Entry var revealInPage: PageReveal?
}

extension View {
    /// The view that holds the text `target` names: when the match shown is in it, the page scrolls to the match.
    func findTarget(_ target: String) -> some View {
        modifier(FindTarget(target: target))
    }
}

private struct FindTarget: ViewModifier {
    let target: String
    @Environment(\.markdownFind) private var find

    func body(content: Content) -> some View {
        content.background {
            if let find, let match = find.current, match.target == target { Reveal(find: find, match: match) }
        }
    }
}

/// Behind the view that holds the match shown: scrolls the page to it each time it is shown.
private struct Reveal: View {
    let find: MarkdownFind
    let match: MarkdownFind.Match
    @Environment(\.revealInPage) private var reveal
    @State private var frame: CGRect = .zero

    var body: some View {
        Color.clear
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .modalPage) } action: { frame = $0 }
            .onChange(of: find.moves, initial: true) {
                // After the layout that marked it.
                Task { @MainActor in
                    let line = MarkdownStyle.lineHeight(.body)
                    let y = frame.minY + match.fraction * frame.height
                    reveal?.scroll(CGRect(x: frame.minX, y: y - line / 2, width: frame.width, height: line * 2))
                }
            }
            .uiTestAnchor("find-current")
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// A modal page's scrolled content, from its top.
    nonisolated static var modalPage: NamedCoordinateSpace { .named("modal-page") }
}
