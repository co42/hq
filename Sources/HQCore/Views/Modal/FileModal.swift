import AppKit
import HQKit
import SwiftUI
// MARK: File

struct FileModal: View {
    let file: FileItem
    @Environment(AppModel.self) private var model
    @State private var find = PageFind(MarkdownFind())

    var body: some View {
        @Bindable var model = model
        // The text on a card at a readable width, the byline and labels above it (T-470). Editing swaps only the text for the
        // editor: the card, byline, labels and title stay where they are (T-368).
        ModalPage(width: model.wideNotes ? .infinity : Metric.pageWidth) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(byLine).kitType(.secondary).foregroundStyle(.secondary)
                ItemLabels(project: file.project, tags: file.tags, pinned: file.pinned,
                           setProject: { model.setFileLabels(file.id, project: .some($0)) },
                           setTags: { model.setFileLabels(file.id, tags: $0) },
                           setPinned: { model.setFileLabels(file.id, pinned: $0) })
            }
            let editing = model.editingFile == file.id
            let blocks = model.fileMarkdown(file.id)
            // A note without a `# Title` shows its file's, as tall and as far above its text.
            MarkdownSurface(prepared: blocks ?? [], look: .page, title: true, fallbackTitle: file.title,
                            loading: model.fileBody(file.id) == nil || (blocks == nil && !editing) ? "Loading the note…" : nil,
                            placeholder: "No text yet. Double-click to write it.",
                            toggle: { index in model.toggleFileCheckbox(file.id, at: index) },
                            editing: MarkdownEditing(isOn: editing, draft: $model.fileDraft,
                                                     begin: { point in
                                                         model.editorCaret = point
                                                         model.beginFileEdit(file.id)
                                                     },
                                                     done: { model.saveModalEdits() },
                                                     end: { if model.editingFile == file.id { model.saveModalEdits() } }),
                            anchors: MarkdownAnchors(text: "file-text", editor: "file-editor", loading: "file-loading"),
                            find: find.markdown)
                .uiTestAnchor("file-card")
            TaskLinksGroup(route: .file(file.id))
        }
        .task(id: file.modified) { await model.loadFileBody(file.id) }
        .uiTestAnchor("file-page")
        // Find in the note (T-922): its text as it shows, searched again when it changes; the editor has its own.
        .findsInPage(find)
        .onAppear {
            find.markdown?.blocks = { [model, id = file.id] in model.fileMarkdown(id) ?? [] }
            find.markdown?.title = { [model, id = file.id, title = file.title] in MarkdownView.hasTitle(model.fileMarkdown(id)) ? nil : title }
        }
        .onChange(of: "\(file.modified) \(model.fileMarkdown(file.id) == nil)") { find.pageChanged() }
        .onChange(of: model.editingFile == file.id) { _, editing in if editing, find.shown { find.close() } }
    }

    private var byLine: String {
        let when = model.ago(file.modified)
        guard let maker = model.session(file.sessions.last) else { return "Edited \(when)" }
        return "Written by \(maker.name) · \(when)"
    }
}


/// A note window's actions: Remind Me…, Copy, Edit, then ⋯; while it's edited, Cancel and Save.
struct FileActions: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.file(id) != nil {
            if model.editingFile == id {
                EditButtons(cancelHelp: "Drop the changes", saveHelp: "Save the changes (Escape or ⌘Return)", anchor: "file",
                            cancel: { model.editingFile = nil }, save: { model.saveModalEdits() })
            } else {
                RemindMeButton(route: .file(id))
                CopyItemButton(route: .file(id))
                Button("Edit") { model.beginFileEdit(id) }
                    .mainButton()
                    .help("Edit the note in markdown (⌘E)")
                    .uiTestAnchor("file-edit")
                ModalMore(anchor: "file-more") { OutputMenu(route: .file(id)) }
            }
        }
    }
}
