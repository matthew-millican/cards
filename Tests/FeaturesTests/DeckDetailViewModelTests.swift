import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("DeckDetailViewModel")
struct DeckDetailViewModelTests {
    private func model(_ harness: Harness, deck: Deck) -> DeckDetailViewModel {
        DeckDetailViewModel(
            deckID: deck.id, decks: harness.store, cards: harness.store, changes: harness.changes, clock: harness.clock)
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
        #expect(detail.outcomeCoverage.map(\.cardCount) == [2, 0])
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
}
