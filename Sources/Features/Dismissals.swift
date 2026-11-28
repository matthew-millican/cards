public import Domain
public import Foundation
public import Scheduling

/// Remembers when the user said "Not yet" or "Dismiss" to a suggestion, so it stays away until something changes.
/// Kept on this device. `UserDefaults` is documented as thread-safe, which is why this is safe to share.
public struct Dismissals: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public static func learntKey(_ deckID: UUID) -> String { "learntSuggestion.dismissed.\(deckID)" }
    public static func cardKey(_ cardID: UUID) -> String { "cardHealth.dismissed.\(cardID)" }
    public static let welcomeKey = "welcome.dismissed"
    /// "Not Now" to making a multiple-choice card written.
    public static func writtenVersionKey(_ cardID: UUID) -> String { "writtenVersion.dismissed.\(cardID)" }

    public func dismissedAt(_ key: String) -> Date? {
        defaults.object(forKey: key) as? Date
    }

    public func dismiss(_ key: String, at date: Date) {
        defaults.set(date, forKey: key)
    }

    /// The problem cards the user has not dismissed since their latest review. `events` are the cards' reviews.
    public func unhandled(_ flagged: [CardHealth], events: [ReviewEvent]) -> [CardHealth] {
        var lastReview: [UUID: Date] = [:]
        for event in events {
            lastReview[event.cardID] = max(lastReview[event.cardID] ?? .distantPast, event.reviewedAt)
        }
        return flagged.filter { health in
            guard let dismissed = dismissedAt(Self.cardKey(health.id)) else { return true }
            return (lastReview[health.id] ?? .distantPast) > dismissed
        }
    }
}
