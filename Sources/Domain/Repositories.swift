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
    func card(id: UUID) async throws -> Card?
    /// Cards in a deck, oldest first.
    func cards(deckID: UUID) async throws -> [Card]
    /// Inserts or updates. Throws `AppError.validation` if the card is invalid.
    func save(_ card: Card) async throws
    /// Inserts or updates every card, or none of them: if any is invalid, nothing is saved.
    func saveAll(_ cards: [Card]) async throws
    func delete(id: UUID) async throws
}

public protocol ReviewRepository: Sendable {
    /// Appends the event and replaces the card's memory state, together or not at all.
    /// Throws `AppError.notFound` if the card does not exist.
    func record(_ event: ReviewEvent, state: MemoryState) async throws
    /// The memory state of every card that has been reviewed, by card id.
    func memoryStates() async throws -> [UUID: MemoryState]
    /// A deck's review history, oldest first.
    func events(deckID: UUID) async throws -> [ReviewEvent]
    /// Forgets a card's schedule, so it is studied as a new card again. Its review history is kept.
    /// Throws `AppError.notFound` if the card does not exist.
    func resetSchedule(cardID: UUID) async throws
    /// Adds previously recorded history, such as from a backup, without recomputing anything.
    func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws
}

public protocol CurriculumCheckRepository: Sendable {
    /// Every curriculum check, newest first.
    func curriculumChecks() async throws -> [CurriculumCheck]
    /// The guide with `id`; nil if there is none.
    func curriculumGuide(id: UUID) async throws -> CurriculumGuide?
    /// Saves a check, with its guide when it is new. `guide` is nil when the check's guide is already saved, as when a
    /// guide is checked again.
    func save(_ check: CurriculumCheck, guide: CurriculumGuide?) async throws
    /// Deletes a check, and its guide unless another check uses it.
    func deleteCurriculumCheck(id: UUID) async throws
}
