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
    /// Whether the deck is on course for its exam. Nil without an upcoming exam date.
    public private(set) var examOutlook: ExamOutlook?
    /// The exam date has passed and the deck is still active, so it is time to complete it or set a new date.
    public private(set) var examHasPassed = false
    /// Cards that keep being answered badly and have not been dismissed, the worst first.
    public private(set) var needsAttention: [CardHealth] = []
    /// Study history and the reviews coming up.
    public private(set) var activity: DeckActivity?
    /// What a session of this deck would start with. Nil unless the deck is active, as only active decks are studied.
    public private(set) var ready: StudyQueue.Ready?
    /// True while the deck looks learnt, the user has not said "Not yet" since their last review, and it is active.
    public private(set) var isSuggestingCompletion = false
    /// Cards the AI suggested for the deck that have not been reviewed yet, if there are any.
    public private(set) var waitingSuggestions: SuggestionDraft?
    public var errorMessage: String?

    let changes: ChangeTracker
    private let deckID: UUID
    private let decks: any DeckRepository
    private let cardRepository: any CardRepository
    private let reviews: any ReviewRepository
    private let dismissals: Dismissals
    private let settings: StudySettings
    private let drafts: SuggestionDrafts
    private let clock: any AppClock

    public init(deckID: UUID, environment: AppEnvironment, changes: ChangeTracker) {
        self.deckID = deckID
        decks = environment.decks
        cardRepository = environment.cards
        reviews = environment.reviews
        dismissals = environment.dismissals
        settings = environment.studySettings
        drafts = environment.drafts
        clock = environment.clock
        self.changes = changes
    }

    /// The fewest cards an outcome should have before it counts as covered.
    public var cardsPerOutcome: Int { settings.learnt.cardsPerOutcome }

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
            waitingSuggestions = try drafts.draft(for: deckID).flatMap { $0.suggestions.isEmpty ? nil : $0 }
        }
    }

    /// The user is not ready to call the deck learnt. It is suggested again after their next review.
    public func dismissSuggestion() {
        dismissals.dismiss(Dismissals.learntKey(deckID), at: clock.now)
        isSuggestingCompletion = false
    }

    private func updateProgress(for deck: Deck) async throws {
        let events = try await reviews.events(deckID: deckID)
        let states = try await reviews.memoryStates()
        progress = DeckProgress.evaluate(
            deck: deck, cards: cards, states: states, events: events, now: clock.now, thresholds: settings.learnt)
        needsAttention = dismissals.unhandled(
            CardHealth.flagged(cards: cards, events: events, thresholds: settings.cardHealth), events: events)
        examOutlook = ExamOutlook.evaluate(deck: deck, cards: cards, states: states, now: clock.now)
        examHasPassed = deck.status == .active && (deck.daysUntilExam(now: clock.now) ?? 0) < 0
        activity = DeckActivity.evaluate(cards: cards, states: states, events: events, now: clock.now)
        let newCardLimit = StudyQueue.newCardLimit(
            settings.newCardLimit, decks: [deck], cards: cards, states: states, at: clock.now)
        ready =
            deck.status == .active
            ? StudyQueue.ready(cards: cards, states: states, at: clock.now, newCardLimit: newCardLimit) : nil
        let dismissedAt = dismissals.dismissedAt(Dismissals.learntKey(deckID))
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
