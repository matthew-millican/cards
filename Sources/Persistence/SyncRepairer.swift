public import Foundation
import Scheduling
public import SwiftData

/// What putting the library right after a sync changed.
public struct SyncRepair: Equatable, Sendable {
    /// Copies of the same record that were merged into one.
    public var duplicatesRemoved = 0
    /// Cards whose schedule was rebuilt from their reviews.
    public var schedulesRebuilt = 0
}

/// Puts the library right after changes arrive from another device. It has its own context on the same database,
/// so the store stays free while it works through a large library. If the user reviews a card meanwhile, the review
/// count no longer matches, so the next repair puts that card right.
@ModelActor
public actor SyncRepairer {
    /// Puts the library right after changes arrive from another device, in one save:
    /// - The same record can arrive twice, for example when one backup was imported on two devices. Copies with the
    ///   same id are merged: the most recently updated deck or card wins, and each review is kept once.
    /// - Two devices can each review a card while offline, so its schedule may not include every review. A schedule
    ///   built from fewer reviews than the card has is rebuilt by replaying them in time order.
    public func repair(calendar: Calendar = .current) throws -> SyncRepair {
        try modelContext.undoingOnFailure {
            var repair = SyncRepair()
            repair.duplicatesRemoved =
                try removeCopies(of: DeckRecord.self, id: \.id) { $0.updatedAt > $1.updatedAt }
                + removeCopies(of: CardRecord.self, id: \.id) { $0.updatedAt > $1.updatedAt }
                + removeCopies(of: ReviewEventRecord.self, id: \.id)
                + removeCopies(of: ReviewDetailRecord.self, id: \.eventID)
                + removeCopies(of: CardSourceRecord.self, id: \.cardID)
                + removeCopies(of: MemoryStateRecord.self, id: \.cardID) { $0.reviewCount > $1.reviewCount }
            repair.schedulesRebuilt = try rebuildIncompleteSchedules(calendar: calendar)
            if modelContext.hasChanges { try modelContext.save() }
            return repair
        }
    }

    /// Deletes all but one record for each id, keeping the one `isPreferred` picks (the first found otherwise).
    /// Returns how many were deleted.
    private func removeCopies<Record: PersistentModel>(
        of type: Record.Type, id: (Record) -> UUID, isPreferred: (Record, Record) -> Bool = { _, _ in false }
    ) throws -> Int {
        var kept: [UUID: Record] = [:]
        var removed = 0
        for record in try modelContext.fetch(FetchDescriptor<Record>()) {
            let key = id(record)
            guard let other = kept[key] else {
                kept[key] = record
                continue
            }
            if isPreferred(record, other) {
                kept[key] = record
                modelContext.delete(other)
            } else {
                modelContext.delete(record)
            }
            removed += 1
        }
        return removed
    }

    /// Rebuilds each schedule that was built from fewer reviews than its card now has. A schedule saved before
    /// reviews were counted is trusted, and its count filled in. Returns how many were rebuilt.
    private func rebuildIncompleteSchedules(calendar: Calendar) throws -> Int {
        let fsrs = FSRS()
        let examDates = Dictionary(
            try modelContext.fetch(FetchDescriptor<DeckRecord>()).map { ($0.id, $0.examDate) }
        ) { first, _ in first }
        let states = Dictionary(
            try modelContext.fetch(FetchDescriptor<MemoryStateRecord>()).map { ($0.cardID, $0) }
        ) { first, _ in first }
        let reviews = Dictionary(grouping: try modelContext.fetch(FetchDescriptor<ReviewEventRecord>()), by: \.cardID)

        var rebuilt = 0
        for card in try modelContext.fetch(FetchDescriptor<CardRecord>()) {
            let since = card.scheduleResetAt ?? .distantPast
            let counted = (reviews[card.id] ?? []).filter { $0.reviewedAt > since }
            let state = states[card.id]
            if let state, state.reviewCount == 0 {
                state.reviewCount = counted.count
                continue
            }
            guard (state?.reviewCount ?? 0) != counted.count else { continue }

            let events = counted.map { $0.event(freeText: nil) }
            if let replayed = fsrs.replay(events, examDate: examDates[card.deckID] ?? nil, calendar: calendar) {
                let record = state ?? MemoryStateRecord(cardID: card.id)
                if state == nil { modelContext.insert(record) }
                record.update(from: replayed)
                record.reviewCount = counted.count
            } else if let state {
                modelContext.delete(state)
            }
            rebuilt += 1
        }
        return rebuilt
    }
}
