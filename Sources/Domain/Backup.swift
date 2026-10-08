public import Foundation

/// A portable copy of the library: what Export writes and Import reads.
private struct LibraryBackup: Codable {
    var version: Int
    var exportedAt: Date
    var decks: [DeckBackup]
}

private struct DeckBackup: Codable {
    struct CardMemory: Codable {
        var cardID: UUID
        var state: MemoryState
    }

    /// Scheduling state and review log; present only when the backup includes history.
    struct History: Codable {
        var states: [CardMemory]
        var reviews: [ReviewEvent]
    }

    var deck: Deck
    var cards: [Card]
    var history: History?
}

/// Which decks a restore added, and which it left alone because they were already in the library.
public struct RestoreResult: Equatable, Sendable {
    public var imported: [String] = []
    public var skipped: [String] = []

    public init(imported: [String] = [], skipped: [String] = []) {
        self.imported = imported
        self.skipped = skipped
    }
}

/// Backs the library up to a JSON file and restores it. It is a personal backup and migration tool, not a
/// sharing format. Dates are stored to the whole second.
public struct BackupService: Sendable {
    private static let currentVersion = 1

    private let decks: any DeckRepository
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let clock: any AppClock

    public init(
        decks: any DeckRepository, cards: any CardRepository, reviews: any ReviewRepository, clock: any AppClock
    ) {
        self.decks = decks
        self.cards = cards
        self.reviews = reviews
        self.clock = clock
    }

    /// Every deck that is not in Recently Deleted, with its cards and, if asked, its review history.
    public func export(includingHistory: Bool) async throws -> Data {
        let states = includingHistory ? try await reviews.memoryStates() : [:]
        var backups: [DeckBackup] = []
        for deck in try await decks.decks() {
            let deckCards = try await cards.cards(deckID: deck.id)
            var history: DeckBackup.History?
            if includingHistory {
                history = DeckBackup.History(
                    states: deckCards.compactMap { card in
                        states[card.id].map { DeckBackup.CardMemory(cardID: card.id, state: $0) }
                    },
                    reviews: try await reviews.events(deckID: deck.id))
            }
            backups.append(DeckBackup(deck: deck, cards: deckCards, history: history))
        }
        let backup = LibraryBackup(version: Self.currentVersion, exportedAt: clock.now, decks: backups)
        return try Self.encoder.encode(backup)
    }

    /// Adds the decks in `data` that are not already in the library. The whole file is checked first, so an invalid
    /// file changes nothing. Throws `AppError.validation` with a readable reason if the file cannot be used.
    public func restore(from data: Data) async throws -> RestoreResult {
        let backup = try Self.decode(data)
        for item in backup.decks { try Self.validate(item) }

        var result = RestoreResult()
        var newItems: [DeckBackup] = []
        for item in backup.decks {
            let isKnown = try await decks.deck(id: item.deck.id) != nil
            if isKnown || newItems.contains(where: { $0.deck.id == item.deck.id }) {
                result.skipped.append(item.deck.title)
            } else {
                newItems.append(item)
            }
        }
        for item in newItems { try await checkCardsAreNew(in: item) }

        for item in newItems {
            do {
                try await decks.save(item.deck)
                for card in item.cards { try await cards.save(card) }
                if let history = item.history {
                    let states = Dictionary(history.states.map { ($0.cardID, $0.state) }) { _, last in last }
                    try await reviews.restore(events: history.reviews, states: states)
                }
            } catch {
                // A half-imported deck would be skipped as "already there" on the next try.
                try? await decks.purge(id: item.deck.id)
                throw error
            }
            result.imported.append(item.deck.title)
        }
        return result
    }

    /// Saving a card whose id exists in another deck would move that card, so refuse before changing anything.
    private func checkCardsAreNew(in item: DeckBackup) async throws {
        for card in item.cards where try await cards.card(id: card.id) != nil {
            throw AppError.validation(
                "\u{201C}\(item.deck.title)\u{201D}: A card in this deck already exists in another deck.")
        }
    }

    // MARK: Format

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func decode(_ data: Data) throws -> LibraryBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(LibraryBackup.self, from: data) else {
            throw AppError.validation("This file is not a Cadence backup.")
        }
        guard (1...currentVersion).contains(backup.version) else {
            throw AppError.validation(
                "This backup was made by a newer version of Cadence. Update the app to restore it.")
        }
        return backup
    }

    /// Checks that the deck and cards could be saved and that the history refers only to this deck's cards.
    private static func validate(_ item: DeckBackup) throws {
        do {
            let deck = try item.deck.validatedForSave()
            for card in item.cards {
                guard card.deckID == deck.id else { throw AppError.validation("A card belongs to a different deck.") }
                _ = try card.validatedForSave(in: deck)
            }
            guard (item.history?.states ?? []).allSatisfy({ $0.state.isValid }) else {
                throw AppError.validation("The review history has a damaged schedule for a card.")
            }
            let cardIDs = Set(item.cards.map(\.id))
            let historyCardIDs =
                (item.history?.reviews.map(\.cardID) ?? []) + (item.history?.states.map(\.cardID) ?? [])
            guard historyCardIDs.allSatisfy(cardIDs.contains) else {
                throw AppError.validation("The review history refers to a card that is not in the deck.")
            }
        } catch AppError.validation(let message) {
            throw AppError.validation("\u{201C}\(item.deck.title)\u{201D}: \(message)")
        }
    }
}
