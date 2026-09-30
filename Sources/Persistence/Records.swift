import Domain
import Foundation
import SwiftData

/// Schema v1. Records are an implementation detail; callers only see Domain types.
/// Decks and cards are linked by `deckID` (not a SwiftData relationship) to keep migrations simple;
/// the store enforces the cascade.
@Model
final class DeckRecord {
    @Attribute(.unique) var id: UUID
    var title = ""
    var tags: [String] = []
    /// JSON-encoded `[LearningOutcome]`; outcomes are always read and written with their deck.
    var outcomesData = Data()
    var statusRaw = DeckStatus.active.rawValue
    var examDate: Date?
    var createdAt = Date.distantPast
    var updatedAt = Date.distantPast
    var completedAt: Date?
    var deletedAt: Date?

    init(id: UUID) { self.id = id }

    func deck() throws -> Deck {
        Deck(
            id: id, title: title, tags: tags,
            outcomes: try JSON.decoder.decode([LearningOutcome].self, from: outcomesData),
            status: DeckStatus(rawValue: statusRaw) ?? .active, examDate: examDate,
            createdAt: createdAt, updatedAt: updatedAt, completedAt: completedAt, deletedAt: deletedAt)
    }

    func update(from deck: Deck) throws {
        title = deck.title
        tags = deck.tags
        outcomesData = try JSON.encoder.encode(deck.outcomes)
        statusRaw = deck.status.rawValue
        examDate = deck.examDate
        createdAt = deck.createdAt
        updatedAt = deck.updatedAt
        completedAt = deck.completedAt
        deletedAt = deck.deletedAt
    }
}

@Model
final class CardRecord {
    @Attribute(.unique) var id: UUID
    var deckID = UUID()
    /// Written but never read: kept because removing columns needs a V2 migration.
    var kindRaw = ""
    var prompt = ""
    /// JSON-encoded `CardContent`.
    var contentData = Data()
    var explanation: String?
    var outcomeIDs: [UUID] = []
    var suspended = false
    var createdAt = Date.distantPast
    var updatedAt = Date.distantPast

    init(id: UUID) { self.id = id }

    func card() throws -> Card {
        Card(
            id: id, deckID: deckID, content: try JSON.decoder.decode(CardContent.self, from: contentData),
            explanation: explanation, outcomeIDs: outcomeIDs, suspended: suspended,
            createdAt: createdAt, updatedAt: updatedAt)
    }

    func update(from card: Card) throws {
        deckID = card.deckID
        kindRaw = card.content.kind.rawValue
        prompt = card.content.prompt
        contentData = try JSON.encoder.encode(card.content)
        explanation = card.explanation
        outcomeIDs = card.outcomeIDs
        suspended = card.suspended
        createdAt = card.createdAt
        updatedAt = card.updatedAt
    }
}

private enum JSON {
    static let encoder = JSONEncoder()
    static let decoder = JSONDecoder()
}
