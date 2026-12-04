import Foundation

/// The answer form's state for a question HQ holds (DESIGN.md §8, The answer form; T-976): the question shown, the picks,
/// the typed text and notes, the row the keys are on, and what each key and click does to them.
public struct QuestionDraft: Sendable, Equatable {
    /// The keys the form takes; the others go on.
    public enum Key: Sendable, Equatable { case escape, down, up, space, tab, backTab, digit(Int) }
    /// The form's text fields: Type something's and the note.
    public enum Field: Sendable, Hashable { case own, note }

    public let questions: [PendingPrompt.Question]
    /// The question shown; past the last, Review, when there are several.
    public private(set) var tab = 0
    /// The rows picked, by question: an option's index, or Type something's (the options' count).
    public private(set) var picks: [Int: Set<Int>] = [:]
    public var own: [Int: String] = [:]
    public var notes: [Int: String] = [:]
    /// The row ↑ ↓ are on, its preview shown.
    public private(set) var focus = 0
    /// Where the keyboard goes after the last pick or move: Type something's field, or out of the fields.
    public private(set) var keyboard: Field?

    public init(questions: [PendingPrompt.Question]) {
        self.questions = questions
    }

    public var several: Bool { questions.count > 1 }
    /// The Review tab, after the questions: every answer, then Send Answers.
    public var reviewing: Bool { several && tab == questions.count }
    public var current: PendingPrompt.Question? { questions.indices.contains(tab) ? questions[tab] : nil }
    /// Options, then Type something.
    public var rowCount: Int { (current?.options.count ?? 0) + 1 }
    /// Return sends: one question, or Review.
    public var lastStep: Bool { !several || reviewing }
    public var complete: Bool { questions.indices.allSatisfy(answered) }

    public func answered(_ index: Int) -> Bool { !answer(index).isEmpty }

    /// A single choice sends the typed text only while Type something is the choice; a multi-select adds it to the ticks.
    public func answer(_ index: Int) -> PromptAnswer.Answer {
        let question = questions[index]
        let labels = (picks[index] ?? []).sorted().compactMap { question.options.indices.contains($0) ? question.options[$0].label : nil }
        let typed = question.multiSelect || picks[index]?.contains(question.options.count) == true
        return .init(labels: labels, other: typed ? own[index] : nil, note: notes[index])
    }

    /// Every answer, by question text, as Send Answers sends them.
    public var answers: [String: PromptAnswer.Answer] {
        Dictionary(questions.indices.map { (questions[$0].question, answer($0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// A click or a key on a row. Type something takes the keyboard; a single choice moves on to the next question, as the
    /// terminal does; a multi-select ticks or unticks.
    public mutating func pick(_ index: Int) {
        guard let question = current else { return }
        focus = index
        guard index < question.options.count else {
            keyboard = .own
            if !question.multiSelect { picks[tab] = [index] }
            return
        }
        keyboard = nil
        var set = picks[tab] ?? []
        if question.multiSelect {
            if set.contains(index) { set.remove(index) } else { set.insert(index) }
        } else {
            // The typed text stays, for when Type something is chosen again.
            set = [index]
        }
        picks[tab] = set
        if several, !question.multiSelect { go(tab + 1) }
    }

    /// Text typed into Type something: on a single choice, it becomes the choice.
    public mutating func type(_ text: String) {
        own[tab] = text
        guard let question = current, !question.multiSelect, !text.isEmpty else { return }
        picks[tab] = [question.options.count]
    }

    /// A question's tab, or Review: kept within them, its first row in focus, out of the fields.
    public mutating func go(_ index: Int) {
        tab = min(max(index, 0), several ? questions.count : 0)
        focus = 0
        keyboard = nil
    }

    /// Return: the next question, else the answers to send.
    public mutating func next() -> [String: PromptAnswer.Answer]? {
        guard lastStep else {
            go(tab + 1)
            return nil
        }
        return answers
    }

    /// 1–9 pick, ↑ ↓ move around the rows, Space picks, Tab and ⇧Tab move between questions, Escape goes back one: false
    /// for a key it leaves (Escape on the first question closes the window).
    public mutating func handle(_ key: Key) -> Bool {
        switch key {
        case .escape:
            guard several, tab > 0 else { return false }
            go(tab - 1)
        case .down: focus = (focus + 1) % max(rowCount, 1)
        case .up: focus = (focus + rowCount - 1) % max(rowCount, 1)
        case .space: pick(focus)
        case .tab, .backTab:
            guard several else { return false }
            go(key == .backTab ? tab - 1 : tab + 1)
        case .digit(let digit):
            guard digit >= 1, digit <= rowCount else { return false }
            pick(digit - 1)
        }
        return true
    }
}
