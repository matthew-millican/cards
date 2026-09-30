import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("DeckLibraryViewModel")
struct DeckLibraryViewModelTests {
    @Test("loads decks with their card counts")
    func loads() async {
        let harness = Harness()
        let deck = harness.deck("Stats")
        let store = InMemoryStore(
            decks: [deck], cards: [harness.mcCard(deckID: deck.id), harness.mcCard(deckID: deck.id)])
        let model = DeckLibraryViewModel(decks: store, changes: harness.changes, clock: harness.clock)
        await model.load()
        #expect(model.rows.map(\.cardCount) == [2])
        #expect(model.hasLoaded)
    }

    @Test("status filter shows only matching decks and counts per status")
    func statusFilter() async {
        let harness = Harness()
        let active = harness.deck("A")
        let done = harness.deck("B", status: .completed)
        let archived = harness.deck("C", status: .archived)
        let model = DeckLibraryViewModel(
            decks: InMemoryStore(decks: [active, done, archived]), changes: harness.changes, clock: harness.clock)
        await model.load()
        #expect(model.visibleRows.map(\.deck.title) == ["A"])
        model.statusFilter = .completed
        #expect(model.visibleRows.map(\.deck.title) == ["B"])
        model.statusFilter = .archived
        #expect(model.visibleRows.map(\.deck.title) == ["C"])
        #expect(model.count(for: .active) == 1)
    }

    @Test("search matches title, tags and outcomes, ignoring case and accents")
    func search() async {
        let harness = Harness()
        let algebra = harness.deck("Linear Algebra", tags: ["maths"], outcomes: ["Compute an eigenvalue"])
        let history = harness.deck("Histoire", tags: ["humanities"])
        let model = DeckLibraryViewModel(
            decks: InMemoryStore(decks: [algebra, history]), changes: harness.changes, clock: harness.clock)
        await model.load()

        model.searchText = "LINEAR"
        #expect(model.visibleRows.map(\.deck.title) == ["Linear Algebra"])
        model.searchText = "maths"
        #expect(model.visibleRows.map(\.deck.title) == ["Linear Algebra"])
        model.searchText = "eigenvalue"
        #expect(model.visibleRows.map(\.deck.title) == ["Linear Algebra"])
        model.searchText = "histoire"
        #expect(model.visibleRows.map(\.deck.title) == ["Histoire"])
        model.searchText = "nothing matches"
        #expect(model.visibleRows.isEmpty)
    }

    @Test("tag filter narrows results and available tags follow the status filter")
    func tagFilter() async {
        let harness = Harness()
        let first = harness.deck("One", tags: ["maths", "year1"])
        let second = harness.deck("Two", tags: ["stats"])
        let done = harness.deck("Done", tags: ["old"], status: .completed)
        let model = DeckLibraryViewModel(
            decks: InMemoryStore(decks: [first, second, done]), changes: harness.changes, clock: harness.clock)
        await model.load()
        #expect(model.availableTags == ["maths", "stats", "year1"])
        model.selectedTag = "stats"
        #expect(model.visibleRows.map(\.deck.title) == ["Two"])
    }

    @Test("a selected tag that no longer exists is cleared on reload")
    func staleTagCleared() async {
        let harness = Harness()
        let deck = harness.deck("One", tags: ["maths"])
        let model = DeckLibraryViewModel(
            decks: InMemoryStore(decks: [deck]), changes: harness.changes, clock: harness.clock)
        await model.load()
        model.selectedTag = "gone"
        await model.load()
        #expect(model.selectedTag == nil)
    }

    @Test("deleting moves a deck to Recently Deleted and bumps the change tracker")
    func delete() async {
        let harness = Harness()
        let deck = harness.deck("Gone")
        let store = InMemoryStore(decks: [deck])
        let model = DeckLibraryViewModel(decks: store, changes: harness.changes, clock: harness.clock)
        await model.load()
        let before = harness.changes.revision
        await model.delete(deck)
        await model.load()
        #expect(model.rows.isEmpty)
        #expect(model.deletedCount == 1)
        #expect(harness.changes.revision == before + 1)
    }

    @Test("completing and reopening update status and completion date")
    func statusChange() async throws {
        let harness = Harness()
        let deck = harness.deck("Deck")
        let store = InMemoryStore(decks: [deck])
        let model = DeckLibraryViewModel(decks: store, changes: harness.changes, clock: harness.clock)
        await model.setStatus(.completed, for: deck)
        let done = try #require(try await store.deck(id: deck.id))
        #expect(done.status == .completed)
        #expect(done.completedAt == harness.clock.now)
        await model.setStatus(.active, for: done)
        #expect(try await store.deck(id: deck.id)?.completedAt == nil)
    }

    @Test("expired deleted decks are purged when the library loads")
    func purgesExpired() async throws {
        let harness = Harness()
        let deck = harness.deck("Old")
        let store = InMemoryStore(decks: [deck])
        try await store.softDelete(id: deck.id, at: harness.clock.now)
        harness.clock.advance(days: 31)
        let model = DeckLibraryViewModel(decks: store, changes: harness.changes, clock: harness.clock)
        await model.load()
        #expect(model.deletedCount == 0)
        #expect(try await store.deck(id: deck.id) == nil)
    }

    @Test("a storage failure surfaces a message instead of crashing")
    func failure() async {
        let harness = Harness()
        let model = DeckLibraryViewModel(decks: FailingDeckRepository(), changes: harness.changes, clock: harness.clock)
        await model.load()
        #expect(model.errorMessage == AppError.storage("x").userMessage)
        #expect(!model.hasLoaded)
    }
}
