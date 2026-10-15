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

    /// Three decks in Recently Deleted, with a card each, and one deck still in use.
    private func threeDeleted(_ harness: Harness) async throws -> (deleted: [Deck], kept: Deck) {
        let kept = harness.deck("Kept")
        try await harness.store.save(kept)
        var deleted: [Deck] = []
        for title in ["One", "Two", "Three"] {
            let deck = harness.deck(title)
            try await harness.store.save(deck)
            try await harness.store.save(harness.mcCard(deckID: deck.id))
            try await harness.store.softDelete(id: deck.id, at: harness.clock.now)
            deleted.append(deck)
        }
        return (deleted, kept)
    }

    @Test("Delete All removes every deck here with its cards, and leaves other decks alone")
    func deleteAll() async throws {
        let harness = Harness()
        let (deleted, kept) = try await threeDeleted(harness)
        let recent = model(harness)
        await recent.load()

        await recent.deleteAll()
        #expect(recent.rows.isEmpty)
        for deck in deleted {
            #expect(try await harness.store.deck(id: deck.id) == nil)
            #expect(try await harness.store.cards(deckID: deck.id).isEmpty)
        }
        #expect(try await harness.store.decks().map(\.id) == [kept.id])
    }

    @Test("a deck that cannot be deleted is reported, the others are deleted, and the list shows what is left")
    func deleteAllWithAFailure() async throws {
        let harness = Harness()
        let (deleted, _) = try await threeDeleted(harness)
        let stuck = deleted[1]
        let recent = RecentlyDeletedViewModel(
            decks: PurgeFailing(store: harness.store, failingID: stuck.id), changes: harness.changes,
            clock: harness.clock)
        await recent.load()

        await recent.deleteAll()
        #expect(recent.rows.map(\.deck.id) == [stuck.id])
        #expect(recent.errorMessage != nil)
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

/// The store, except that one deck cannot be permanently deleted.
private struct PurgeFailing: DeckRepository {
    let store: InMemoryStore
    let failingID: UUID

    func decks() async throws -> [Deck] { try await store.decks() }
    func deletedDecks() async throws -> [Deck] { try await store.deletedDecks() }
    func deck(id: UUID) async throws -> Deck? { try await store.deck(id: id) }
    func save(_ deck: Deck) async throws { try await store.save(deck) }
    func softDelete(id: UUID, at date: Date) async throws { try await store.softDelete(id: id, at: date) }
    func restore(id: UUID, at date: Date) async throws { try await store.restore(id: id, at: date) }
    func purgeExpired(now: Date) async throws -> Int { try await store.purgeExpired(now: now) }
    func cardCounts() async throws -> [UUID: Int] { try await store.cardCounts() }

    func purge(id: UUID) async throws {
        if id == failingID { throw AppError.storage("locked") }
        try await store.purge(id: id)
    }
}
