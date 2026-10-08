import Domain
import Foundation
import SwiftData

/// The records exactly as schema versions 1 to 4 defined them, frozen so that databases written before iCloud sync
/// are still recognised and migrated. Never change these; the records in `Records.swift` are the current ones.
/// Version 1 had decks and cards, 2 added reviews and scheduling state, 3 written answers, and 4 card sources.
enum SchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [
            DeckRecord.self, CardRecord.self, ReviewEventRecord.self, MemoryStateRecord.self,
            ReviewDetailRecord.self, CardSourceRecord.self,
        ]
    }

    @Model
    final class DeckRecord {
        @Attribute(.unique) var id: UUID
        var title = ""
        var tags: [String] = []
        var outcomesData = Data()
        var statusRaw = DeckStatus.active.rawValue
        var examDate: Date?
        var createdAt = Date.distantPast
        var updatedAt = Date.distantPast
        var completedAt: Date?
        var deletedAt: Date?

        init(id: UUID) { self.id = id }
    }

    @Model
    final class CardRecord {
        @Attribute(.unique) var id: UUID
        var deckID = UUID()
        var kindRaw = ""
        var prompt = ""
        var contentData = Data()
        var explanation: String?
        var outcomeIDs: [UUID] = []
        var suspended = false
        var createdAt = Date.distantPast
        var updatedAt = Date.distantPast

        init(id: UUID) { self.id = id }
    }

    @Model
    final class ReviewEventRecord {
        @Attribute(.unique) var id: UUID
        var cardID: UUID
        var deckID: UUID
        var reviewedAt: Date
        var mode: ReviewMode
        var outcome: ReviewOutcome
        var rating: Rating
        var responseTime: TimeInterval
        var selectedOptionID: UUID?

        init(
            id: UUID, cardID: UUID, deckID: UUID, reviewedAt: Date, mode: ReviewMode, outcome: ReviewOutcome,
            rating: Rating, responseTime: TimeInterval
        ) {
            self.id = id
            self.cardID = cardID
            self.deckID = deckID
            self.reviewedAt = reviewedAt
            self.mode = mode
            self.outcome = outcome
            self.rating = rating
            self.responseTime = responseTime
        }
    }

    @Model
    final class ReviewDetailRecord {
        @Attribute(.unique) var eventID: UUID
        var cardID: UUID
        var data: Data

        init(eventID: UUID, cardID: UUID, data: Data) {
            self.eventID = eventID
            self.cardID = cardID
            self.data = data
        }
    }

    @Model
    final class CardSourceRecord {
        @Attribute(.unique) var cardID: UUID
        var document = ""
        var firstPage = 1
        var lastPage = 1

        init(cardID: UUID) { self.cardID = cardID }
    }

    @Model
    final class MemoryStateRecord {
        @Attribute(.unique) var cardID: UUID
        var stability = 0.0
        var difficulty = 0.0
        var lastReviewedAt = Date.distantPast
        var dueAt = Date.distantPast

        init(cardID: UUID) { self.cardID = cardID }
    }
}
