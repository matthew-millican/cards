public import Domain
public import Foundation

/// The limits that decide whether a deck looks learnt (guideline §4.3).
public struct LearntThresholds: Equatable, Sendable, Codable {
    public var cardsPerOutcome = 3
    /// The least chance of recalling a card now, averaged over each outcome's cards.
    public var retrievability = 0.9
    /// A card is durable once it is stable for this many days, and this share of the deck must be durable.
    public var durableStabilityDays = 21.0
    public var durableShare = 0.8
    /// Every card needs this many session reviews, on this many different days, with no lapse in its last few.
    public var sessionReviews = 3
    public var reviewDays = 2
    public var recentReviewsWithoutLapse = 2

    public init() {}
}

/// How well one learning outcome is known.
public struct OutcomeProgress: Identifiable, Equatable, Sendable {
    public let outcome: LearningOutcome
    public let cardCount: Int
    /// The average chance of recalling the outcome's cards now, from 0 to 1. A card never reviewed, or whose latest
    /// review was wrong, counts as 0. Nil when the outcome has no cards.
    public let recall: Double?
    public var id: UUID { outcome.id }
}

/// How far along a deck is, and whether it looks learnt. Suspended cards are ignored throughout.
public struct DeckProgress: Equatable, Sendable {
    public let outcomes: [OutcomeProgress]
    /// Every outcome has enough cards.
    public let hasEnoughCards: Bool
    /// Every outcome is, on average, still remembered.
    public let isRemembered: Bool
    /// Enough of the deck has survived long gaps between reviews.
    public let isDurable: Bool
    /// Every card has been reviewed enough, over enough days, and recently without a lapse.
    public let hasEvidence: Bool

    public var isLearnt: Bool { hasEnoughCards && isRemembered && isDurable && hasEvidence }

    /// `events` are the deck's reviews, oldest first. A deck with no outcomes is judged as a whole.
    public static func evaluate(
        deck: Deck, cards: [Card], states: [UUID: MemoryState], events: [ReviewEvent], now: Date,
        thresholds: LearntThresholds = LearntThresholds(), fsrs: FSRS = FSRS(), calendar: Calendar = .current
    ) -> DeckProgress {
        let active = cards.filter { !$0.suspended }
        let linked = deck.outcomes.map { outcome in (outcome, active.filter { $0.outcomeIDs.contains(outcome.id) }) }
        let groups = deck.outcomes.isEmpty ? [active] : linked.map(\.1)

        // A card whose latest review, in any mode, was wrong or "I don't know" is not remembered, however recently
        // it was seen: the scheduler's estimate falls away from the moment of review, whatever the answer was.
        let latestReview = Dictionary(events.map { ($0.cardID, $0) }) { _, later in later }
        func recall(of card: Card) -> Double {
            guard let state = states[card.id], latestReview[card.id]?.outcome ?? .correct == .correct else { return 0 }
            return fsrs.retrievability(of: state, at: now)
        }
        func averageRecall(_ cards: [Card]) -> Double? {
            cards.isEmpty ? nil : cards.map(recall(of:)).reduce(0, +) / Double(cards.count)
        }

        let sessionReviews = Dictionary(grouping: events.filter { $0.mode == .session }, by: \.cardID)
        func hasEvidence(_ card: Card) -> Bool {
            let reviews = sessionReviews[card.id] ?? []
            let days = Set(reviews.map { calendar.startOfDay(for: $0.reviewedAt) })
            return reviews.count >= thresholds.sessionReviews && days.count >= thresholds.reviewDays
                && reviews.suffix(thresholds.recentReviewsWithoutLapse).allSatisfy { $0.rating != .again }
        }

        let durable = active.count { card in (states[card.id]?.stability ?? 0) >= thresholds.durableStabilityDays }
        return DeckProgress(
            outcomes: linked.map { OutcomeProgress(outcome: $0, cardCount: $1.count, recall: averageRecall($1)) },
            hasEnoughCards: groups.allSatisfy { $0.count >= thresholds.cardsPerOutcome },
            isRemembered: groups.allSatisfy { (averageRecall($0) ?? 0) >= thresholds.retrievability },
            isDurable: !active.isEmpty && Double(durable) / Double(active.count) >= thresholds.durableShare,
            hasEvidence: !active.isEmpty && active.allSatisfy(hasEvidence))
    }
}
