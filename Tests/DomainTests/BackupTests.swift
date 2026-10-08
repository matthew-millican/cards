import Domain
import Foundation
import Testing

@Suite("Backup and restore")
struct BackupTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Library {
        let store: InMemoryStore
        let deck: Deck
        let card: Card
        let state: MemoryState
        let review: ReviewEvent
    }

    private func service(_ store: InMemoryStore) -> BackupService {
        BackupService(decks: store, cards: store, reviews: store, clock: SystemClock())
    }

    /// A library with one deck, one card linked to an outcome, and one review.
    private func makeLibrary() async throws -> Library {
        let outcome = LearningOutcome(text: "Know $x^2$")
        let deck = Deck(
            title: "Maths", tags: ["algebra"], outcomes: [outcome], examDate: now.addingTimeInterval(86_400),
            createdAt: now)
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        let card = Card(
            deckID: deck.id,
            content: .multipleChoice(prompt: "Q $x$", options: options, correctOptionID: options[1].id),
            explanation: "Because.", outcomeIDs: [outcome.id], source: CardSource(document: "Notes.pdf", pages: 3...4),
            createdAt: now)
        let state = MemoryState(
            stability: 3, difficulty: 5, lastReviewedAt: now, dueAt: now.addingTimeInterval(259_200))
        let review = ReviewEvent(
            cardID: card.id, deckID: deck.id, reviewedAt: now, mode: .session, outcome: .correct, rating: .good,
            responseTime: 6, selectedOptionID: options[1].id)
        let store = InMemoryStore()
        try await store.save(deck)
        try await store.save(card)
        try await store.record(review, state: state)
        return Library(store: store, deck: deck, card: card, state: state, review: review)
    }

    @Test("decks and cards survive an export and restore into an empty library")
    func roundTrip() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: false)

        let target = InMemoryStore()
        let result = try await service(target).restore(from: data)

        #expect(result == RestoreResult(imported: ["Maths"], skipped: []))
        #expect(try await target.decks() == [library.deck])
        #expect(try await target.cards(deckID: library.deck.id) == [library.card])
    }

    @Test("history is left out unless requested")
    func historyOptional() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: false)
        let target = InMemoryStore()
        try await service(target).restore(from: data)
        #expect(try await target.memoryStates().isEmpty)
        #expect(try await target.events(deckID: library.deck.id).isEmpty)
    }

    @Test("history, when requested, restores scheduling state and the review log")
    func historyRestored() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: true)
        let target = InMemoryStore()
        try await service(target).restore(from: data)
        #expect(try await target.memoryStates() == [library.card.id: library.state])
        #expect(try await target.events(deckID: library.deck.id) == [library.review])
    }

    @Test("a deck already in the library is skipped and reported, and other decks are still added")
    func skipsExistingDecks() async throws {
        let library = try await makeLibrary()
        let extra = Deck(title: "Extra", createdAt: now)
        try await library.store.save(extra)
        let data = try await service(library.store).export(includingHistory: false)

        let target = InMemoryStore()
        try await target.save(library.deck)
        let result = try await service(target).restore(from: data)

        #expect(result.skipped == ["Maths"])
        #expect(result.imported == ["Extra"])
        #expect(try await target.decks().count == 2)
        #expect(try await target.cards(deckID: library.deck.id).isEmpty)
    }

    @Test("restoring the same file twice adds nothing the second time")
    func idempotent() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: true)
        let target = InMemoryStore()
        _ = try await service(target).restore(from: data)
        let second = try await service(target).restore(from: data)
        #expect(second == RestoreResult(imported: [], skipped: ["Maths"]))
        #expect(try await target.events(deckID: library.deck.id).count == 1)
    }

    @Test("a deck in Recently Deleted is not exported")
    func deletedDecksNotExported() async throws {
        let library = try await makeLibrary()
        try await library.store.softDelete(id: library.deck.id, at: now)
        let data = try await service(library.store).export(includingHistory: false)
        #expect(try await service(InMemoryStore()).restore(from: data) == RestoreResult())
    }

    @Test("a deck in Recently Deleted counts as present, so a restore does not bring it back")
    func deletedDecksAreSkipped() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: false)
        try await library.store.softDelete(id: library.deck.id, at: now)
        #expect(try await service(library.store).restore(from: data).skipped == ["Maths"])
        #expect(try await library.store.decks().isEmpty)
    }

    // MARK: Bad files

    private func restoreFails(_ text: String, message: String) async throws {
        let target = InMemoryStore()
        await #expect(throws: AppError.validation(message)) {
            try await service(target).restore(from: Data(text.utf8))
        }
        #expect(try await target.decks().isEmpty)
    }

    @Test("a file that is not a backup is refused with a readable message")
    func notABackup() async throws {
        try await restoreFails("hello", message: "This file is not a Cadence backup.")
        try await restoreFails("{\"decks\": 5}", message: "This file is not a Cadence backup.")
    }

    @Test("a backup from a newer version of the app is refused")
    func newerVersion() async throws {
        let text = "{\"version\": 99, \"exportedAt\": \"2027-01-01T00:00:00Z\", \"decks\": []}"
        try await restoreFails(
            text, message: "This backup was made by a newer version of Cadence. Update the app to restore it.")
    }

    /// An export of a valid library whose first deck has been changed by `change`.
    private func editedBackup(_ change: (inout [String: Any]) -> Void) async throws -> Data {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: true)
        var root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var decks = try #require(root["decks"] as? [[String: Any]])
        change(&decks[0])
        root["decks"] = decks
        return try JSONSerialization.data(withJSONObject: root)
    }

    private func expectRestoreFails(_ data: Data, message: String) async throws {
        let target = InMemoryStore()
        await #expect(throws: AppError.validation(message)) { try await service(target).restore(from: data) }
        #expect(try await target.decks().isEmpty)
    }

    @Test("an invalid deck anywhere in the file stops the whole import and names the deck")
    func invalidDeckImportsNothing() async throws {
        let library = try await makeLibrary()
        let good = Deck(title: "Fine", createdAt: now)
        try await library.store.save(good)
        let data = try await service(library.store).export(includingHistory: false)
        let broken = (String(data: data, encoding: .utf8) ?? "").replacingOccurrences(of: "\"Maths\"", with: "\"   \"")

        let target = InMemoryStore()
        await #expect(throws: AppError.validation("\u{201C}   \u{201D}: \(ValidationIssue.deckTitleEmpty.message)")) {
            try await service(target).restore(from: Data(broken.utf8))
        }
        #expect(try await target.decks().isEmpty)
    }

    @Test("a card that belongs to a different deck is refused")
    func cardWithWrongDeck() async throws {
        let data = try await editedBackup { deck in
            guard var cards = deck["cards"] as? [[String: Any]] else { return }
            cards[0]["deckID"] = UUID().uuidString
            deck["cards"] = cards
        }
        try await expectRestoreFails(data, message: "\u{201C}Maths\u{201D}: A card belongs to a different deck.")
    }

    @Test("review history that refers to an unknown card is refused")
    func historyForUnknownCard() async throws {
        let data = try await editedBackup { deck in
            guard var history = deck["history"] as? [String: Any],
                var reviews = history["reviews"] as? [[String: Any]]
            else { return }
            reviews[0]["cardID"] = UUID().uuidString
            history["reviews"] = reviews
            deck["history"] = history
        }
        try await expectRestoreFails(
            data, message: "\u{201C}Maths\u{201D}: The review history refers to a card that is not in the deck.")
    }

    @Test("duplicate scheduling states for one card in a file do not crash the restore")
    func duplicateStates() async throws {
        let data = try await editedBackup { deck in
            guard var history = deck["history"] as? [String: Any],
                let states = history["states"] as? [[String: Any]]
            else { return }
            history["states"] = states + states
            deck["history"] = history
        }
        let target = InMemoryStore()
        #expect(try await service(target).restore(from: data).imported == ["Maths"])
        #expect(try await target.memoryStates().count == 1)
    }

    @Test("review history with a damaged schedule is refused")
    func damagedSchedule() async throws {
        let data = try await editedBackup { deck in
            guard var history = deck["history"] as? [String: Any],
                var states = history["states"] as? [[String: Any]],
                var state = states[0]["state"] as? [String: Any]
            else { return }
            state["stability"] = 0
            states[0]["state"] = state
            history["states"] = states
            deck["history"] = history
        }
        try await expectRestoreFails(
            data, message: "\u{201C}Maths\u{201D}: The review history has a damaged schedule for a card.")
    }

    @Test("a card that already exists in another deck is refused before anything is imported")
    func cardIDInAnotherDeck() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: false)

        let target = InMemoryStore()
        let other = Deck(title: "Other", createdAt: now)
        var clone = library.card
        clone.deckID = other.id
        try await target.save(other)
        try await target.save(clone)

        await #expect(
            throws: AppError.validation(
                "\u{201C}Maths\u{201D}: A card in this deck already exists in another deck.")
        ) { try await service(target).restore(from: data) }
        #expect(try await target.decks().map(\.title) == ["Other"])
        #expect(try await target.cards(deckID: other.id).map(\.id) == [clone.id])
    }

    /// Card storage that fails on its second save.
    private actor FlakyCards: CardRepository {
        let base: InMemoryStore
        private var saves = 0
        init(base: InMemoryStore) { self.base = base }

        func card(id: UUID) async throws -> Card? { try await base.card(id: id) }
        func cards(deckID: UUID) async throws -> [Card] { try await base.cards(deckID: deckID) }
        func delete(id: UUID) async throws { try await base.delete(id: id) }
        func save(_ card: Card) async throws {
            saves += 1
            if saves == 2 { throw AppError.storage("disk full") }
            try await base.save(card)
        }
        func saveAll(_ cards: [Card]) async throws { try await base.saveAll(cards) }
    }

    @Test("a restore that fails part-way leaves no half-imported deck, so retrying works")
    func failedRestoreCleansUp() async throws {
        let library = try await makeLibrary()
        let extra = Card(deckID: library.deck.id, content: library.card.content, createdAt: now)
        try await library.store.save(extra)
        let data = try await service(library.store).export(includingHistory: false)

        let target = InMemoryStore()
        let flaky = BackupService(decks: target, cards: FlakyCards(base: target), reviews: target, clock: SystemClock())
        await #expect(throws: AppError.storage("disk full")) { try await flaky.restore(from: data) }
        #expect(try await target.decks().isEmpty)

        let result = try await service(target).restore(from: data)
        #expect(result.imported == ["Maths"])
        #expect(try await target.cards(deckID: library.deck.id).count == 2)
    }
}

extension BackupTests {
    @Test("a backup from before cards had sources still restores, with no source")
    func backupWithoutSources() async throws {
        let library = try await makeLibrary()
        let data = try await service(library.store).export(includingHistory: false)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var decks = try #require(json["decks"] as? [[String: Any]])
        var cards = try #require(decks[0]["cards"] as? [[String: Any]])
        cards[0]["source"] = nil
        decks[0]["cards"] = cards
        json["decks"] = decks

        let target = InMemoryStore()
        _ = try await service(target).restore(from: try JSONSerialization.data(withJSONObject: json))
        #expect(try await target.cards(deckID: library.deck.id).first?.source == nil)
    }
}
