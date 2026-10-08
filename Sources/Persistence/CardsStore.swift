public import Domain
public import Foundation
import OSLog
public import SwiftData

/// SwiftData-backed implementation of both repositories. All work runs on the actor's own context.
@ModelActor
public actor CardsStore: DeckRepository, CardRepository {
    // MARK: DeckRepository

    public func decks() async throws -> [Deck] {
        try run {
            let live = #Predicate<DeckRecord> { $0.deletedAt == nil }
            let records = try modelContext.fetch(
                FetchDescriptor(predicate: live, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
            return try records.map { try $0.deck() }
        }
    }

    public func deletedDecks() async throws -> [Deck] {
        try run {
            try deletedRecords().map { try $0.deck() }.sorted {
                ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast)
            }
        }
    }

    public func deck(id: UUID) async throws -> Deck? {
        try run { try deckRecord(id: id)?.deck() }
    }

    public func save(_ deck: Deck) async throws {
        try run {
            let clean = try deck.validatedForSave()
            let record = try deckRecord(id: clean.id) ?? insert(DeckRecord(id: clean.id))
            try record.update(from: clean)
            let valid = Set(clean.outcomes.map(\.id))
            for card in try cardRecords(deckID: clean.id) {
                // Assigning marks the record changed, so only touch cards that actually lose a link.
                let kept = card.outcomeIDs.filter(valid.contains)
                if kept.count != card.outcomeIDs.count { card.outcomeIDs = kept }
            }
            try modelContext.save()
        }
    }

    public func softDelete(id: UUID, at date: Date) async throws {
        try updateDeck(id) {
            $0.deletedAt = date
            $0.updatedAt = date
        }
    }

    public func restore(id: UUID, at date: Date) async throws {
        try updateDeck(id) {
            $0.deletedAt = nil
            $0.updatedAt = date
        }
    }

    public func purge(id: UUID) async throws {
        try run {
            guard let record = try deckRecord(id: id) else { throw AppError.notFound }
            try remove(record)
            try modelContext.save()
        }
    }

    @discardableResult
    public func purgeExpired(now: Date) async throws -> Int {
        try run {
            let expired = try deletedRecords().filter { try $0.deck().isExpired(now: now) }
            for record in expired { try remove(record) }
            try modelContext.save()
            return expired.count
        }
    }

    public func cardCounts() async throws -> [UUID: Int] {
        try run {
            var descriptor = FetchDescriptor<CardRecord>()
            descriptor.propertiesToFetch = [\.deckID]  // the card content is not needed to count
            return try modelContext.fetch(descriptor).reduce(into: [:]) { $0[$1.deckID, default: 0] += 1 }
        }
    }

    // MARK: CardRepository

    public func cards(deckID: UUID) async throws -> [Card] {
        try run {
            let records = try cardRecords(deckID: deckID).sorted { $0.createdAt < $1.createdAt }
            let sources = try sources(cardIDs: records.map(\.id))
            return try records.map { try $0.card(source: sources[$0.id]) }
        }
    }

    public func card(id: UUID) async throws -> Card? {
        try run { try cardRecord(id: id)?.card(source: sources(cardIDs: [id])[id]) }
    }

    public func save(_ card: Card) async throws {
        try await saveAll([card])
    }

    public func saveAll(_ cards: [Card]) async throws {
        try run {
            for card in cards {
                guard let deck = try deckRecord(id: card.deckID)?.deck() else { throw AppError.notFound }
                let clean = try card.validatedForSave(in: deck)
                let record = try cardRecord(id: clean.id) ?? insert(CardRecord(id: clean.id))
                try record.update(from: clean)
                try updateSource(clean.source, cardID: clean.id)
            }
            // One save for every card: a failure part way through leaves none of them saved.
            try modelContext.save()
        }
    }

    public func delete(id: UUID) async throws {
        try run {
            guard let record = try cardRecord(id: id) else { throw AppError.notFound }
            try removeCardData(cardIDs: [id])
            modelContext.delete(record)
            try modelContext.save()
        }
    }

    // MARK: Helpers

    private func deckRecord(id: UUID) throws -> DeckRecord? {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<DeckRecord> { $0.id == id })).first
    }

    func cardRecord(id: UUID) throws -> CardRecord? {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<CardRecord> { $0.id == id })).first
    }

    func cardRecords(deckID: UUID) throws -> [CardRecord] {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<CardRecord> { $0.deckID == deckID }))
    }

    /// The sources of the cards with `cardIDs` that were made from a document.
    private func sources(cardIDs: [UUID]) throws -> [UUID: CardSource] {
        let records = try modelContext.fetch(
            FetchDescriptor(predicate: #Predicate<CardSourceRecord> { cardIDs.contains($0.cardID) }))
        return Dictionary(records.map { ($0.cardID, $0.source) }) { _, latest in latest }
    }

    private func updateSource(_ source: CardSource?, cardID: UUID) throws {
        let record = try modelContext.fetch(
            FetchDescriptor(predicate: #Predicate<CardSourceRecord> { $0.cardID == cardID })
        ).first
        if let source {
            (record ?? insert(CardSourceRecord(cardID: cardID))).update(from: source)
        } else if let record {
            modelContext.delete(record)
        }
    }

    private func deletedRecords() throws -> [DeckRecord] {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<DeckRecord> { $0.deletedAt != nil }))
    }

    func insert<Record: PersistentModel>(_ record: Record) -> Record {
        modelContext.insert(record)
        return record
    }

    /// Deletes a deck and its cards.
    private func remove(_ deck: DeckRecord) throws {
        let cards = try cardRecords(deckID: deck.id)
        try removeCardData(cardIDs: cards.map(\.id))
        for card in cards { modelContext.delete(card) }
        modelContext.delete(deck)
    }

    private func updateDeck(_ id: UUID, _ change: (DeckRecord) -> Void) throws {
        try run {
            guard let record = try deckRecord(id: id) else { throw AppError.notFound }
            change(record)
            try modelContext.save()
        }
    }

    /// Runs a unit of work, mapping unexpected failures to `AppError.storage` without leaking content. Any failure
    /// undoes the work's unsaved changes, so a later save cannot commit half of it.
    func run<T>(_ work: () throws -> T) throws -> T {
        try modelContext.undoingOnFailure(work)
    }
}

extension ModelContext {
    private static let log = Logger(subsystem: "com.mdm.Cards", category: "persistence")

    /// Runs `work`. If it fails, its unsaved changes are undone, and any failure that is not already an `AppError`
    /// is logged and thrown as `AppError.storage`.
    func undoingOnFailure<T>(_ work: () throws -> T) throws -> T {
        do {
            return try work()
        } catch let error as AppError {
            rollback()
            throw error
        } catch {
            rollback()
            Self.log.error("Storage failure: \(String(describing: type(of: error)), privacy: .public)")
            throw AppError.storage(String(describing: type(of: error)))
        }
    }
}
