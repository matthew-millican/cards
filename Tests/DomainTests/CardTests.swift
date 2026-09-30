import Foundation
import Testing

@testable import Domain

@Suite("Card")
struct CardTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let deckID = UUID()

    private func mc(
        prompt: String = "2 + 2?",
        options: [String] = ["3", "4", "5"],
        correctIndex: Int? = 1
    ) -> Card {
        let opts = options.map { ChoiceOption(text: $0) }
        let correct = correctIndex.map { opts[$0].id } ?? UUID()
        return Card(
            deckID: deckID,
            content: .multipleChoice(prompt: prompt, options: opts, correctOptionID: correct),
            createdAt: now)
    }

    private func free(prompt: String = "Define a group.", reference: String = "A set with an operation…") -> Card {
        Card(
            deckID: deckID,
            content: .freeText(prompt: prompt, referenceAnswer: reference, gradingNotes: nil),
            createdAt: now)
    }

    @Test("valid MC and free-text cards have no issues")
    func valid() {
        #expect(mc().validationIssues().isEmpty)
        #expect(free().validationIssues().isEmpty)
    }

    @Test("blank prompt is rejected for both kinds")
    func blankPrompt() {
        #expect(mc(prompt: " ").validationIssues() == [.promptEmpty])
        #expect(free(prompt: "").validationIssues() == [.promptEmpty])
    }

    @Test("MC needs 2 to 6 options")
    func optionCount() {
        #expect(mc(options: ["only"], correctIndex: 0).validationIssues() == [.tooFewOptions(min: 2)])
        let seven = (1...7).map(String.init)
        #expect(mc(options: seven, correctIndex: 0).validationIssues() == [.tooManyOptions(max: 6)])
    }

    @Test("MC options must be non-blank and distinct (case-insensitive)")
    func optionQuality() {
        #expect(mc(options: ["a", " ", "c"], correctIndex: 0).validationIssues() == [.optionEmpty])
        #expect(mc(options: ["Yes", "yes ", "No"], correctIndex: 0).validationIssues() == [.duplicateOptions])
    }

    @Test("MC must have a correct option that is one of the options")
    func correctOption() {
        #expect(mc(correctIndex: nil).validationIssues() == [.noCorrectOption])
    }

    @Test("free text needs a reference answer")
    func referenceAnswer() {
        #expect(free(reference: "  ").validationIssues() == [.referenceAnswerEmpty])
    }

    @Test("cleaned() trims text, drops empty explanation and grading notes")
    func cleaned() {
        var card = Card(
            deckID: deckID,
            content: .freeText(prompt: " Q ", referenceAnswer: " A ", gradingNotes: "  "),
            explanation: "   ",
            createdAt: now)
        card = card.cleaned()
        #expect(card.content == .freeText(prompt: "Q", referenceAnswer: "A", gradingNotes: nil))
        #expect(card.explanation == nil)
    }

    @Test("content round-trips through Codable, including the correct option id")
    func codable() throws {
        let original = mc()
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(Card.self, from: data) == original)
    }

    @Test("content exposes kind and prompt")
    func kindAndPrompt() {
        #expect(mc().content.kind == .multipleChoice)
        #expect(free().content.kind == .freeText)
        #expect(free(prompt: "P").content.prompt == "P")
    }
}
