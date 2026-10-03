public import Domain
public import Foundation
public import Observation
public import Scheduling

@MainActor
@Observable
public final class DeckDetailViewModel: ViewModel {
    public private(set) var deck: Deck?
    public private(set) var cards: [Card] = []
    public private(set) var isMissing = false
    /// How well each outcome is known, and whether the deck looks learnt.
    public private(set) var progress: DeckProgress?
    /// True while the deck looks learnt, the user has not said "Not yet" since their last review, and it is active.
    public private(set) var isSuggestingCompletion = false
    public var errorMessage: String?

    let changes: ChangeTracker
    private let deckID: UUID
    private let decks: any DeckRepository
    private let cardRepository: any CardRepository
    private let reviews: any ReviewRepository
    private let suggestions: LearntSuggestions
    private let clock: any AppClock
    private var lastReviewedAt: Date?

    public init(
        deckID: UUID, decks: any DeckRepository, cards: any CardRepository, reviews: any ReviewRepository,
        changes: ChangeTracker, clock: any AppClock, suggestions: LearntSuggestions = LearntSuggestions()
    ) {
        self.deckID = deckID
        self.decks = decks
        self.cardRepository = cards
        self.reviews = reviews
        self.suggestions = suggestions
        self.changes = changes
        self.clock = clock
    }

    /// The fewest cards an outcome should have before it counts as covered.
    public let cardsPerOutcome = LearntThresholds().cardsPerOutcome

    public func outcomeText(for id: UUID) -> String? {
        deck?.outcomes.first { $0.id == id }?.text
    }

    public func load() async {
        await attempt {
            let loaded = try await decks.deck(id: deckID)
            deck = loaded?.isDeleted == false ? loaded : nil
            isMissing = deck == nil
            cards = isMissing ? [] : try await cardRepository.cards(deckID: deckID)
            if let deck { try await updateProgress(for: deck) }
        }
    }

    /// The user is not ready to call the deck learnt. It is suggested again after their next review.
    public func dismissSuggestion() {
        suggestions.dismiss(deckID, at: clock.now)
        isSuggestingCompletion = false
    }

    private func updateProgress(for deck: Deck) async throws {
        let events = try await reviews.events(deckID: deckID)
        progress = DeckProgress.evaluate(
            deck: deck, cards: cards, states: try await reviews.memoryStates(), events: events, now: clock.now)
        let dismissedAt = suggestions.dismissedAt(deckID)
        let reviewedSince = dismissedAt.map { dismissed in events.contains { $0.reviewedAt > dismissed } } ?? true
        isSuggestingCompletion = deck.status == .active && progress?.isLearnt == true && reviewedSince
    }

    public func setStatus(_ status: DeckStatus) async {
        guard let deck else { return }
        await mutate { try await decks.save(deck.withStatus(status, at: clock.now)) }
    }

    public func deleteDeck() async {
        await mutate { try await decks.softDelete(id: deckID, at: clock.now) }
    }

    public func deleteCard(_ card: Card) async {
        await mutate { try await cardRepository.delete(id: card.id) }
    }

    public func toggleSuspended(_ card: Card) async {
        var updated = card
        updated.suspended.toggle()
        updated.updatedAt = clock.now
        await mutate { try await cardRepository.save(updated) }
    }
}
