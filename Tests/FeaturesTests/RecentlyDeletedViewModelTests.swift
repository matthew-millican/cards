import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("RecentlyDeletedViewModel")
struct RecentlyDeletedViewModelTests {
    private func model(_ harness: Harness) -> RecentlyDeletedViewModel {
        RecentlyDeletedViewModel(decks: harness.store, changes: harness.changes, clock: harness.clock)
    }

    @Test("lists deleted decks with days remaining")
    func lists() async throws {
        let harness = Harness()
        let deck = harness.deck("Gone")
        try await harness.store.save(deck)
        try await harness.store.softDelete(id: deck.id, at: harness.clock.now)
        harness.clock.advance(days: 10)
        let recent = model(harness)
        await recent.load()
        #expect(recent.rows.map(\.daysRemaining) == [20])
    }

    @Test("restoring brings the deck back with its cards")
    func restore() async throws {
        let harness = Harness()
        let deck = harness.deck("Back")
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id))
        try await harness.store.softDelete(id: deck.id, at: harness.clock.now)
        let recent = model(harness)
        await recent.load()
        await recent.restore(try #require(recent.rows.first).deck)
        #expect(recent.rows.isEmpty)
        #expect(try await harness.store.decks().map(\.id) == [deck.id])
        #expect(try await harness.store.cards(deckID: deck.id).count == 1)
    }

    @Test("deleting permanently removes the deck and its cards")
    func permanent() async throws {
        let harness = Harness()
        let deck = harness.deck("Bye")
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id))
        try await harness.store.softDelete(id: deck.id, at: harness.clock.now)
        let recent = model(harness)
        await recent.load()
        await recent.deletePermanently(try #require(recent.rows.first).deck)
        #expect(recent.rows.isEmpty)
        #expect(try await harness.store.deck(id: deck.id) == nil)
        #expect(try await harness.store.cards(deckID: deck.id).isEmpty)
    }

    @Test("decks past the retention period disappear on load")
    func expires() async throws {
        let harness = Harness()
        let deck = harness.deck("Old")
        try await harness.store.save(deck)
        try await harness.store.softDelete(id: deck.id, at: harness.clock.now)
        harness.clock.advance(days: 31)
        let recent = model(harness)
        await recent.load()
        #expect(recent.rows.isEmpty)
    }
}
