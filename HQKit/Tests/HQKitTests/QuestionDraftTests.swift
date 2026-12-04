import Foundation
import Testing
@testable import HQKit

private func question(_ text: String, multi: Bool = false, options: [String] = ["Keep", "Drop", "Ask"]) -> PendingPrompt.Question {
    .init(question: text, header: "", multiSelect: multi, options: options.map { .init(label: $0, description: "") })
}

private let two = [question("Scope?"), question("Tags?", multi: true, options: ["perf", "ux"])]

@Test func aSingleChoiceMovesOnAndReviewSendsEveryAnswer() {
    var draft = QuestionDraft(questions: two)
    #expect(draft.several && !draft.lastStep && !draft.complete)
    let took = draft.handle(.digit(2))
    #expect(took)
    #expect(draft.tab == 1 && draft.answer(0).labels == ["Drop"] && draft.focus == 0)
    // A multi-select ticks and stays.
    _ = draft.handle(.digit(1))
    _ = draft.handle(.digit(2))
    _ = draft.handle(.digit(1))
    #expect(draft.tab == 1 && draft.answer(1).labels == ["ux"])
    let moved = draft.next()
    #expect(moved == nil && draft.reviewing && draft.lastStep && draft.complete)
    let sent = draft.next()
    #expect(sent == ["Scope?": .init(labels: ["Drop"]), "Tags?": .init(labels: ["ux"])])
}

@Test func oneQuestionSendsOnReturn() {
    var draft = QuestionDraft(questions: [question("Scope?")])
    _ = draft.handle(.digit(3))
    let sent = draft.next()
    #expect(draft.tab == 0 && draft.lastStep && sent == ["Scope?": .init(labels: ["Ask"])])
    // Tab and Escape are the window's then.
    let tab = draft.handle(.tab), escape = draft.handle(.escape)
    #expect(!tab && !escape)
}

@Test func escapeGoesBackOneAndTabsStayInBounds() {
    var draft = QuestionDraft(questions: two)
    let first = draft.handle(.escape)
    #expect(!first)
    _ = draft.handle(.tab)
    _ = draft.handle(.tab)
    _ = draft.handle(.tab)
    #expect(draft.reviewing)
    _ = draft.handle(.backTab)
    #expect(draft.tab == 1)
    let back = draft.handle(.escape)
    #expect(back && draft.tab == 0)
    draft.go(-3)
    #expect(draft.tab == 0)
}

@Test func arrowsWalkTheRowsAroundAndSpacePicks() {
    var draft = QuestionDraft(questions: [question("Scope?")])
    #expect(draft.rowCount == 4)
    _ = draft.handle(.up)
    #expect(draft.focus == 3)
    _ = draft.handle(.down)
    _ = draft.handle(.down)
    #expect(draft.focus == 1)
    _ = draft.handle(.space)
    #expect(draft.answer(0).labels == ["Drop"])
    // A digit past the rows is left.
    let past = draft.handle(.digit(5))
    #expect(!past)
}

@Test func typeSomethingIsAChoiceOfItsOwn() {
    var draft = QuestionDraft(questions: [question("Scope?")])
    _ = draft.handle(.digit(4))
    #expect(draft.keyboard == .own && draft.picks[0] == [3])
    draft.type("Only the push path")
    #expect(draft.answer(0) == .init(labels: [], other: "Only the push path"))
    // Another pick: the text stays for later but isn't sent.
    _ = draft.handle(.digit(1))
    #expect(draft.keyboard == nil && draft.answer(0) == .init(labels: ["Keep"]) && draft.own[0] == "Only the push path")
    // Typing makes it the choice again.
    draft.type("Only the pull path")
    #expect(draft.answer(0).other == "Only the pull path" && draft.answer(0).labels.isEmpty)
}

@Test func aMultiSelectAddsTheTypedTextToItsTicks() {
    var draft = QuestionDraft(questions: [question("Tags?", multi: true, options: ["perf", "ux"])])
    _ = draft.handle(.digit(2))
    draft.type("infra")
    #expect(draft.answer(0) == .init(labels: ["ux"], other: "infra") && draft.picks[0] == [1])
    draft.notes[0] = "Both matter"
    #expect(draft.answer(0).note == "Both matter")
}

@Test func reviewWaitsForEveryAnswer() {
    var draft = QuestionDraft(questions: two)
    draft.go(2)
    #expect(draft.reviewing && !draft.complete && !draft.answered(0))
    draft.go(0)
    draft.type("   ")
    #expect(!draft.answered(0))
}

/// Going back to a question whose own text was typed, then left for an option, keeps the option.
@Test func goingBackKeepsTheChoiceOverTheTypedText() {
    var draft = QuestionDraft(questions: two)
    _ = draft.handle(.digit(4))
    draft.type("Only the push path")
    _ = draft.handle(.digit(1))
    #expect(draft.tab == 1)
    _ = draft.handle(.escape)
    #expect(draft.tab == 0 && draft.answer(0) == .init(labels: ["Keep"]) && draft.own[0] == "Only the push path")
}
