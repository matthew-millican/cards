import Domain
import Foundation
import SwiftData

/// Schema v1. Records are an implementation detail; callers only see Domain types.
/// Decks and cards are linked by `deckID` (not a SwiftData relationship) to keep migrations simple;
/// the store enforces the cascade.
@Model
final class DeckRecord {
    @Attribute(.unique) var id: UUID
    var title: String
    var tags: [String]
    /// JSON-encoded `[LearningOutcome]`; outcomes are always read and written with their deck.
    var outcomesData: Data
    var statusRaw: String
    var examDate: Date?
    var createdAt: Date
    var updatedAt: Date
    var completedAt: Date?
    var deletedAt: Date?

    init(
        id: UUID, title: String, tags: [String], outcomesData: Data, statusRaw: String,
        examDate: Date?, createdAt: Date, updatedAt: Date, completedAt: Date?, deletedAt: Date?
    ) {
        self.id = id
        self.title = title
        self.tags = tags
        self.outcomesData = outcomesData
        self.statusRaw = statusRaw
        self.examDate = examDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.deletedAt = deletedAt
    }
}

@Model
final class CardRecord {
    @Attribute(.unique) var id: UUID
    var deckID: UUID
    var kindRaw: String
    /// Denormalised copy of the prompt for future search.
    var prompt: String
    /// JSON-encoded `CardContent`.
    var contentData: Data
    var explanation: String?
    var outcomeIDs: [UUID]
    var suspended: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID, deckID: UUID, kindRaw: String, prompt: String, contentData: Data,
        explanation: String?, outcomeIDs: [UUID], suspended: Bool, createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.deckID = deckID
        self.kindRaw = kindRaw
        self.prompt = prompt
        self.contentData = contentData
        self.explanation = explanation
        self.outcomeIDs = outcomeIDs
        self.suspended = suspended
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
