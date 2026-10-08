public import Domain
public import Foundation
import SwiftData

extension CardsStore: ReviewRepository {
    public func record(_ event: ReviewEvent, state: MemoryState) async throws {
        try run {
            guard let card = try cardRecord(id: event.cardID) else { throw AppError.notFound }
            try insertRecords(for: event)
            let record = try memoryStateRecord(cardID: event.cardID) ?? insert(MemoryStateRecord(cardID: event.cardID))
            record.update(from: state)
            record.reviewCount = try scheduledReviewCount(of: card)
            try modelContext.save()
        }
    }

    public func memoryStates() async throws -> [UUID: MemoryState] {
        try run {
            let records = try modelContext.fetch(FetchDescriptor<MemoryStateRecord>())
            return Dictionary(records.map { ($0.cardID, $0.state()) }) { _, latest in latest }
        }
    }

    public func events(deckID: UUID) async throws -> [ReviewEvent] {
        try run {
            let descriptor = FetchDescriptor(
                predicate: #Predicate<ReviewEventRecord> { $0.deckID == deckID },
                sortBy: [SortDescriptor(\.reviewedAt)])
            let records = try modelContext.fetch(descriptor)
            // Details are looked up by the deck's cards, which are few, not by its events: asking the database for
            // the details of tens of thousands of event ids is far slower.
            let cardIDs = Array(Set(records.map(\.cardID)))
            let details = try modelContext.fetch(
                FetchDescriptor(predicate: #Predicate<ReviewDetailRecord> { cardIDs.contains($0.cardID) }))
            let answers = Dictionary(try details.map { ($0.eventID, try $0.freeText()) }) { _, latest in latest }
            return records.map { $0.event(freeText: answers[$0.id]) }
        }
    }

    public func resetSchedule(cardID: UUID) async throws {
        try run {
            guard let card = try cardRecord(id: cardID) else { throw AppError.notFound }
            if let record = try memoryStateRecord(cardID: cardID) { modelContext.delete(record) }
            var latest = FetchDescriptor(
                predicate: #Predicate<ReviewEventRecord> { $0.cardID == cardID },
                sortBy: [SortDescriptor(\.reviewedAt, order: .reverse)])
            latest.fetchLimit = 1
            card.scheduleResetAt = try modelContext.fetch(latest).first?.reviewedAt
            try modelContext.save()
        }
    }

    public func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws {
        try run {
            // The existing records are read first: a read after many inserts would make the database process all
            // of them again each time.
            let stateRecords = try modelContext.fetch(FetchDescriptor<MemoryStateRecord>())
            let existing = Dictionary(stateRecords.map { ($0.cardID, $0) }) { _, latest in latest }
            for event in events { try insertRecords(for: event) }
            for (cardID, state) in states {
                let record = existing[cardID] ?? insert(MemoryStateRecord(cardID: cardID))
                record.update(from: state)
            }
            try modelContext.save()
        }
    }

    /// Deletes everything kept about cards that are being removed: their scheduling state, review history and
    /// source. Done as ordinary deletes, not a batch delete, so a failed save rolls them back with the card.
    func removeCardData(cardIDs: [UUID]) throws {
        try deleteAll(matching: #Predicate<ReviewEventRecord> { cardIDs.contains($0.cardID) })
        try deleteAll(matching: #Predicate<ReviewDetailRecord> { cardIDs.contains($0.cardID) })
        try deleteAll(matching: #Predicate<MemoryStateRecord> { cardIDs.contains($0.cardID) })
        try deleteAll(matching: #Predicate<CardSourceRecord> { cardIDs.contains($0.cardID) })
    }

    private func deleteAll<Record: PersistentModel>(matching predicate: Predicate<Record>) throws {
        for record in try modelContext.fetch(FetchDescriptor(predicate: predicate)) { modelContext.delete(record) }
    }

    /// How many of the card's reviews count towards its schedule: those since it was last started over.
    private func scheduledReviewCount(of card: CardRecord) throws -> Int {
        let cardID = card.id
        let since = card.scheduleResetAt ?? .distantPast
        return try modelContext.fetchCount(
            FetchDescriptor(
                predicate: #Predicate<ReviewEventRecord> { $0.cardID == cardID && $0.reviewedAt > since }))
    }

    private func insertRecords(for event: ReviewEvent) throws {
        modelContext.insert(ReviewEventRecord(event))
        if let freeText = event.freeText {
            modelContext.insert(try ReviewDetailRecord(eventID: event.id, cardID: event.cardID, freeText: freeText))
        }
    }

    private func memoryStateRecord(cardID: UUID) throws -> MemoryStateRecord? {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<MemoryStateRecord> { $0.cardID == cardID })).first
    }
}
