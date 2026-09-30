public import Foundation

/// A dictionary-backed implementation of both repositories with the same rules as the real store.
/// For SwiftUI previews and unit tests; nothing is persisted.
public actor InMemoryStore: DeckRepository, CardRepository {
    private var deckStore: [UUID: Deck] = [:]
    private var cardStore: [UUID: Card] = [:]

    public init(decks: [Deck] = [], cards: [Card] = []) {
        for deck in decks { deckStore[deck.id] = deck }
        for card in cards { cardStore[card.id] = card }
    }

    // MARK: DeckRepository

    public func decks() async throws -> [Deck] {
        deckStore.values.filter { !$0.isDeleted }.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func deletedDecks() async throws -> [Deck] {
        deckStore.values.filter(\.isDeleted).sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    public func deck(id: UUID) async throws -> Deck? { deckStore[id] }

    public func save(_ deck: Deck) async throws {
        if let issue = deck.validationIssues().first { throw AppError.validation(issue.message) }
        let clean = deck.cleaned()
        deckStore[clean.id] = clean
        let valid = Set(clean.outcomes.map(\.id))
        for var card in cardStore.values where card.deckID == clean.id {
            let kept = card.outcomeIDs.filter(valid.contains)
            if kept.count != card.outcomeIDs.count {
                card.outcomeIDs = kept
                cardStore[card.id] = card
            }
        }
    }

    public func softDelete(id: UUID, at date: Date) async throws {
        guard var deck = deckStore[id] else { throw AppError.notFound }
        deck.deletedAt = date
        deck.updatedAt = date
        deckStore[id] = deck
    }

    public func restore(id: UUID, at date: Date) async throws {
        guard var deck = deckStore[id] else { throw AppError.notFound }
        deck.deletedAt = nil
        deck.updatedAt = date
        deckStore[id] = deck
    }

    public func purge(id: UUID) async throws {
        guard deckStore[id] != nil else { throw AppError.notFound }
        deckStore[id] = nil
        for card in cardStore.values where card.deckID == id { cardStore[card.id] = nil }
    }

    @discardableResult
    public func purgeExpired(now: Date) async throws -> Int {
        let cutoff = now.addingTimeInterval(-Deck.retentionPeriod)
        let expired = deckStore.values.filter { ($0.deletedAt ?? .distantFuture) <= cutoff }
        for deck in expired { try await purge(id: deck.id) }
        return expired.count
    }

    public func cardCounts() async throws -> [UUID: Int] {
        cardStore.values.reduce(into: [:]) { $0[$1.deckID, default: 0] += 1 }
    }

    // MARK: CardRepository

    public func cards(deckID: UUID) async throws -> [Card] {
        cardStore.values.filter { $0.deckID == deckID }.sorted { $0.createdAt < $1.createdAt }
    }

    public func save(_ card: Card) async throws {
        if let issue = card.validationIssues().first { throw AppError.validation(issue.message) }
        guard let deck = deckStore[card.deckID] else { throw AppError.notFound }
        var clean = card.cleaned()
        let valid = Set(deck.outcomes.map(\.id))
        clean.outcomeIDs = clean.outcomeIDs.filter(valid.contains)
        cardStore[clean.id] = clean
    }

    public func delete(id: UUID) async throws {
        guard cardStore[id] != nil else { throw AppError.notFound }
        cardStore[id] = nil
    }
}
