import AppKit
import HQKit
import SwiftUI
// MARK: Session

/// Rename… (T-905): the session's name edited where it shows, the keyboard in it, all of it selected. Return or leaving it
/// renames (a running session gets /rename typed), Escape drops the edit.
private struct SessionNameField: View {
    let session: SessionItem
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @FocusState private var typing: Bool
    @State private var held = false

    var body: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.plain)
            .kitType(.pageTitle)
            .oneLine($name)
            .focused($typing)
            .onSubmit { save() }
            .onExitCommand { model.renamingSession = nil }
            .preference(key: OwnsEscape.self, value: true)
            // Leaving it saves, once it has had the keyboard, while HQ is the active app: a background copy loses it on its own.
            .onChange(of: typing) { if typing { held = true } else if held, NSApp.isActive { save() } }
            .onAppear {
                name = session.name
                typing = true
            }
            // The accent outline 4 pt around it, as an edited description's: it reads as a field, the text where it was.
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Ink.accent).padding(-Space.xs).allowsHitTesting(false)
            }
            .uiTestAnchor("session-name-field")
    }

    private func save() {
        guard model.renamingSession == session.id else { return }
        model.renamingSession = nil
        model.rename(session: session.id, to: name)
    }
}

struct SessionModal: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.session(id) {
            ModalPage {
                HStack(spacing: Space.lg) {
                    SessionFace(session, size: Metric.faceModal)
                        .task(id: id) { model.learnBackground(id) }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if model.renamingSession == id {
                            SessionNameField(session: session)
                        } else {
                            Text(session.name).kitType(.pageTitle).lineLimit(2)
                        }
                        Text(session.place).kitType(.secondary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: Space.sm) {
                            SessionStatePill(session: session, now: model.now, tall: true)
                                .uiTestAnchor("session-state")
                            // What it runs on, "Opus VH · 442k", while it runs (T-446, T-475); Model ▸, Effort ▸ and Role ▸ are in ⋯.
                            ModelChip(session: session, tall: true)
                                .uiTestAnchor("session-model")
                        }
                    }
                }
                // A prompt HQ holds always shows: the line of the one answered before never hides it.
                if model.prompt(of: id) == nil, let note = model.answerNotes[id] { answerNoteBox(note) } else if session.status.needsYou { needsYouBox(session) }
                if let ping = session.ping { pingBox(session, ping) }
                if session.isRunning, model.backgroundHandles[id] != nil {
                    Text("Running in the background (claude --bg), in no terminal of its own: Focus brings forward a Ghostty tab that shows it, when one does. Close Session stops it.")
                        .kitType(.callout).foregroundStyle(.secondary)
                } else if session.isRunning, let tty = session.tty, !session.inGhostty {
                    Text("Running in another terminal, \(tty): HQ can't bring it forward or close it.").kitType(.callout).foregroundStyle(.secondary)
                } else if session.isRunning, session.tty == nil {
                    Text("HQ doesn't know its terminal, so it can't bring it forward: it may run in an editor or the Claude app.")
                        .kitType(.callout).foregroundStyle(.secondary)
                }
                ModalGroup(title: "Works on") {
                    ModalBox {
                        let tasks = model.tasks(of: id)
                        ForEach(tasks) { task in
                            TaskLine(id: task.id, anchor: "works-on:\(task.id)", removeHelp: "Unlink this task from the session") {
                                model.unlink(task: task.id, session: id)
                            }
                        }
                        if tasks.isEmpty {
                            Text("On no task yet. Drop a task on its card.")
                                .kitType(.callout).foregroundStyle(.secondary)
                                .padding(.horizontal, Space.md).frame(height: Metric.boxRow)
                        }
                    }
                }
                // Its team: the sessions under it, as a task's Subtasks (T-411).
                let team = model.team(of: id)
                if !team.isEmpty {
                    ModalGroup(title: "Its sessions · \(team.count)") { TeamRows(rows: team) }
                }
                let outputs = model.outputs(ofSession: id)
                if !outputs.isEmpty {
                    ModalGroup(title: "Made and linked") { OutputRows(routes: outputs) }
                }
                if let message = session.lastMessage, !message.isEmpty {
                    ModalGroup(title: "Last message") {
                        MarkdownSurface(text: message, look: .compact)
                    }
                }
                ModalGroup(title: "Details") {
                    ModalBox {
                        if let role = model.role(named: session.role) {
                            DetailRow(label: "Role") {
                                Button { model.openRoles(role.name, push: true) } label: { RoleChip(role: role) }
                                    .buttonStyle(PlateButtonStyle(shape: .capsule))
                                    .help("\(role.name): open it in Roles")
                                    .uiTestAnchor("session-role")
                            }
                        }
                        if let parent = model.parentSession(of: id) {
                            DetailRow(label: "Started by") {
                                SessionLinkChip(session: parent, help: "Open \(parent.name)", anchor: "session-parent") {
                                    model.open(.session(parent.id), push: true)
                                }
                            }
                        }
                        CopyableValue(label: "Directory", value: session.cwd)
                        if !session.branch.isEmpty { CopyableValue(label: "Branch", value: session.branch) }
                        CopyableValue(label: "Started", value: session.started.formatted(date: .abbreviated, time: .shortened))
                        CopyableValue(label: "Session ID", value: session.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func needsYouBox(_ session: SessionItem) -> some View {
        let failed = session.status.state == .failed
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(model.prompt(of: session.id)?.title ?? session.askTitle ?? session.status.title)
                .kitType(.titleStrong)
                .foregroundStyle(failed ? Ink.danger.text.color : Ink.attention.text.color)
            switch session.status.state {
            case .waiting(.question):
                if let prompt = model.prompt(of: session.id), prompt.kind == .question {
                    QuestionForm(prompt: prompt).id(prompt.id)
                } else {
                    if let question = session.question { MarkdownSurface(text: question) }
                    ForEach(Array(session.options.enumerated()), id: \.offset) { index, option in
                        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                            Text("\(index + 1)").kitType(.meta).foregroundStyle(.secondary)
                            Text(option).kitType(.body)
                        }
                    }
                    if session.questionCount > 1 {
                        let more = session.questionCount - 1
                        Text(more == 1 ? "And 1 more question." : "And \(more) more questions.")
                            .kitType(.secondary).foregroundStyle(.secondary)
                    }
                }
            case .waiting(.plan):
                if let prompt = model.prompt(of: session.id), prompt.kind == .plan {
                    PlanForm(prompt: prompt).id(prompt.id)
                } else if let path = session.planPath {
                    Group {
                        if let plan = model.diskTexts[path]?.text {
                            MarkdownSurface(text: plan)
                                .padding(Space.md)
                                .background(Ink.editor, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                        } else {
                            LoadingLine(title: "Loading the plan…")
                        }
                    }
                    .task(id: session.status.since) {
                        await model.readDiskText(path, version: session.status.since) { (try? String(contentsOfFile: $0, encoding: .utf8)) ?? "" }
                    }
                }
            case .waiting(.permission):
                if let prompt = model.prompt(of: session.id), prompt.kind == .permission {
                    PermissionForm(prompt: prompt).id(prompt.id)
                } else {
                    if let detail = session.toolDetail { Text(detail).kitType(.body).foregroundStyle(.secondary) }
                    if let input = session.toolInput { CodeBlock(text: input, copies: true) }
                }
            case .failed:
                Text("Nothing is lost: resume the session to carry on.").kitType(.callout).foregroundStyle(.secondary)
            default:
                EmptyView()
            }
            if failed {
                Text("Answer in its terminal: Focus.").kitType(.secondary).foregroundStyle(.secondary)
            } else if model.prompt(of: session.id) == nil, !model.awaitsHandOver {
                // HQ doesn't hold it: why, and the way to the terminal that does (T-985). A held form says nothing of the
                // terminal: the header's Focus reaches it. Just launched, nothing yet: its hook may bring it back (T-990).
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text(model.unheld[session.id]?.line ?? "Answer it in its terminal.")
                        .kitType(.secondary).foregroundStyle(.secondary)
                        .uiTestAnchor("answer-unheld")
                    Spacer(minLength: 0)
                    Button("Focus") { model.open(session.id) }
                        .help("Bring its terminal forward, to answer there")
                }
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(glow: failed ? Ink.danger.mark.color : Ink.attention.mark.color)
    }

    /// After an answer from HQ, until its turn ends (T-976).
    private func answerNoteBox(_ note: AnswerNote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            switch note {
            case .sent(let line):
                Text("Sent").kitType(.titleStrong)
                Text(line).kitType(.title).foregroundStyle(.secondary).lineLimit(2)
            case .late:
                Text("Answered in the terminal").kitType(.titleStrong)
                Text("Nothing was sent from HQ.").kitType(.title).foregroundStyle(.secondary)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .uiTestAnchor("answer-note-line")
    }

    /// Its ping, while it waits on the user (T-893): when, its words in full, what it links; Done once it no longer holds.
    @ViewBuilder
    private func pingBox(_ session: SessionItem, _ ping: SessionPing) -> some View {
        let routes = ping.links.compactMap(ModalRoute.init(key:)).filter { $0 != .session(session.id) }
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text("Pinged \(AppModel.ago(ping.at, now: model.now))")
                    .kitType(.titleStrong)
                    .foregroundStyle(Ink.attention.text)
                Spacer(minLength: 0)
                Button("Done") { model.readPings(of: session.id, by: "its window") }
                    .buttonStyle(PlateButtonStyle(shape: .capsule, outset: CGSize(width: Space.sm, height: Metric.lineGap)))
                    .kitType(.callout)
                    .help("It no longer waits on you")
                    .uiTestAnchor("ping-done")
            }
            MarkdownLine.text(ping.text)
                .kitType(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if !routes.isEmpty {
                HStack(spacing: Space.xs) {
                    ForEach(routes.prefix(4), id: \.self) { route in
                        Button { model.open(route, push: true) } label: { OutputChip(route: route, plated: true) }
                            .buttonStyle(.plain)
                            .help("Open \(model.title(of: route))")
                    }
                }
            }
            Text(session.isRunning ? "Looking at its terminal reads it: Focus." : "Resume it to carry on.")
                .kitType(.secondary)
                .foregroundStyle(.secondary)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(glow: Ink.attention.mark.color)
        .uiTestAnchor("session-ping")
    }
}

/// A session's team in its window: a row per session under it, deeper ones stepped in; a click selects, a double-click
/// opens it over this one (Back returns).
private struct TeamRows: View {
    let rows: [(session: SessionItem, depth: Int)]
    @Environment(AppModel.self) private var model

    var body: some View {
        ModalBox(rows: true) {
            ForEach(rows, id: \.session.id) { row in
                let session = row.session
                SessionRowLine(session: session, indent: row.depth - 1) { EmptyView() }
                .selectOpen(.session(session.id), push: true)
                .uiTestAnchor("team-row:\(session.id)")
            }
        }
    }
}

/// A session window's actions: Randomize Face, Copy, Focus or Resume, then ⋯.
struct SessionActions: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.session(id) {
            Button("Randomize Face", icon: .randomize) { model.randomizeFace(id) }
                .labelStyle(.iconOnly)
                .help("Give it another face")
                .uiTestAnchor("randomize-face")
            CopyItemButton(route: .session(id))
            Button(session.isRunning ? "Focus" : "Resume") { model.open(id) }
                .disabled(session.isRunning && session.tty == nil)
                .mainButton()
                .help(session.isRunning ? "Bring its terminal forward (⌘O)" : "Resume it in a new Ghostty tab (⌘O)")
                .uiTestAnchor("session-main-action")
            ModalMore(anchor: "session-more") { SessionMenu(session: session) }
        }
    }
}

/// A session as a chip: its face and name, quieter once it ended; a click acts on it (Roles' Used by, a session's Started by).
struct SessionLinkChip: View {
    let session: SessionItem
    let help: String
    let anchor: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                SessionFace(session, size: Metric.faceChip, badged: false)
                Text(session.name).lineLimit(1).truncationMode(.tail)
            }
            .kitType(.secondary)
            .foregroundStyle(session.isRunning ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.leading, Space.xs)
            .padding(.trailing, Space.sm)
            .frame(height: Metric.chipHeight + Space.xs)
            .frame(maxWidth: Metric.linkedTaskMax)
            .background(Ink.neutralFill.color, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .uiTestAnchor(anchor)
    }
}

/// A session on one line in a window: its face, name and role, its state's capsule, then what it offers (a team's rows,
/// Closed Sessions).
struct SessionRowLine<Actions: View>: View {
    let session: SessionItem
    /// Its depth under the first row.
    let indent: Int
    /// Where its face starts, inside a box without its own inset.
    var inset = Space.sm
    @ViewBuilder let actions: Actions
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.sm) {
            SessionFace(session, size: Metric.faceRow + Space.xs)
            Text(session.name).kitType(.title).lineLimit(1)
            if let role = model.role(named: session.role) { RoleChip(role: role) }
            Spacer(minLength: Space.sm)
            SessionStatePill(session: session, now: model.now)
            actions
        }
        .padding(.leading, inset + Metric.subtaskIndent * CGFloat(indent))
        .padding(.trailing, inset)
        .frame(height: Metric.boxRow + Space.xs)
    }
}
