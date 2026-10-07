import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("DeckDetailViewModel")
struct DeckDetailViewModelTests {
    private func model(_ harness: Harness, deck: Deck) -> DeckDetailViewModel {
        DeckDetailViewModel(deckID: deck.id, environment: harness.environment(), changes: harness.changes)
    }

    @Test("loads the deck and its cards")
    func loads() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id))
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(detail.deck?.title == "D")
        #expect(detail.cards.count == 1)
        #expect(!detail.isMissing)
    }

    @Test("an active deck says what a session would study; a completed one is not studied")
    func ready() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id))
        try await harness.store.save(harness.mcCard(deckID: deck.id))
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(detail.ready?.new == 2)
        #expect(detail.ready?.due == 0)

        try await harness.store.save(deck.withStatus(.completed, at: harness.clock.now))
        await detail.load()
        #expect(detail.ready == nil)
    }

    @Test("suggested cards waiting for review are found; a draft with none is not")
    func waitingSuggestions() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(detail.waitingSuggestions == nil)

        var draft = SuggestionDraft(deckID: deck.id)
        draft.failedPages = [1...20]
        try harness.drafts.save(draft)
        await detail.load()
        #expect(detail.waitingSuggestions == nil, "nothing to review")

        draft.suggestions = [Suggestion(card: harness.mcCard(deckID: deck.id))]
        try harness.drafts.save(draft)
        await detail.load()
        #expect(detail.waitingSuggestions == draft)
    }

    @Test("a missing or deleted deck is reported as missing")
    func missing() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        let detail = model(harness, deck: deck)
        try await harness.store.softDelete(id: deck.id, at: harness.clock.now)
        await detail.load()
        #expect(detail.isMissing)
        #expect(detail.deck == nil)
        #expect(detail.cards.isEmpty)
    }

    @Test("outcome coverage counts cards per outcome and exposes uncovered outcomes")
    func coverage() async throws {
        let harness = Harness()
        let deck = harness.deck("D", outcomes: ["covered", "uncovered"])
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id, outcomeIDs: [deck.outcomes[0].id]))
        try await harness.store.save(harness.mcCard(deckID: deck.id, outcomeIDs: [deck.outcomes[0].id]))
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(detail.progress?.outcomes.map(\.cardCount) == [2, 0])
        #expect(detail.outcomeText(for: deck.outcomes[1].id) == "uncovered")
        #expect(detail.outcomeText(for: UUID()) == nil)
    }

    @Test("complete, reopen and archive update the deck")
    func statuses() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        let detail = model(harness, deck: deck)
        await detail.load()
        await detail.setStatus(.completed)
        await detail.load()
        #expect(detail.deck?.status == .completed)
        #expect(detail.deck?.completedAt != nil)
        await detail.setStatus(.active)
        await detail.load()
        #expect(detail.deck?.status == .active)
        #expect(detail.deck?.completedAt == nil)
        await detail.setStatus(.archived)
        await detail.load()
        #expect(detail.deck?.status == .archived)
    }

    @Test("deleting the deck moves it to Recently Deleted and keeps its cards")
    func deleteDeck() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id))
        let detail = model(harness, deck: deck)
        await detail.deleteDeck()
        #expect(try await harness.store.decks().isEmpty)
        #expect(try await harness.store.deletedDecks().count == 1)
        #expect(try await harness.store.cards(deckID: deck.id).count == 1)
    }

    @Test("deleting a card and suspending a card")
    func cardActions() async throws {
        let harness = Harness()
        let deck = harness.deck("D")
        try await harness.store.save(deck)
        let keep = harness.mcCard(deckID: deck.id, prompt: "keep")
        let drop = harness.mcCard(deckID: deck.id, prompt: "drop")
        try await harness.store.save(keep)
        try await harness.store.save(drop)
        let detail = model(harness, deck: deck)
        await detail.load()

        await detail.toggleSuspended(keep)
        await detail.deleteCard(drop)
        await detail.load()
        #expect(detail.cards.map(\.id) == [keep.id])
        #expect(detail.cards.first?.suspended == true)
        await detail.toggleSuspended(detail.cards[0])
        await detail.load()
        #expect(detail.cards.first?.suspended == false)
    }

    /// A deck with no outcomes and three cards, each answered correctly in three sessions over nine days.
    private func learntDeck(_ harness: Harness) async throws -> Deck {
        let deck = harness.deck("Learnt")
        try await harness.store.save(deck)
        for _ in 0..<3 {
            let card = harness.mcCard(deckID: deck.id)
            try await harness.store.save(card)
            for daysAgo in [9.0, 5, 1] { try await review(harness, card, daysAgo: daysAgo) }
        }
        return deck
    }

    private func review(_ harness: Harness, _ card: Card, daysAgo: Double) async throws {
        let reviewedAt = harness.clock.now.addingTimeInterval(-daysAgo * 86_400)
        let event = ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: reviewedAt, mode: .session, outcome: .correct,
            rating: .good,
            responseTime: 5, selectedOptionID: nil)
        let state = MemoryState(
            stability: 60, difficulty: 5, lastReviewedAt: reviewedAt, dueAt: reviewedAt.addingTimeInterval(86_400))
        try await harness.store.record(event, state: state)
    }

    @Test("a deck that looks learnt is suggested for completion, unless it is already completed")
    func suggestsCompletion() async throws {
        let harness = Harness()
        let deck = try await learntDeck(harness)
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(detail.progress?.isLearnt == true)
        #expect(detail.isSuggestingCompletion)

        await detail.setStatus(.completed)
        await detail.load()
        #expect(!detail.isSuggestingCompletion)
    }

    @Test("'Not yet' hides the suggestion until the deck is reviewed again")
    func notYet() async throws {
        let harness = Harness()
        let deck = try await learntDeck(harness)
        let detail = model(harness, deck: deck)
        await detail.load()
        detail.dismissSuggestion()
        #expect(!detail.isSuggestingCompletion)
        await detail.load()
        #expect(!detail.isSuggestingCompletion)

        harness.clock.advance(seconds: 60)
        let card = try #require(try await harness.store.cards(deckID: deck.id).first)
        try await review(harness, card, daysAgo: 0)
        await detail.load()
        #expect(detail.isSuggestingCompletion)
    }

    @Test("a deck with unreviewed cards is not suggested")
    func notSuggestedEarly() async throws {
        let harness = Harness()
        let deck = harness.deck("New")
        try await harness.store.save(deck)
        for _ in 0..<3 { try await harness.store.save(harness.mcCard(deckID: deck.id)) }
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(!detail.isSuggestingCompletion)
    }

    @Test("a deck with an upcoming exam has an outlook, and one whose exam has passed asks what to do")
    func exams() async throws {
        let harness = Harness()
        var deck = harness.deck("Exam")
        deck.examDate = harness.clock.now.addingTimeInterval(10 * 86_400)
        try await harness.store.save(deck)
        let detail = model(harness, deck: deck)
        await detail.load()
        #expect(detail.examOutlook?.daysRemaining == 10)
        #expect(!detail.examHasPassed)

        harness.clock.advance(days: 20)
        await detail.load()
        #expect(detail.examOutlook == nil)
        #expect(detail.examHasPassed)

        await detail.setStatus(.completed)
        await detail.load()
        #expect(!detail.examHasPassed)
    }

    @Test("activity shows reviews done and the cards coming up")
    func activity() async throws {
        let harness = Harness()
        let deck = try await learntDeck(harness)
        let detail = model(harness, deck: deck)
        await detail.load()
        let activity = try #require(detail.activity)
        #expect(activity.hasHistory)
        #expect(activity.history.dropLast().last?.reviews == 3)
        #expect(activity.streak == 1)
    }
}
