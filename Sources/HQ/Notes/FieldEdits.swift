import AppKit
import HQKit

extension AppModel {
    /// The description, whole.
    func setDescription(_ id: Int, _ text: String) {
        changeTask(id, "Edit Description") { $0.body = text.trimmingCharacters(in: .newlines) }
    }

    /// An editor's description, as it ends: nothing when untouched, else written over the note as it is now, joined
    /// with what a session wrote meanwhile when they touched other lines (TextMerge).
    func commitDescription(_ draft: TextDraft) {
        guard let current = task(draft.id)?.body else { return }
        switch TextMerge.commit(base: draft.base, mine: draft.text, theirs: current) {
        case .unchanged: break
        case .write(let text): setDescription(draft.id, text)
        case .conflict(let mine):
            setDescription(draft.id, mine)
            changedUnder("T-\(draft.id)'s description", link: "task:\(draft.id)")
        }
    }

    /// A file's text, as its editor ends: the same rule.
    func commitFile(_ id: FileItem.ID, base: String, text: String) {
        Task {
            await loadFileBody(id, fresh: true)
            switch TextMerge.commit(base: base, mine: text, theirs: fileBody(id) ?? base) {
            case .unchanged: break
            case .write(let merged): editFileBody(id, merged + "\n")
            case .conflict(let mine):
                editFileBody(id, mine + "\n")
                changedUnder("“\(file(id)?.title ?? id)”", link: "file:\(id)")
            }
        }
    }

    /// Both the user and someone else changed the same lines: the user's text was kept; Undo brings back the other.
    private func changedUnder(_ what: String, link: String) {
        postBanner(Banner(id: UUID().uuidString, title: "\(what) changed while you edited it", body: "Yours is kept, and ⌘Z brings back the other.", opens: link))
    }

    /// A checkbox ticked in a rendered description.
    func toggleCheckbox(_ id: Int, at index: Int) {
        guard let body = task(id)?.body, let toggled = Markdown.toggleTask(body, at: index) else { return }
        changeTask(id, "Tick Checkbox") { $0.body = toggled }
    }

    func setProject(_ id: Int, _ project: String?) {
        changeTask(id, "Set Project") { $0.project = project.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
    }

    func setTags(_ id: Int, _ tags: [String]) {
        var seen = Set<String>()
        let clean = tags.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        changeTask(id, "Change Tags") { $0.tags = clean }
    }

    /// A session works on the task: both modals and the faces show it.
    func link(task id: Int, session: String) {
        changeTask(id, "Link Session") { task in
            if !task.sessions.contains(session) { task.sessions.append(session) }
        }
    }

    func unlink(task id: Int, session: String) {
        changeTask(id, "Unlink Session") { $0.sessions.removeAll { $0 == session } }
    }

    func link(task id: Int, url: URL) {
        changeTask(id, "Link") { task in
            if !task.links.contains(url) { task.links.append(url) }
        }
    }

    /// A task linked to another: it shows under that one's row only.
    func relate(_ id: Int, to other: Int) {
        guard id != other, task(other) != nil else { return }
        changeTask(id, "Link Task") { task in
            if !task.related.contains(other) { task.related.append(other) }
        }
    }

    func unrelate(_ id: Int, from other: Int) {
        changeTask(id, "Unlink Task") { $0.related.removeAll { $0 == other } }
    }
}
