public import Domain
public import Foundation
import SwiftData

extension CardsStore: ReviewRepository {
    public func record(_ event: ReviewEvent, state: MemoryState) async throws {
        try run {
            guard try cardRecord(id: event.cardID) != nil else { throw AppError.notFound }
            modelContext.insert(ReviewEventRecord(event))
            let record = try memoryStateRecord(cardID: event.cardID) ?? insert(MemoryStateRecord(cardID: event.cardID))
            record.update(from: state)
            try modelContext.save()
        }
    }

    public func memoryStates() async throws -> [UUID: MemoryState] {
        try run {
            let records = try modelContext.fetch(FetchDescriptor<MemoryStateRecord>())
            return Dictionary(uniqueKeysWithValues: records.map { ($0.cardID, $0.state()) })
        }
    }

    public func events(deckID: UUID) async throws -> [ReviewEvent] {
        try run {
            let descriptor = FetchDescriptor(
                predicate: #Predicate<ReviewEventRecord> { $0.deckID == deckID },
                sortBy: [SortDescriptor(\.reviewedAt)])
            return try modelContext.fetch(descriptor).map { $0.event() }
        }
    }

    public func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws {
        try run {
            for event in events { modelContext.insert(ReviewEventRecord(event)) }
            for (cardID, state) in states {
                let record = try memoryStateRecord(cardID: cardID) ?? insert(MemoryStateRecord(cardID: cardID))
                record.update(from: state)
            }
            try modelContext.save()
        }
    }

    /// Deletes the scheduling state and review history of cards that are being removed.
    func removeReviewData(cardIDs: [UUID]) throws {
        try modelContext.delete(model: ReviewEventRecord.self, where: #Predicate { cardIDs.contains($0.cardID) })
        try modelContext.delete(model: MemoryStateRecord.self, where: #Predicate { cardIDs.contains($0.cardID) })
    }

    private func memoryStateRecord(cardID: UUID) throws -> MemoryStateRecord? {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<MemoryStateRecord> { $0.cardID == cardID })).first
    }
}
