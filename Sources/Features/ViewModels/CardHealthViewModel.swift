public import Domain
public import Foundation
public import Observation
public import Scheduling

/// One problem card: the evidence, and what the user can do about it.
@MainActor
@Observable
public final class CardHealthViewModel: ViewModel {
    public let health: CardHealth
    public let deck: Deck
    public var errorMessage: String?
    /// True once the card has been suspended or dismissed, so it no longer needs attention.
    public private(set) var isHandled = false

    let changes: ChangeTracker
    private let cards: any CardRepository
    private let clock: any AppClock
    private let dismissals: Dismissals

    public init(
        health: CardHealth, deck: Deck, environment: AppEnvironment, changes: ChangeTracker,
        dismissals: Dismissals = Dismissals()
    ) {
        self.health = health
        self.deck = deck
        self.changes = changes
        self.dismissals = dismissals
        cards = environment.cards
        clock = environment.clock
    }

    /// Takes the card out of studying until the user turns it back on.
    public func suspend() async {
        var card = health.card
        card.suspended = true
        card.updatedAt = clock.now
        isHandled = await mutate { try await cards.save(card) }
    }

    /// Hides the flag until the card is reviewed again.
    public func dismiss() {
        dismissals.dismiss(Dismissals.cardKey(health.id), at: clock.now)
        changes.didChange()
        isHandled = true
    }
}

/// The problem cards in every active deck, grouped by deck.
@MainActor
@Observable
public final class NeedsAttentionViewModel: ErrorReporting {
    public struct DeckGroup: Identifiable {
        public let deck: Deck
        public let cards: [CardHealth]
        public var id: UUID { deck.id }
    }

    public private(set) var groups: [DeckGroup] = []
    public var errorMessage: String?

    private let decks: any DeckRepository
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let dismissals: Dismissals
    private let thresholds: CardHealthThresholds

    public init(environment: AppEnvironment, dismissals: Dismissals = Dismissals()) {
        thresholds = environment.studySettings.cardHealth
        decks = environment.decks
        cards = environment.cards
        reviews = environment.reviews
        self.dismissals = dismissals
    }

    public func load() async {
        await attempt {
            var loaded: [DeckGroup] = []
            for deck in try await decks.decks() where deck.status == .active {
                let events = try await reviews.events(deckID: deck.id)
                let flagged = CardHealth.flagged(
                    cards: try await cards.cards(deckID: deck.id), events: events, thresholds: thresholds)
                let unhandled = dismissals.unhandled(flagged, events: events)
                if !unhandled.isEmpty { loaded.append(DeckGroup(deck: deck, cards: unhandled)) }
            }
            groups = loaded
        }
    }
}
