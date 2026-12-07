import AppKit
import HQKit
import SwiftUI

/// Block… takes an optional reason, Edit Reason… changes it; Blocked By… and After… a task, by key or words, the story's own tasks
/// first.
struct HoldPicker: View {
    let task: Int
    let kind: HoldKind
    let done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(heading).kitType(.groupLabel).foregroundStyle(.secondary)
            if kind == .block {
                TextField("Why (optional)", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .oneLine($query)
                    .focused($focused)
                    .uiTestAnchor("hold-reason")
                    .onSubmit(block)
                HStack {
                    Text("It holds until you or a session unblocks it.").kitType(.meta).foregroundStyle(.secondary)
                    Spacer(minLength: Space.sm)
                    Button(editing ? "Save" : "Block", action: block).keyboardShortcut(.defaultAction)
                }
            } else {
                PickList(prompt: "Search a task, or type its key", query: $query,
                         items: Array(Self.matches(model, task: task, kind: kind, query: query).prefix(LinkPicker.shown)),
                         empty: query.isEmpty ? "No task to offer." : "No task matches “\(query)”.", anchor: "hold-picker",
                         rowAnchor: { "hold-match:T-\($0)" }, pick: link) { id in
                    if let other = model.task(id) { TaskPickRow(task: other) }
                }
                Text(kind == .after ? "Nothing moves: the task's window lists what it comes after." : "It lets go on its own once that task is done.")
                    .kitType(.meta).foregroundStyle(.secondary)
            }
        }
        .padding(Space.md)
        .frame(width: Metric.sheetWidth)
        .onInWindow { focused = true }
        .onAppear { if editing { query = model.task(task)?.blockedReason ?? "" } }
    }

    /// Block… on a Blocked task: Edit Reason….
    private var editing: Bool { kind == .block && model.task(task)?.blocked == true }

    private var heading: String {
        let key = "T-\(task)"
        switch kind {
        case .block: return editing ? "Why \(key) is blocked" : "Block \(key)"
        case .blockedBy: return "\(key) is blocked by…"
        case .after: return "\(key) comes after…"
        }
    }

    /// The tasks it can link to: by key or words when typed, else its story's open tasks, the one above first for After.
    static func matches(_ model: AppModel, task: Int, kind: HoldKind, query: String) -> [Int] {
        let link: TaskFlow.Link = kind == .after ? .after : .blockedBy
        let flow = model.taskFlow
        let tree = model.taskTree
        let text = query.trimmingCharacters(in: .whitespaces)
        let allowed = { (id: Int) in flow.refusal(task, link, id) == nil }
        if !text.isEmpty {
            var ids: [Int] = []
            if let key = TaskItem.key(text), model.task(key) != nil, text.uppercased().hasPrefix("T-") || Int(text) != nil { ids.append(key) }
            ids += model.tasks.filter { $0.status != .done }.sorted { $0.modified > $1.modified }
                .filter { "\($0.key) \($0.title)".localizedStandardContains(text) }.map(\.id)
            var seen = Set<Int>()
            return ids.filter { allowed($0) && seen.insert($0).inserted }
        }
        let story = tree.subtree(of: tree.root(of: task)).filter { id in id != task && model.task(id)?.status != .done && allowed(id) }
        guard kind == .after, let parent = tree.parent(of: task) else { return story }
        let siblings = tree.children(of: parent)
        guard let at = siblings.firstIndex(of: task), at > 0, story.contains(siblings[at - 1]) else { return story }
        return [siblings[at - 1]] + story.filter { $0 != siblings[at - 1] }
    }

    private func block() {
        if editing { model.setBlockedReason(task, query) } else { model.block(task, reason: query) }
        done()
    }

    private func link(_ other: Int) {
        model.addLink(task, kind == .after ? .after : .blockedBy, other)
        done()
    }
}

/// A task's progress in its window, drawn as its header draws it, with how many are blocked.
struct StoryProgress: NSViewRepresentable {
    let tally: TaskFlow.Tally

    func makeNSView(context: Context) -> BlockProgressView { BlockProgressView(.window) }

    func updateNSView(_ view: BlockProgressView, context: Context) { view.show(tally) }
}

extension TaskFlow.Tally {
    /// "2 of 3 done · 1 doing · 1 blocked": what a story's progress line says.
    var summary: String {
        (["\(done) of \(total) done"] + (doing > 0 ? ["\(doing) doing"] : []) + (blocked > 0 ? ["\(blocked) blocked"] : [])).joined(separator: " · ")
    }

    /// "2 done, 1 doing, 1 blocked, 2 to do · 1 in the backlog": a progress bar's tooltip.
    var help: String {
        "\(done) done, \(doing) doing, \(blocked) blocked, \(ready + waiting) to do" + (later > 0 ? " · \(later) in the backlog" : "")
    }
}

extension AppModel {
    /// Why a task is blocked: its Blocked reason, or the open tasks it's blocked by.
    func whyBlocked(_ id: Int) -> String? {
        if let reason = TaskCell.reason(self, id) { return reason }
        let open = taskFlow.openBlockers(id)
        return open.isEmpty ? nil : "Blocked by " + open.map { "T-\($0)" }.joined(separator: ", ")
    }
}

extension ModalRoute {
    /// The task it opens, if it opens one.
    var taskID: Int? { if case .task(let id) = self { id } else { nil } }
}
