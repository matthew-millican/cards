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

    @Test("validatedForSave trims text, drops empty explanation and notes, and unlinks unknown outcomes")
    func validatedForSave() throws {
        let known = LearningOutcome(text: "known")
        let deck = Deck(title: "D", outcomes: [known], createdAt: now)
        let card = Card(
            deckID: deck.id,
            content: .freeText(prompt: " Q ", referenceAnswer: " A ", gradingNotes: "  "),
            explanation: "   ", outcomeIDs: [known.id, UUID()], createdAt: now)
        let clean = try card.validatedForSave(in: deck)
        #expect(clean.content == .freeText(prompt: "Q", referenceAnswer: "A", gradingNotes: nil))
        #expect(clean.explanation == nil)
        #expect(clean.outcomeIDs == [known.id])
    }

    @Test("validatedForSave rejects an invalid card")
    func validatedForSaveRejects() {
        let deck = Deck(title: "D", createdAt: now)
        #expect(throws: AppError.validation(ValidationIssue.promptEmpty.message)) {
            try free(prompt: "").validatedForSave(in: deck)
        }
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

    @Test("a card from a backup made before the ambient setting is shown in ambient mode; one left out stays out")
    func ambientSettingInBackups() throws {
        var card = Card(
            deckID: UUID(), content: .freeText(prompt: "Q", referenceAnswer: "A", gradingNotes: nil),
            createdAt: Date(timeIntervalSince1970: 0))
        card.showsInAmbient = false
        let encoded = try JSONEncoder().encode(card)
        #expect(try JSONDecoder().decode(Card.self, from: encoded) == card)

        var older = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        older["showsInAmbient"] = nil
        let olderData = try JSONSerialization.data(withJSONObject: older)
        #expect(try JSONDecoder().decode(Card.self, from: olderData).showsInAmbient)
    }
}
