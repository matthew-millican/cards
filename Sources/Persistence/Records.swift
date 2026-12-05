import Domain
import Foundation
import SwiftData

/// Records are an implementation detail; callers only see Domain types. Which schema version added each record is in
/// `Schema.swift`. iCloud needs every value to have a default and cannot keep values unique, so ids are not marked
/// unique: the store looks a record up by its id before adding one.
/// Every record has a `copyID` as well as its own id: see `SyncedRecord`.
/// Decks and cards are linked by `deckID` (not a SwiftData relationship) to keep migrations simple;
/// the store enforces the cascade.
@Model
final class DeckRecord: SyncedRecord {
    var id = UUID()
    var copyID = UUID()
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
final class CardRecord: SyncedRecord {
    var id = UUID()
    var copyID = UUID()
    var deckID = UUID()
    /// Written but never read: kept because removing a column needs a new schema version and migration.
    var kindRaw = ""
    var prompt = ""
    /// JSON-encoded `CardContent`.
    var contentData = Data()
    var explanation: String?
    var outcomeIDs: [UUID] = []
    var suspended = false
    var createdAt = Date.distantPast
    var updatedAt = Date.distantPast
    /// When the card's schedule was last started over: the time of its latest review then. Reviews up to it no
    /// longer count towards its schedule, so rebuilding the schedule after a sync leaves them out too.
    var scheduleResetAt: Date?
    /// Added in version 7. True for every card that was there before, so they keep being asked.
    var showsInAmbient = true

    init(id: UUID) { self.id = id }

    /// The card, with `source` if it was made from a document. Sources are kept in their own records.
    func card(source: CardSource?) throws -> Card {
        Card(
            id: id, deckID: deckID, content: try JSON.decoder.decode(CardContent.self, from: contentData),
            explanation: explanation, outcomeIDs: outcomeIDs, suspended: suspended, showsInAmbient: showsInAmbient,
            source: source, createdAt: createdAt, updatedAt: updatedAt)
    }

    func update(from card: Card) throws {
        deckID = card.deckID
        kindRaw = card.content.kind.rawValue
        prompt = card.content.prompt
        contentData = try JSON.encoder.encode(card.content)
        explanation = card.explanation
        outcomeIDs = card.outcomeIDs
        suspended = card.suspended
        showsInAmbient = card.showsInAmbient
        createdAt = card.createdAt
        updatedAt = card.updatedAt
    }
}

@Model
final class ReviewEventRecord: SyncedRecord {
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

    init(_ event: ReviewEvent) {
        id = event.id
        cardID = event.cardID
        deckID = event.deckID
        reviewedAt = event.reviewedAt
        mode = event.mode
        outcome = event.outcome
        rating = event.rating
        responseTime = event.responseTime
        selectedOptionID = event.selectedOptionID
    }

    func event(freeText: FreeTextAnswer?) -> ReviewEvent {
        ReviewEvent(
            id: id, cardID: cardID, deckID: deckID, reviewedAt: reviewedAt, mode: mode, outcome: outcome,
            rating: rating, responseTime: responseTime, selectedOptionID: selectedOptionID, freeText: freeText)
    }
}

/// The written answer and grade behind a free-text review; one per such review.
@Model
final class ReviewDetailRecord: SyncedRecord {
    var eventID = UUID()
    var copyID = UUID()
    var cardID = UUID()
    /// JSON-encoded `FreeTextAnswer`.
    var data = Data()

    init(eventID: UUID, cardID: UUID, freeText: FreeTextAnswer) throws {
        self.eventID = eventID
        self.cardID = cardID
        data = try JSON.encoder.encode(freeText)
    }

    func freeText() throws -> FreeTextAnswer {
        try JSON.decoder.decode(FreeTextAnswer.self, from: data)
    }
}

/// Where a card came from; one per card made from a document. Kept apart from `CardRecord`, so adding it changed
/// no existing record.
@Model
final class CardSourceRecord: SyncedRecord {
    var cardID = UUID()
    var copyID = UUID()
    var document = ""
    var firstPage = 1
    var lastPage = 1

    init(cardID: UUID) { self.cardID = cardID }

    var source: CardSource { CardSource(document: document, pages: firstPage...max(firstPage, lastPage)) }

    func update(from source: CardSource) {
        document = source.document
        firstPage = source.pages.lowerBound
        lastPage = source.pages.upperBound
    }
}

/// A card's latest scheduling state; one per reviewed card.
@Model
final class MemoryStateRecord: SyncedRecord {
    var cardID = UUID()
    var copyID = UUID()
    var stability = 0.0
    var difficulty = 0.0
    var lastReviewedAt = Date.distantPast
    var dueAt = Date.distantPast
    /// How many of the card's reviews the state was built from, so a review that arrives from another device can be
    /// noticed. Zero for a state saved before this was counted.
    var reviewCount = 0

    init(cardID: UUID) { self.cardID = cardID }

    func state() -> MemoryState {
        MemoryState(stability: stability, difficulty: difficulty, lastReviewedAt: lastReviewedAt, dueAt: dueAt)
    }

    func update(from state: MemoryState) {
        stability = state.stability
        difficulty = state.difficulty
        lastReviewedAt = state.lastReviewedAt
        dueAt = state.dueAt
    }
}

/// A finished curriculum check. Added in version 8.
@Model
final class CurriculumCheckRecord: SyncedRecord {
    var id = UUID()
    var copyID = UUID()
    var checkedAt = Date.distantPast
    var guideID = UUID()
    var guideName = ""
    var deckIDs: [UUID] = []
    var summary = ""
    /// JSON-encoded `[CurriculumCheck.Topic]`.
    var topicsData = Data()

    init(id: UUID) { self.id = id }

    func check() throws -> CurriculumCheck {
        CurriculumCheck(
            id: id, checkedAt: checkedAt, guideID: guideID, guideName: guideName, deckIDs: deckIDs, summary: summary,
            topics: try JSON.decoder.decode([CurriculumCheck.Topic].self, from: topicsData))
    }

    func update(from check: CurriculumCheck) throws {
        checkedAt = check.checkedAt
        guideID = check.guideID
        guideName = check.guideName
        deckIDs = check.deckIDs
        summary = check.summary
        topicsData = try JSON.encoder.encode(check.topics)
    }
}

/// The revision guide of one or more curriculum checks. Added in version 8. A guide can be a large PDF, so it is kept
/// beside the database rather than in it, and iCloud syncs it as a file of its own.
@Model
final class CurriculumGuideRecord: SyncedRecord {
    var id = UUID()
    var copyID = UUID()
    var isPDF = false
    /// The PDF, or the text as UTF-8.
    @Attribute(.externalStorage) var data = Data()

    init(id: UUID, guide: CurriculumGuide) {
        self.id = id
        switch guide {
        case .pdf(let pdf):
            isPDF = true
            data = pdf
        case .text(let text):
            data = Data(text.utf8)
        }
    }

    var guide: CurriculumGuide { isPDF ? .pdf(data) : .text(String(bytes: data, encoding: .utf8) ?? "") }
}

/// A record that iCloud syncs. Two devices can each add the same record (the same id), for example by importing
/// one backup on both, so a synced library can hold copies of it. Each copy has its own random `copyID`, which
/// syncs with it, so that every device agrees which copy to keep when they are merged.
protocol SyncedRecord: PersistentModel {
    var copyID: UUID { get }
}

private enum JSON {
    static let encoder = JSONEncoder()
    static let decoder = JSONDecoder()
}
