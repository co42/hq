import AppKit
import HQKit
import SwiftUI

/// A task's description under its row: rendered (a double-click edits it), or the editor; then its outputs as chips.
struct DescriptionBlock: View {
    let id: Int
    /// The task whose window its outline is in; nil on the page.
    var root: Int?
    /// Its outline is the one in front: the page behind a task's window shows the text while the window edits it.
    private var editable: Bool {
        if let root { return model.modal == .task(root) }
        if case .task = model.modal { return false }
        return true
    }
    /// A long description shows its first lines only; the task's modal has it all.
    static let maxLines = 20
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if let task = model.task(id) {
                let editing = editable && model.editingDescription == id
                // Whole blocks up to the 20th line: the block that crosses it is left for the window (T-368 item 7).
                let preview = editing ? (text: task.body, hidden: 0) : Markdown.preview(task.body, lines: Self.maxLines)
                // The outline catches its own double-click: it edits at the spot (T-368).
                MarkdownSurface(text: preview.text, selectable: false,
                                placeholder: "No description yet. Double-click to write one.",
                                toggle: { index in model.toggleCheckbox(id, at: index) },
                                editing: editable ? editor(editing) : nil, catchesDoubleClick: false,
                                anchors: MarkdownAnchors(editor: "description-editor:\(id)"))
                if preview.hidden > 0 {
                    Text("\(preview.hidden) more \(preview.hidden == 1 ? "line" : "lines"): open the task to read them all.")
                        .kitType(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, Space.xs)
        .padding(.bottom, Space.md)
        .padding(.trailing, Space.md)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// The block's height at a width, for the row.
    @MainActor static func measure(model: AppModel, id: Int, width: CGFloat) -> CGFloat {
        PerfCount.time("description measure") {
            let controller = NSHostingController(rootView: DescriptionBlock(id: id).environment(model).frame(width: width))
            return ceil(controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
    }

    /// The description's editor in the outline, in place of its text with an accent outline as in the task's window.
    /// Escape and ⌘Return save and select the row; Tab saves and edits the next task's title, ⇧Tab this one's; leaving saves.
    /// The model keeps the draft and the text it started from: a quit or another editor saves it (TextDraft).
    private func editor(_ on: Bool) -> MarkdownEditing {
        MarkdownEditing(isOn: on,
                        draft: Binding(get: { model.outlineDraft?.text ?? "" }, set: { if model.outlineDraft?.id == id { model.outlineDraft?.text = $0 } }),
                        begin: { _ in },
                        commit: { save(then: .row(id)) }, cancel: { save(then: .row(id)) }, end: { save(then: .left(id)) },
                        tab: { backward in save(then: .title(id, by: backward ? 0 : 1)) },
                        box: Binding(get: { model.descriptionEditorHeight }, set: { model.descriptionEditorHeight = $0 }))
    }

    /// An empty description hides again.
    private func save(then focus: OutlineFocus) {
        guard model.editingDescription == id else { return }
        // Leaving the editor saves its draft (`editingDescription`).
        model.editingDescription = nil
        if model.task(id)?.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true { model.shownDescriptions.remove(id) }
        model.outlineFocus = focus
    }
}

extension AppModel {
    /// The outline's description editor: as tall as its text, then it scrolls.
    var descriptionEditorBox: CGFloat { MarkdownEditor.box(descriptionEditorHeight) }
}
