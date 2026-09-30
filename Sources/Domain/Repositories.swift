public import Foundation

/// Storage for decks. Implementations must be safe to call from any task.
public protocol DeckRepository: Sendable {
    /// Decks that are not in Recently Deleted, newest first.
    func decks() async throws -> [Deck]
    /// Decks in Recently Deleted, most recently deleted first.
    func deletedDecks() async throws -> [Deck]
    func deck(id: UUID) async throws -> Deck?
    /// Inserts or updates. Throws `AppError.validation` if the deck is invalid.
    func save(_ deck: Deck) async throws
    /// Moves a deck to Recently Deleted. Its cards are kept until purged.
    func softDelete(id: UUID, at date: Date) async throws
    func restore(id: UUID, at date: Date) async throws
    /// Permanently deletes one deck and its cards.
    func purge(id: UUID) async throws
    /// Permanently deletes decks deleted more than `Deck.retentionPeriod` before `now`. Returns the count.
    @discardableResult
    func purgeExpired(now: Date) async throws -> Int
    /// Number of cards per deck id (decks with no cards are absent).
    func cardCounts() async throws -> [UUID: Int]
}

public protocol CardRepository: Sendable {
    /// Cards in a deck, oldest first.
    func cards(deckID: UUID) async throws -> [Card]
    /// Inserts or updates. Throws `AppError.validation` if the card is invalid.
    func save(_ card: Card) async throws
    func delete(id: UUID) async throws
}
