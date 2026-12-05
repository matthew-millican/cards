import Domain
import Foundation
import SwiftData

/// The records exactly as schema version 7 defined them, which let a card be left out of ambient mode, frozen so that
/// its databases are still recognised and migrated. Never change these; the records in `Records.swift` are the
/// current ones.
enum SchemaV7: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(7, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [
            DeckRecord.self, CardRecord.self, ReviewEventRecord.self, MemoryStateRecord.self,
            ReviewDetailRecord.self, CardSourceRecord.self,
        ]
    }

    @Model
    final class DeckRecord {
        var id = UUID()
        var copyID = UUID()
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
        var id = UUID()
        var copyID = UUID()
        var deckID = UUID()
        var kindRaw = ""
        var prompt = ""
        var contentData = Data()
        var explanation: String?
        var outcomeIDs: [UUID] = []
        var suspended = false
        var createdAt = Date.distantPast
        var updatedAt = Date.distantPast
        var scheduleResetAt: Date?
        var showsInAmbient = true

        init(id: UUID) { self.id = id }
    }

    @Model
    final class ReviewEventRecord {
        var id = UUID()
        var copyID = UUID()
        var cardID = UUID()
        var deckID = UUID()
        var reviewedAt = Date.distantPast
        var mode = ReviewMode.session
        var outcome = ReviewOutcome.correct
        var rating = Rating.good
        var responseTime: TimeInterval = 0
        var selectedOptionID: UUID?

        init(id: UUID) { self.id = id }
    }

    @Model
    final class ReviewDetailRecord {
        var eventID = UUID()
        var copyID = UUID()
        var cardID = UUID()
        var data = Data()

        init(eventID: UUID) { self.eventID = eventID }
    }

    @Model
    final class CardSourceRecord {
        var cardID = UUID()
        var copyID = UUID()
        var document = ""
        var firstPage = 1
        var lastPage = 1

        init(cardID: UUID) { self.cardID = cardID }
    }

    @Model
    final class MemoryStateRecord {
        var cardID = UUID()
        var copyID = UUID()
        var stability = 0.0
        var difficulty = 0.0
        var lastReviewedAt = Date.distantPast
        var dueAt = Date.distantPast
        var reviewCount = 0

        init(cardID: UUID) { self.cardID = cardID }
    }
}
