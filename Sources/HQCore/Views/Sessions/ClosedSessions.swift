import AppKit
import HQKit
import SwiftUI

/// Closed Sessions (DESIGN.md §4, T-744, T-770): the Archive's search field, then the sessions closed in the last 14 days,
/// a team's under its top session, open or closed, folded until opened.
struct ClosedSessionsModal: View {
    @Environment(AppModel.self) private var model
    /// Teams the user opened, or closed among those a search opened; a new query starts again.
    @State private var toggled: Set<String> = []

    var body: some View {
        let shown = model.closedGroups(matching: model.closedQuery)
        ModalPage {
            field(count: model.searchableClosed.count, found: shown.found)
            // Open when HQ quit, gone at launch: all of them back in one click (T-505).
            let gone = model.reopenable
            if !gone.isEmpty {
                ModalGroup(title: "Open when HQ quit") {
                    ModalBox {
                        HStack(spacing: Space.sm) {
                            Text("\(gone.count) session\(gone.count == 1 ? " was" : "s were") open when HQ quit and \(gone.count == 1 ? "isn't" : "aren't") running now.")
                                .kitType(.title)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Dismiss") { model.dismissReopen() }
                                .help("Keep them in Closed Sessions")
                                .uiTestAnchor("reopen-dismiss")
                            Button("Reopen All") { model.reopenAll() }
                                .help("Resume each in a new Ghostty tab, in its place: a team's sessions in its leader's window")
                                .uiTestAnchor("reopen-all")
                        }
                        .padding(.horizontal, Space.md)
                        .frame(height: Metric.boxRow + Space.xs)
                    }
                }
            }
            ModalGroup(title: "Closed in the last 14 days") { list(shown.groups) }
        }
        .onChange(of: model.closedQuery) { toggled = [] }
        .preference(key: OwnsEscape.self, value: true)
    }

    /// The big search field, the keyboard in it: every word, in a session's name, tasks, role or folder.
    private func field(count: Int, found: Int) -> some View {
        @Bindable var model = model
        return HStack(spacing: Space.sm) {
            KitIcon.search.image.foregroundStyle(.secondary)
            QuickOpenField(text: $model.closedQuery, prompt: count > 0 ? "Search \(count) closed session\(count == 1 ? "" : "s")" : "Search Closed Sessions") { command in
                if command == .cancel { if model.closedQuery.isEmpty { model.closeModal() } else { model.closedQuery = "" } }
            }
            .uiTestAnchor("closed-search")
            Text(model.closedQuery.isEmpty ? "names, tasks, roles, folders" : "\(found) of \(count)")
                .kitType(.meta)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, Space.md)
        .frame(height: Metric.archiveField)
        .surface(radius: Radius.row)
    }

    /// Each team's top session, then its closed sessions behind "12 closed sessions"; a search opens the teams it found in.
    private func list(_ groups: [ClosedGroup]) -> some View {
        ModalBox {
            ForEach(groups) { group in
                row(group.head, depth: 0)
                if !group.rows.isEmpty {
                    let open = group.searched != toggled.contains(group.id)
                    fold(group, open: open)
                    if open {
                        ForEach(group.rows, id: \.session.id) { row($0.session, depth: $0.depth) }
                    }
                }
            }
            if groups.isEmpty {
                let typed = model.closedQuery.trimmingCharacters(in: .whitespaces)
                Text(typed.isEmpty ? "None." : "No closed session has “\(typed)”").kitType(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, Space.md).frame(height: Metric.boxRow)
            }
        }
    }

    /// "12 closed sessions" under a team's top session: a click shows or hides them.
    private func fold(_ group: ClosedGroup, open: Bool) -> some View {
        let count = group.rows.count
        return Button {
            if toggled.contains(group.id) { toggled.remove(group.id) } else { toggled.insert(group.id) }
        } label: {
            HStack(spacing: Space.xs) {
                (open ? KitIcon.disclosed : KitIcon.disclosure).image(Metric.iconMark)
                Text("\(count) closed session\(count == 1 ? "" : "s")")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kitType(.secondary)
        .foregroundStyle(.secondary)
        .padding(.leading, Space.md + Metric.subtaskIndent)
        .padding(.trailing, Space.md)
        .frame(height: Metric.boxRow)
        .help(open ? "Hide its closed sessions" : "Show its closed sessions")
        .uiTestAnchor("closed-fold:\(group.id)")
    }

    /// A session: its face, name and role; when it closed, or its state while it runs; Resume, or Focus while it runs.
    private func row(_ session: SessionItem, depth: Int) -> some View {
        let state = session.closedAt.map { "Closed " + model.ago($0) } ?? session.stateWords
        return HStack(spacing: Space.sm) {
            SessionFace(session, size: Metric.faceRow + Space.xs)
            Button { model.open(.session(session.id), push: true) } label: {
                HStack(spacing: Space.sm) {
                    Text(session.name).lineLimit(1)
                    if let role = model.role(named: session.role) { RoleChip(role: role) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(state).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1)
            if session.isRunning {
                Button("Focus") { model.open(session.id) }
                    .help("Bring its terminal forward in Ghostty")
                    .uiTestAnchor("focus:\(session.id)")
            } else {
                Button("Resume") { model.open(session.id) }
                    .help("Resume it in a new Ghostty tab")
                    .uiTestAnchor("resume:\(session.id)")
            }
        }
        .kitType(.title)
        .padding(.leading, Space.md + Metric.subtaskIndent * CGFloat(depth))
        .padding(.trailing, Space.md)
        .frame(height: Metric.boxRow + Space.xs)
        .uiTestAnchor("closed:\(session.id)")
    }
}

/// A team in Closed Sessions: its top session, open or closed, and its closed sessions under it.
struct ClosedGroup: Identifiable {
    var head: SessionItem
    /// Newest first, a sub-team stepped in under the closed session that started it.
    var rows: [(session: SessionItem, depth: Int)]
    /// A search found it in its rows: shown open, with those only.
    var searched = false

    var id: String { head.id }
}
