import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Making a well-known multiple-choice card written")
struct WrittenVersionTests {
    /// One multiple-choice card, and its harness.
    private func oneCard() async throws -> (Harness, Card) {
        let (harness, deck) = try await harnessWithCards()
        return (harness, try #require(try await harness.store.cards(deckID: deck.id).first))
    }

    /// Records an earlier answer to `card`, `daysAgo` days ago, leaving it due now.
    private func answered(
        _ card: Card, _ outcome: ReviewOutcome, daysAgo: Double, mode: ReviewMode = .session, in harness: Harness
    ) async throws {
        let when = harness.clock.now.addingTimeInterval(-daysAgo * 86_400)
        let event = ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: when, mode: mode, outcome: outcome,
            rating: outcome == .correct ? .good : .again, responseTime: 5, selectedOptionID: nil)
        let state = MemoryState(stability: 1, difficulty: 5, lastReviewedAt: when, dueAt: when)
        try await harness.store.record(event, state: state)
    }

    /// Starts a session and answers its card correctly, returning the session.
    private func answerCorrectly(_ harness: Harness, isPractice: Bool = false) async throws -> StudySessionViewModel {
        let model = session(harness)
        model.isPractice = isPractice
        await model.start()
        try await model.choose(correctOption(#require(currentQuestion(model))))
        return model
    }

    @Test("offered once the last three session answers are correct, a slow one included")
    func offeredAfterThreeCorrect() async throws {
        let (harness, card) = try await oneCard()
        try await answered(card, .correct, daysAgo: 6, in: harness)
        try await answered(card, .correct, daysAgo: 3, in: harness)

        #expect(try await answerCorrectly(harness).offersWrittenVersion)
    }

    @Test("not offered after two correct answers, nor with a miss among the last three")
    func notYet() async throws {
        let (harness, card) = try await oneCard()
        try await answered(card, .correct, daysAgo: 3, in: harness)
        #expect(try await !answerCorrectly(harness).offersWrittenVersion, "only two")

        let (missed, missedCard) = try await oneCard()
        try await answered(missedCard, .correct, daysAgo: 6, in: missed)
        try await answered(missedCard, .dontKnow, daysAgo: 3, in: missed)
        #expect(try await !answerCorrectly(missed).offersWrittenVersion, "\"I don't know\" among the last three")
    }

    @Test("ambient answers and practice do not count")
    func onlySessions() async throws {
        let (harness, card) = try await oneCard()
        try await answered(card, .correct, daysAgo: 6, mode: .ambient, in: harness)
        try await answered(card, .correct, daysAgo: 3, mode: .ambient, in: harness)
        #expect(try await !answerCorrectly(harness).offersWrittenVersion)

        let (practised, practisedCard) = try await oneCard()
        try await answered(practisedCard, .correct, daysAgo: 6, in: practised)
        try await answered(practisedCard, .correct, daysAgo: 3, in: practised)
        #expect(try await !answerCorrectly(practised, isPractice: true).offersWrittenVersion)
    }

    @Test("Not Now hides the offer until three more correct answers")
    func notNow() async throws {
        let (harness, card) = try await oneCard()
        try await answered(card, .correct, daysAgo: 6, in: harness)
        try await answered(card, .correct, daysAgo: 3, in: harness)
        let model = try await answerCorrectly(harness)
        model.declineWrittenVersion()
        #expect(!model.offersWrittenVersion)

        harness.clock.advance(days: 10)
        try await answered(card, .correct, daysAgo: 5, in: harness)
        #expect(try await !answerCorrectly(harness).offersWrittenVersion, "two since Not Now")

        harness.clock.advance(days: 60)
        try await answered(card, .correct, daysAgo: 1, in: harness)
        #expect(try await answerCorrectly(harness).offersWrittenVersion, "three more since Not Now")
    }

    @Test("the editor opens it as written, the correct option as the reference answer, the rest kept")
    func editorFilledIn() async throws {
        let (harness, card) = try await oneCard()
        let deck = try #require(try await harness.store.deck(id: card.deckID))
        let editor = CardEditorViewModel(
            writtenVersionOf: card, deck: deck, cards: harness.store, reviews: harness.store,
            changes: harness.changes, clock: harness.clock, onSaved: {})

        #expect(editor.isMakingWritten)
        #expect(editor.kind == .freeText)
        #expect(editor.prompt == card.content.prompt)
        guard case .multipleChoice(_, let options, let correctID) = card.content else { return }
        #expect(editor.referenceAnswer == options.first { $0.id == correctID }?.text)
        #expect(editor.currentCard.source == card.source && editor.currentCard.outcomeIDs == card.outcomeIDs)
        #expect(!editor.isDirty, "closing straight away asks nothing")
    }

    @Test("saving makes the card written and starts its schedule over, keeping its history")
    func savingConverts() async throws {
        let (harness, card) = try await oneCard()
        try await answered(card, .correct, daysAgo: 3, in: harness)
        let deck = try #require(try await harness.store.deck(id: card.deckID))
        var saved = false
        let editor = CardEditorViewModel(
            writtenVersionOf: card, deck: deck, cards: harness.store, reviews: harness.store,
            changes: harness.changes, clock: harness.clock, onSaved: { saved = true })
        editor.prompt = "What is the answer?"

        #expect(await editor.save())
        #expect(saved)
        let written = try #require(try await harness.store.card(id: card.id))
        #expect(written.content.kind == .freeText)
        #expect(written.content.prompt == "What is the answer?")
        #expect(try await harness.store.memoryStates()[card.id] == nil, "asked afresh")
        #expect(try await harness.store.events(deckID: card.deckID).count == 1, "history kept")
    }
}
