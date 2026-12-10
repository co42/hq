import AppKit
import HQKit
import SwiftUI

/// A question HQ holds for its session, answered in the session's window (DESIGN.md §8, The answer form; T-976): a tab per question
/// and Review when there are several, each option with its description, the focused option's preview beside them,
/// Type something, a note. 1–9 pick, ↑ ↓ move, Tab moves between questions, Return goes on and sends. Its rules are
/// `QuestionDraft`'s.
struct QuestionForm: View {
    let prompt: PendingPrompt
    @Environment(AppModel.self) private var model
    @State private var draft: QuestionDraft
    @FocusState private var typing: QuestionDraft.Field?

    init(prompt: PendingPrompt) {
        self.prompt = prompt
        _draft = State(initialValue: QuestionDraft(questions: prompt.questions))
    }

    private var questions: [PendingPrompt.Question] { draft.questions }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if draft.several { tabs }
            AnswerScroll {
                if let question = draft.current {
                    MarkdownSurface(text: question.question)
                        .kitType(.title)
                        .uiTestAnchor("answer-question-\(draft.tab)")
                    if question.multiSelect { Text("Pick any.").kitType(.secondary).foregroundStyle(.secondary) }
                    let previews = question.options.contains { $0.preview != nil }
                    if previews, !model.narrowWindow {
                        HStack(alignment: .top, spacing: Space.md) {
                            options(question).frame(maxWidth: .infinity)
                            preview(question).frame(maxWidth: .infinity)
                        }
                    } else {
                        options(question)
                        if previews { preview(question) }
                    }
                } else {
                    summary
                }
            }
            if draft.current != nil {
                TextField("Note for Claude (optional)", text: noteText(draft.tab))
                    .textFieldStyle(.roundedBorder)
                    .focused($typing, equals: .note)
                    .uiTestAnchor("answer-note")
            }
            HStack(spacing: Space.sm) {
                Spacer(minLength: 0)
                Button("Decline") { send(.decline) }
                    .pushButton()
                    .help("Answer nothing: Claude goes on without it, as Esc in the terminal")
                    .uiTestAnchor("answer-decline")
                Button(draft.lastStep ? (draft.several ? "Send Answers" : "Send Answer") : "Next") { next() }
                    .mainButton()
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.lastStep && !draft.complete)
                    .help(draft.lastStep ? "Send to Claude (Return)" : "The next question (Return)")
                    .uiTestAnchor("answer-send")
            }
        }
        .answerKeys(prompt, model) { take($0) }
        .uiTestAnchor("answer-form")
    }

    private var tabs: some View {
        HStack(spacing: Space.xs) {
            ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                tabButton(question.header.isEmpty ? "Question \(index + 1)" : question.header, index: index, done: draft.answered(index))
            }
            tabButton("Review", index: questions.count, done: false)
        }
    }

    private func tabButton(_ title: String, index: Int, done: Bool) -> some View {
        Button { go(index) } label: {
            HStack(spacing: Space.xs) {
                Text(title).lineLimit(1)
                if done { KitIcon.copied.image() }
            }
            .padding(.horizontal, Space.sm)
            .frame(height: Metric.boxRow - Space.sm)
            .foregroundStyle(draft.tab == index ? AnyShapeStyle(Ink.onAccent.color) : AnyShapeStyle(.primary))
            .background(draft.tab == index ? AnyShapeStyle(Ink.accent.color) : AnyShapeStyle(Ink.neutralFill.color), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(index == questions.count ? "Every answer, to check before Send Answers" : questions[index].question)
        .uiTestAnchor(index == questions.count ? "answer-tab-review" : "answer-tab-\(index)")
    }

    private func options(_ question: PendingPrompt.Question) -> some View {
        let picks = draft.picks[draft.tab] ?? []
        return VStack(alignment: .leading, spacing: Metric.lineGap) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                Button { pick(index) } label: {
                    row(index, picked: picks.contains(index), multi: question.multiSelect) {
                        VStack(alignment: .leading, spacing: Metric.lineGap) {
                            Text(option.label).kitType(.titleStrong)
                            if !option.description.isEmpty {
                                MarkdownLine.text(option.description).kitType(.secondary).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .uiTestAnchor("answer-option-\(index + 1)")
            }
            let typed = !(draft.own[draft.tab] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            row(question.options.count, picked: question.multiSelect ? typed : picks.contains(question.options.count),
                multi: question.multiSelect) {
                TextField("Type something…", text: ownText)
                    .textFieldStyle(.plain)
                    .kitType(.title)
                    .focused($typing, equals: .own)
                    // A click into it chooses it, its row ringed: never the keyboard AppKit lends it as the window shows.
                    .simultaneousGesture(TapGesture().onEnded { pick(question.options.count) })
            }
            .uiTestAnchor("answer-own")
        }
    }

    private func row(_ index: Int, picked: Bool, multi: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Group {
                if multi {
                    (picked ? KitIcon.checked : KitIcon.unchecked).image()
                        .foregroundStyle(picked ? AnyShapeStyle(Ink.accent.color) : AnyShapeStyle(.secondary))
                } else {
                    KeyLabel(key: "\(index + 1)")
                }
            }
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs + Metric.lineGap)
        .contentShape(Rectangle())
        .background(picked ? AnyShapeStyle(Ink.rowSelection.color) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .uiTestAnchor(picked ? "answer-picked-\(index + 1)" : "answer-row-\(index + 1)")
        .overlay {
            if draft.focus == index {
                RoundedRectangle(cornerRadius: Radius.row, style: .continuous).strokeBorder(Ink.accent.color.opacity(0.6))
            }
        }
    }

    @ViewBuilder
    private func preview(_ question: PendingPrompt.Question) -> some View {
        let shown = question.options.indices.contains(draft.focus) ? draft.focus : (draft.picks[draft.tab]?.min() ?? 0)
        if let text = question.options.indices.contains(shown) ? question.options[shown].preview : nil {
            MarkdownSurface(text: text)
                .id("\(draft.tab)-\(shown)")
                .uiTestAnchor("answer-preview")
        } else {
            Text("No preview for this option.").kitType(.secondary).foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                    Text(question.header.isEmpty ? "Question \(index + 1)" : question.header)
                        .kitType(.secondary).foregroundStyle(.secondary)
                        .frame(width: Metric.answerLabel, alignment: .leading)
                    let text = draft.answer(index).text
                    Text(text.isEmpty ? "Not answered" : text)
                        .kitType(text.isEmpty ? .title : .titleStrong)
                        .foregroundStyle(text.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                }
            }
        }
        .uiTestAnchor("answer-summary")
    }

    /// A key the draft takes; ↑ ↓ leave the keyboard where it is, the others move it as their pick or move says.
    private func take(_ event: NSEvent) -> Bool {
        guard let key = Self.key(event), draft.handle(key) else { return false }
        if key != .down, key != .up { typing = draft.keyboard }
        return true
    }

    private static func key(_ event: NSEvent) -> QuestionDraft.Key? {
        switch event.keyCode {
        case KeyCode.escape: .escape
        case KeyCode.down: .down
        case KeyCode.up: .up
        case KeyCode.space: .space
        case KeyCode.tab: event.modifierFlags.contains(.shift) ? .backTab : .tab
        default: event.charactersIgnoringModifiers.flatMap(Int.init).map(QuestionDraft.Key.digit)
        }
    }

    // MARK: Answering

    private func pick(_ index: Int) {
        draft.pick(index)
        typing = draft.keyboard
    }

    private func go(_ index: Int) {
        draft.go(index)
        typing = draft.keyboard
    }

    private func next() {
        if let answers = draft.next() {
            send(.answers(answers))
        } else {
            typing = draft.keyboard
        }
    }

    private func send(_ answer: PromptAnswer) {
        model.answer(prompt.id, with: answer)
    }

    private func noteText(_ index: Int) -> Binding<String> {
        Binding { draft.notes[index] ?? "" } set: { draft.notes[index] = $0 }
    }

    /// The question shown's own text: typed into, on a single choice it becomes the choice.
    private var ownText: Binding<String> {
        Binding { draft.own[draft.tab] ?? "" } set: { draft.type($0) }
    }
}

/// A plan HQ holds for its session (DESIGN.md §8, The answer form; T-976): the plan, what to change, and the terminal's two
/// approvals as buttons. Return approves, or sends the feedback once there is some.
struct PlanForm: View {
    let prompt: PendingPrompt
    @Environment(AppModel.self) private var model
    @State private var feedback = ""

    private var change: String { feedback.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            AnswerScroll {
                MarkdownSurface(text: prompt.plan ?? "")
                    .padding(Space.md)
                    .uiTestAnchor("answer-plan")
            }
            .background(Ink.editor, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            HStack(spacing: Space.sm) {
                TextField("Tell Claude what to change", text: $feedback)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(sendBack)
                    .uiTestAnchor("answer-feedback")
                Button("Send Feedback", action: sendBack)
                    .pushButton()
                    .disabled(change.isEmpty)
                    .help("Keep planning: Claude gets your text and revises the plan")
                    .uiTestAnchor("answer-send-back")
            }
            HStack(spacing: Space.sm) {
                Spacer(minLength: 0)
                Button("Approve, Ask Before Edits") { model.answer(prompt.id, with: .approve(.default)) }
                    .pushButton()
                    .help("Claude starts, asking before each edit")
                    .uiTestAnchor("answer-approve-ask")
                Button("Approve") { model.answer(prompt.id, with: .approve(.auto)) }
                    .mainButton()
                    .keyboardShortcut(change.isEmpty ? .defaultAction : nil)
                    .help("Claude starts in auto mode (Return)")
                    .uiTestAnchor("answer-approve")
            }
        }
        .answerKeys(prompt, model)
        .uiTestAnchor("answer-form")
    }

    private func sendBack() {
        guard !change.isEmpty else { return }
        model.answer(prompt.id, with: .feedback(change))
    }
}

/// A permission HQ holds for its session (DESIGN.md §8, The answer form; T-976): what it wants to run, then Deny with an
/// optional reason, Always Allow when Claude Code offers rules or folders (a line says what it allows), Allow, Switch to Auto
/// Mode outside auto mode, and Allow. Return allows, or denies once a reason is typed.
struct PermissionForm: View {
    let prompt: PendingPrompt
    @Environment(AppModel.self) private var model
    @State private var reason = ""

    private var because: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            AnswerScroll {
                if let detail = prompt.detail { Text(detail).kitType(.body).foregroundStyle(.secondary) }
                if let summary = prompt.summary, !summary.isEmpty {
                    CodeBlock(text: summary, copies: true).uiTestAnchor("answer-input")
                }
                if prompt.canAlwaysAllow, let allows = prompt.allows {
                    Text("Always Allow: \(allows), from now on.").kitType(.secondary).foregroundStyle(.secondary)
                        .uiTestAnchor("answer-allows")
                }
            }
            HStack(spacing: Space.sm) {
                TextField("Reason (optional)", text: $reason)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if !because.isEmpty { deny() } }
                    .uiTestAnchor("answer-reason")
                Button("Deny", action: deny)
                    .pushButton()
                    .help("Claude doesn't run it and gets your reason")
                    .uiTestAnchor("answer-deny")
                if prompt.canAlwaysAllow {
                    Button("Always Allow") { model.answer(prompt.id, with: .alwaysAllow) }
                        .pushButton()
                        .help("Allow it, and from now on \(prompt.allows ?? "")")
                        .uiTestAnchor("answer-always")
                }
                if prompt.canSwitchToAuto {
                    Button("Allow, Switch to Auto Mode") { model.answer(prompt.id, with: .allowAuto) }
                        .pushButton()
                        .help("Allow it, and the session goes on in auto mode")
                        .uiTestAnchor("answer-allow-auto")
                }
                Button("Allow") { model.answer(prompt.id, with: .allow) }
                    .mainButton()
                    .keyboardShortcut(because.isEmpty ? .defaultAction : nil)
                    .help("Run it this once (Return)")
                    .uiTestAnchor("answer-allow")
            }
        }
        .answerKeys(prompt, model)
        .uiTestAnchor("answer-form")
    }

    private func deny() {
        model.answer(prompt.id, with: .deny(because.isEmpty ? nil : because))
    }
}

/// An answer form's body: as tall as it is, up to what leaves the session's header and the form's buttons in the modal, then
/// it scrolls on its own and the buttons stay at its foot.
struct AnswerScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var model
    @State private var height: CGFloat = 0

    /// The modal's page, as ModalHost sizes the modal, less the rest of the form.
    private var room: CGFloat {
        max(Metric.answerBodyMin, Metric.modalSize(window: model.windowSize).height - Metric.modalHeader - Metric.answerChrome)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .overlayScrollBar()
                .uiTestAnchors()
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, room))
        .uiTestAnchor("answer-body")
    }
}

extension View {
    /// A held form's keys while it shows: its own (`take`), and Escape in its fields (AnswerKeys).
    func answerKeys(_ prompt: PendingPrompt, _ model: AppModel, take: @escaping (NSEvent) -> Bool = { _ in false }) -> some View {
        onAppear { model.answerKeys = AnswerKeys(prompt: prompt.id, session: prompt.sessionID, take: take) }
            .onDisappear { if model.answerKeys?.prompt == prompt.id { model.answerKeys = nil } }
    }
}
