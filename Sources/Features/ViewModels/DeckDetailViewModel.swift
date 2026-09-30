public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class DeckDetailViewModel {
    public struct OutcomeCoverage: Identifiable, Equatable, Sendable {
        public let outcome: LearningOutcome
        public let cardCount: Int
        public var id: UUID { outcome.id }
    }

    public private(set) var deck: Deck?
    public private(set) var cards: [Card] = []
    public private(set) var isMissing = false
    public var errorMessage: String?

    public let deckID: UUID
    private let decks: any DeckRepository
    private let cardRepository: any CardRepository
    private let changes: ChangeTracker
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
        guard let deck else { return [] }
        return deck.outcomes.map { outcome in
            OutcomeCoverage(outcome: outcome, cardCount: cards.filter { $0.outcomeIDs.contains(outcome.id) }.count)
        }
    }

    public func outcomeText(for id: UUID) -> String? {
        deck?.outcomes.first { $0.id == id }?.text
    }

    public func load() async {
        do {
            guard let loaded = try await decks.deck(id: deckID), !loaded.isDeleted else {
                deck = nil
                cards = []
                isMissing = true
                return
            }
            deck = loaded
            cards = try await cardRepository.cards(deckID: deckID)
            isMissing = false
        } catch {
            errorMessage = DeckLibraryViewModel.message(for: error)
        }
    }

    public func setStatus(_ status: DeckStatus) async {
        guard let deck else { return }
        await perform { try await self.decks.save(deck.withStatus(status, at: self.clock.now)) }
    }

    public func deleteDeck() async {
        await perform { try await self.decks.softDelete(id: self.deckID, at: self.clock.now) }
    }

    public func deleteCard(_ card: Card) async {
        await perform { try await self.cardRepository.delete(id: card.id) }
    }

    public func toggleSuspended(_ card: Card) async {
        var updated = card
        updated.suspended.toggle()
        updated.updatedAt = clock.now
        await perform { try await self.cardRepository.save(updated) }
    }

    private func perform(_ work: () async throws -> Void) async {
        do {
            try await work()
            changes.didChange()
        } catch {
            errorMessage = DeckLibraryViewModel.message(for: error)
        }
    }
}
