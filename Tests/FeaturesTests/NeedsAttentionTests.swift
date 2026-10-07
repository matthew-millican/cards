import Domain
import Foundation
import Scheduling
import Testing

@testable import Features

@MainActor
@Suite("Needs attention")
struct NeedsAttentionTests {
    private let harness = Harness()
    private let dismissals = Dismissals(defaults: Harness.freshDefaults())

    private func detail(_ deck: Deck) -> DeckDetailViewModel {
        DeckDetailViewModel(
            deckID: deck.id, decks: harness.store, cards: harness.store, reviews: harness.store,
            changes: harness.changes, clock: harness.clock, dismissals: dismissals, settings: harness.studySettings)
    }

    /// The deck's first problem card, as the deck screen lists it.
    private func problem(in deck: Deck) async throws -> CardHealth {
        let model = detail(deck)
        await model.load()
        return try #require(model.needsAttention.first)
    }

    private func cardModel(_ health: CardHealth, in deck: Deck) -> CardHealthViewModel {
        CardHealthViewModel(
            health: health, deck: deck, environment: harness.environment(), changes: harness.changes,
            dismissals: dismissals)
    }

    @Test("a deck lists its problem cards, and a healthy deck lists none")
    func deckList() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        #expect(try await problem(in: deck).id == card.id)

        let healthy = harness.deck("Fine")
        try await harness.store.save(healthy)
        let fine = detail(healthy)
        await fine.load()
        #expect(fine.needsAttention.isEmpty)
    }

    @Test("dismissing a card hides it until it is answered badly again")
    func dismiss() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let model = cardModel(try await problem(in: deck), in: deck)
        model.dismiss()
        #expect(model.isHandled)

        let list = detail(deck)
        await list.load()
        #expect(list.needsAttention.isEmpty)

        harness.clock.advance(seconds: 60)
        try await harness.recordReview(card, .incorrect, daysAgo: 0)
        await list.load()
        #expect(list.needsAttention.map(\.id) == [card.id])
    }

    @Test("suspending a card takes it out of studying and off the list")
    func suspend() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let model = cardModel(try await problem(in: deck), in: deck)
        await model.suspend()
        #expect(model.isHandled)
        #expect(try await harness.store.card(id: card.id)?.suspended == true)

        let list = detail(deck)
        await list.load()
        #expect(list.needsAttention.isEmpty)
    }

    @Test("the overview groups problem cards by deck and leaves out decks that are not active")
    func overview() async throws {
        let (first, firstCard) = try await harness.deckWithProblemCard("First")
        _ = try await harness.deckWithProblemCard("Second")
        let (done, _) = try await harness.deckWithProblemCard("Done")
        try await harness.store.save(done.withStatus(.completed, at: harness.clock.now))

        let overview = NeedsAttentionViewModel(environment: harness.environment(), dismissals: dismissals)
        await overview.load()
        #expect(Set(overview.groups.map(\.deck.title)) == ["First", "Second"])
        #expect(overview.groups.first { $0.deck.id == first.id }?.cards.map(\.id) == [firstCard.id])
    }
}
