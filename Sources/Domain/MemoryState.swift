public import Foundation

/// How well a card was answered; drives how soon it is shown again.
public enum Rating: Int, Sendable, Codable, CaseIterable {
    case again = 1
    case hard
    case good
    case easy
}

extension Rating: Comparable {
    public static func < (lhs: Rating, rhs: Rating) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What the scheduler remembers about a card after its latest review.
public struct MemoryState: Equatable, Sendable, Codable {
    /// Days until the chance of recalling the card falls to 90%.
    public var stability: Double
    /// How hard the card is for this learner, from 1 (easy) to 10 (hard).
    public var difficulty: Double
    public var lastReviewedAt: Date
    public var dueAt: Date

    /// False for a state no real review could have produced, such as one from a damaged backup.
    public var isValid: Bool {
        stability.isFinite && stability > 0 && difficulty.isFinite && (1...10).contains(difficulty)
    }

    public init(stability: Double, difficulty: Double, lastReviewedAt: Date, dueAt: Date) {
        self.stability = stability
        self.difficulty = difficulty
        self.lastReviewedAt = lastReviewedAt
        self.dueAt = dueAt
    }
}
