import Domain
import Foundation

enum Mapping {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func deck(_ record: DeckRecord) throws -> Deck {
        Deck(
            id: record.id,
            title: record.title,
            tags: record.tags,
            outcomes: try decoder.decode([LearningOutcome].self, from: record.outcomesData),
            status: DeckStatus(rawValue: record.statusRaw) ?? .active,
            examDate: record.examDate,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            completedAt: record.completedAt,
            deletedAt: record.deletedAt)
    }

    static func apply(_ deck: Deck, to record: DeckRecord) throws {
        record.title = deck.title
        record.tags = deck.tags
        record.outcomesData = try encoder.encode(deck.outcomes)
        record.statusRaw = deck.status.rawValue
        record.examDate = deck.examDate
        record.createdAt = deck.createdAt
        record.updatedAt = deck.updatedAt
        record.completedAt = deck.completedAt
        record.deletedAt = deck.deletedAt
    }

    static func newRecord(_ deck: Deck) throws -> DeckRecord {
        DeckRecord(
            id: deck.id, title: deck.title, tags: deck.tags,
            outcomesData: try encoder.encode(deck.outcomes), statusRaw: deck.status.rawValue,
            examDate: deck.examDate, createdAt: deck.createdAt, updatedAt: deck.updatedAt,
            completedAt: deck.completedAt, deletedAt: deck.deletedAt)
    }

    static func card(_ record: CardRecord) throws -> Card {
        Card(
            id: record.id,
            deckID: record.deckID,
            content: try decoder.decode(CardContent.self, from: record.contentData),
            explanation: record.explanation,
            outcomeIDs: record.outcomeIDs,
            suspended: record.suspended,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt)
    }

    static func apply(_ card: Card, to record: CardRecord) throws {
        record.deckID = card.deckID
        record.kindRaw = card.content.kind.rawValue
        record.prompt = card.content.prompt
        record.contentData = try encoder.encode(card.content)
        record.explanation = card.explanation
        record.outcomeIDs = card.outcomeIDs
        record.suspended = card.suspended
        record.createdAt = card.createdAt
        record.updatedAt = card.updatedAt
    }

    static func newRecord(_ card: Card) throws -> CardRecord {
        CardRecord(
            id: card.id, deckID: card.deckID, kindRaw: card.content.kind.rawValue,
            prompt: card.content.prompt, contentData: try encoder.encode(card.content),
            explanation: card.explanation, outcomeIDs: card.outcomeIDs, suspended: card.suspended,
            createdAt: card.createdAt, updatedAt: card.updatedAt)
    }
}
