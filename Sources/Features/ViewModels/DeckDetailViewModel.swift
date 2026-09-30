public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class DeckDetailViewModel: ViewModel {
    public struct OutcomeCoverage: Identifiable, Equatable, Sendable {
        public let outcome: LearningOutcome
        public let cardCount: Int
        public var id: UUID { outcome.id }
    }

    public private(set) var deck: Deck?
    public private(set) var cards: [Card] = []
    public private(set) var isMissing = false
    public var errorMessage: String?

    let changes: ChangeTracker
    private let deckID: UUID
    private let decks: any DeckRepository
    private let cardRepository: any CardRepository
    private let clock: any AppClock

    public init(
        deckID: UUID, decks: any DeckRepository, cards: any CardRepository, changes: ChangeTracker,
        clock: any AppClock
    ) {
        self.deckID = deckID
        self.decks = decks
        self.cardRepository = cards
        self.changes = changes
        self.clock = clock
    }

    /// How many cards evidence each learning outcome. Zero means the outcome is not yet covered.
    public var outcomeCoverage: [OutcomeCoverage] {
        (deck?.outcomes ?? []).map { outcome in
            OutcomeCoverage(outcome: outcome, cardCount: cards.count { $0.outcomeIDs.contains(outcome.id) })
        }
    }

    public func outcomeText(for id: UUID) -> String? {
        deck?.outcomes.first { $0.id == id }?.text
    }

    public func load() async {
        await attempt {
            let loaded = try await decks.deck(id: deckID)
            deck = loaded?.isDeleted == false ? loaded : nil
            isMissing = deck == nil
            cards = isMissing ? [] : try await cardRepository.cards(deckID: deckID)
        }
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
