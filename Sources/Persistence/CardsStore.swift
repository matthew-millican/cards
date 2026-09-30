public import Domain
public import Foundation
import OSLog
public import SwiftData

/// SwiftData-backed implementation of both repositories. All work runs on the actor's own context.
@ModelActor
public actor CardsStore: DeckRepository, CardRepository {
    private static let log = Logger(subsystem: "com.mdm.Cards", category: "persistence")

    // MARK: DeckRepository

    public func decks() async throws -> [Deck] {
        try run {
            let descriptor = FetchDescriptor<DeckRecord>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
            return try modelContext.fetch(descriptor).filter { $0.deletedAt == nil }.map(Mapping.deck)
        }
    }

    public func deletedDecks() async throws -> [Deck] {
        try run {
            let descriptor = FetchDescriptor<DeckRecord>(sortBy: [SortDescriptor(\.deletedAt, order: .reverse)])
            return try modelContext.fetch(descriptor).filter { $0.deletedAt != nil }.map(Mapping.deck)
        }
    }

    public func deck(id: UUID) async throws -> Deck? {
        try run { try deckRecord(id: id).map(Mapping.deck) }
    }

    public func save(_ deck: Deck) async throws {
        try run {
            try Self.validate(deck.validationIssues())
            let clean = deck.cleaned()
            if let record = try deckRecord(id: clean.id) {
                try Mapping.apply(clean, to: record)
            } else {
                modelContext.insert(try Mapping.newRecord(clean))
            }
            try dropStaleOutcomeLinks(deckID: clean.id, validOutcomeIDs: Set(clean.outcomes.map(\.id)))
            try modelContext.save()
        }
    }

    public func softDelete(id: UUID, at date: Date) async throws {
        try run {
            guard let record = try deckRecord(id: id) else { throw AppError.notFound }
            record.deletedAt = date
            record.updatedAt = date
            try modelContext.save()
        }
    }

    public func restore(id: UUID, at date: Date) async throws {
        try run {
            guard let record = try deckRecord(id: id) else { throw AppError.notFound }
            record.deletedAt = nil
            record.updatedAt = date
            try modelContext.save()
        }
    }

    public func purge(id: UUID) async throws {
        try run {
            guard let record = try deckRecord(id: id) else { throw AppError.notFound }
            try deleteCards(deckID: id)
            modelContext.delete(record)
            try modelContext.save()
        }
    }

    @discardableResult
    public func purgeExpired(now: Date) async throws -> Int {
        try run {
            let cutoff = now.addingTimeInterval(-Deck.retentionPeriod)
            let expired = try modelContext.fetch(FetchDescriptor<DeckRecord>()).filter {
                guard let deletedAt = $0.deletedAt else { return false }
                return deletedAt <= cutoff
            }
            for record in expired {
                try deleteCards(deckID: record.id)
                modelContext.delete(record)
            }
            try modelContext.save()
            return expired.count
        }
    }

    public func cardCounts() async throws -> [UUID: Int] {
        try run {
            let cards = try modelContext.fetch(FetchDescriptor<CardRecord>())
            return cards.reduce(into: [:]) { $0[$1.deckID, default: 0] += 1 }
        }
    }

    // MARK: CardRepository

    public func cards(deckID: UUID) async throws -> [Card] {
        try run {
            let descriptor = FetchDescriptor<CardRecord>(
                predicate: #Predicate { $0.deckID == deckID },
                sortBy: [SortDescriptor(\.createdAt)])
            return try modelContext.fetch(descriptor).map(Mapping.card)
        }
    }

    public func save(_ card: Card) async throws {
        try run {
            try Self.validate(card.validationIssues())
            guard let deck = try deckRecord(id: card.deckID) else { throw AppError.notFound }
            var clean = card.cleaned()
            let validOutcomes = Set(try Mapping.deck(deck).outcomes.map(\.id))
            clean.outcomeIDs = clean.outcomeIDs.filter(validOutcomes.contains)

            if let record = try cardRecord(id: clean.id) {
                try Mapping.apply(clean, to: record)
            } else {
                modelContext.insert(try Mapping.newRecord(clean))
            }
            try modelContext.save()
        }
    }

    public func delete(id: UUID) async throws {
        try run {
            guard let record = try cardRecord(id: id) else { throw AppError.notFound }
            modelContext.delete(record)
            try modelContext.save()
        }
    }

    // MARK: Helpers

    private func deckRecord(id: UUID) throws -> DeckRecord? {
        var descriptor = FetchDescriptor<DeckRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func cardRecord(id: UUID) throws -> CardRecord? {
        var descriptor = FetchDescriptor<CardRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func deleteCards(deckID: UUID) throws {
        let cards = try modelContext.fetch(FetchDescriptor<CardRecord>(predicate: #Predicate { $0.deckID == deckID }))
        for card in cards { modelContext.delete(card) }
    }

    /// When a learning outcome is removed from a deck, cards that referenced it forget it.
    private func dropStaleOutcomeLinks(deckID: UUID, validOutcomeIDs: Set<UUID>) throws {
        let cards = try modelContext.fetch(FetchDescriptor<CardRecord>(predicate: #Predicate { $0.deckID == deckID }))
        for card in cards {
            let kept = card.outcomeIDs.filter(validOutcomeIDs.contains)
            if kept.count != card.outcomeIDs.count { card.outcomeIDs = kept }
        }
    }

    private static func validate(_ issues: [ValidationIssue]) throws {
        if let first = issues.first { throw AppError.validation(first.message) }
    }

    /// Runs a unit of work, mapping unexpected failures to `AppError.storage` without leaking content.
    private func run<T>(_ work: () throws -> T) throws -> T {
        do {
            return try work()
        } catch let error as AppError {
            throw error
        } catch {
            modelContext.rollback()
            Self.log.error("Storage failure: \(String(describing: type(of: error)), privacy: .public)")
            throw AppError.storage(String(describing: type(of: error)))
        }
    }
}
