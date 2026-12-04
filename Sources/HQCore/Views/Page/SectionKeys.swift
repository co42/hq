import HQKit
import SwiftUI

/// A SwiftUI section with the keyboard: arrows move the selection, Return and Space open it,
/// Tab and ⇧Tab go to the next or previous section.
struct SectionKeys: ViewModifier {
    let section: PageSection
    var focus: FocusState<PageSection?>.Binding
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused(focus, equals: section)
            .focusEffectDisabled()
            // ⇧Tab types the backtab character.
            .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
                model.moveSection(from: section, by: press.key == .tab && !press.modifiers.contains(.shift) ? 1 : -1)
                return .handled
            }
            .onKeyPress(.upArrow) { model.moveSelection(in: section, by: -1) ? .handled : .ignored }
            .onKeyPress(.downArrow) { model.moveSelection(in: section, by: 1) ? .handled : .ignored }
            // A PR stack's base: → opens the stack, ← folds it (T-961).
            .onKeyPress(.rightArrow) { section == .pullRequests && model.foldSelectedStack(open: true) ? .handled : .ignored }
            .onKeyPress(.leftArrow) { section == .pullRequests && model.foldSelectedStack(open: false) ? .handled : .ignored }
            .onKeyPress(.return) { model.openSelected(in: section) ? .handled : .ignored }
            .onKeyPress(.space) { model.openSelected(in: section) ? .handled : .ignored }
            // ⌘C, Edit › Copy: the selected PR's, file's or artifact's line (T-358). A test copy keeps the user's clipboard.
            .onCopyCommand {
                guard model.modal == nil, let route = model.menuRoute else { return [] }
                let line = model.line(of: route)
                Pasteboard.copied = line
                return Pasteboard.isUsers ? [NSItemProvider(object: line as NSString)] : []
            }
            .onChange(of: model.sectionFocus) { _, next in
                guard next == section else { return }
                model.sectionFocus = nil
                focus.wrappedValue = section
                model.selectFirst(in: section)
            }
    }
}

extension View {
    func sectionKeys(_ section: PageSection, focus: FocusState<PageSection?>.Binding) -> some View {
        modifier(SectionKeys(section: section, focus: focus))
    }
}
