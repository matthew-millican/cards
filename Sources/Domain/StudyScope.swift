public import Foundation

/// Which decks cards are taken from when studying.
public enum StudyScope: Hashable, Sendable, Codable {
    case allDecks
    case deck(UUID)
    case tag(String)

    public func includes(_ deck: Deck) -> Bool {
        switch self {
        case .allDecks: true
        case .deck(let id): deck.id == id
        case .tag(let tag): deck.tags.contains(tag)
        }
    }
}
