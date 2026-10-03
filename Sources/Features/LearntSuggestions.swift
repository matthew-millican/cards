public import Foundation

/// Remembers when the user answered "Not yet" to a deck being suggested as learnt. Kept on this device.
public struct LearntSuggestions {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func dismissedAt(_ deckID: UUID) -> Date? {
        defaults.object(forKey: key(deckID)) as? Date
    }

    public func dismiss(_ deckID: UUID, at date: Date) {
        defaults.set(date, forKey: key(deckID))
    }

    private func key(_ deckID: UUID) -> String { "learntSuggestion.dismissed.\(deckID)" }
}
