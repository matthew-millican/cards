public import Foundation

public enum ReviewOutcome: String, Sendable, Codable {
    case correct
    case incorrect
    /// The user chose "I don't know". Scored like a wrong answer but kept apart for card-health insight.
    case dontKnow

    /// Correct answers faster than this earn *easy*, and slower than `slowAnswer` earn *hard* (multiple choice).
    public static let fastAnswer: TimeInterval = 4
    public static let slowAnswer: TimeInterval = 20

    /// The rating a multiple-choice answer earns. Wrong answers and "I don't know" are both *again*. Ambient answers
    /// are lighter evidence, so they never earn more than *good*.
    public func rating(responseTime: TimeInterval, mode: ReviewMode = .session) -> Rating {
        switch self {
        case .incorrect, .dontKnow: .again
        case .correct:
            if responseTime >= Self.slowAnswer {
                .hard
            } else if responseTime <= Self.fastAnswer && mode == .session {
                .easy
            } else {
                .good
            }
        }
    }
}

public enum ReviewMode: String, Sendable, Codable {
    case session
    case ambient
}

/// One answer to one card. Events are never edited: they are the history that card state is built from.
public struct ReviewEvent: Identifiable, Equatable, Sendable, Codable {
    public var id: UUID
    public var cardID: UUID
    public var deckID: UUID
    public var reviewedAt: Date
    public var mode: ReviewMode
    public var outcome: ReviewOutcome
    public var rating: Rating
    /// Seconds from the card appearing to the answer.
    public var responseTime: TimeInterval
    /// The option chosen; nil when the user chose "I don't know" or the card is free text.
    public var selectedOptionID: UUID?
    /// The written answer and its grade; nil for multiple choice and for "I don't know".
    public var freeText: FreeTextAnswer?

    public init(
        id: UUID = UUID(), cardID: UUID, deckID: UUID, reviewedAt: Date, mode: ReviewMode, outcome: ReviewOutcome,
        rating: Rating, responseTime: TimeInterval, selectedOptionID: UUID?, freeText: FreeTextAnswer? = nil
    ) {
        self.id = id
        self.cardID = cardID
        self.deckID = deckID
        self.reviewedAt = reviewedAt
        self.mode = mode
        self.outcome = outcome
        self.rating = rating
        self.responseTime = responseTime
        self.selectedOptionID = selectedOptionID
        self.freeText = freeText
    }
}
