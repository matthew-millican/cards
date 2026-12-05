import Domain
import Foundation
import SwiftData
import Testing

@testable import Persistence

extension SwiftDataSuite {
    @Suite("Review log")
    struct ReviewStoreTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        // swiftlint:disable large_tuple
        /// A store holding one deck with one multiple-choice card.
        private func storeWithCard() async throws -> (store: CardsStore, deck: Deck, card: Card) {
            let store = try SwiftDataSuite.makeStore()
            let deck = Deck(title: "D", createdAt: now)
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            let card = Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
                createdAt: now)
            try await store.save(deck)
            try await store.save(card)
            return (store, deck, card)
        }
        // swiftlint:enable large_tuple

        private func event(for card: Card, at time: Date, outcome: ReviewOutcome = .correct) -> ReviewEvent {
            ReviewEvent(
                cardID: card.id, deckID: card.deckID, reviewedAt: time, mode: .session, outcome: outcome,
                rating: outcome.rating(responseTime: 8), responseTime: 8, selectedOptionID: nil)
        }

        private func state(stability: Double) -> MemoryState {
            MemoryState(stability: stability, difficulty: 5, lastReviewedAt: now, dueAt: now.addingTimeInterval(86_400))
        }

        @Test("a recorded review is read back with its memory state")
        func recordAndRead() async throws {
            let (store, deck, card) = try await storeWithCard()
            let review = event(for: card, at: now)
            try await store.record(review, state: state(stability: 3))
            #expect(try await store.events(deckID: deck.id) == [review])
            #expect(try await store.memoryStates() == [card.id: state(stability: 3)])
        }

        @Test("a later review replaces the memory state but keeps every event, oldest first")
        func laterReviewReplacesState() async throws {
            let (store, deck, card) = try await storeWithCard()
            let first = event(for: card, at: now)
            let second = event(for: card, at: now.addingTimeInterval(3600), outcome: .dontKnow)
            try await store.record(second, state: state(stability: 1))
            try await store.record(first, state: state(stability: 3))
            #expect(try await store.events(deckID: deck.id).map(\.id) == [first.id, second.id])
            #expect(try await store.memoryStates()[card.id]?.stability == 3)
        }

        @Test("reviewing a card that does not exist is refused and records nothing")
        func unknownCard() async throws {
            let (store, deck, card) = try await storeWithCard()
            var stray = card
            stray.id = UUID()
            await #expect(throws: AppError.notFound) {
                try await store.record(event(for: stray, at: now), state: state(stability: 1))
            }
            #expect(try await store.events(deckID: deck.id).isEmpty)
            #expect(try await store.memoryStates().isEmpty)
        }

        @Test("deleting a card deletes its history but not other cards'")
        func deleteCardCascades() async throws {
            let (store, deck, card) = try await storeWithCard()
            var other = card
            other.id = UUID()
            try await store.save(other)
            try await store.record(event(for: card, at: now), state: state(stability: 1))
            try await store.record(event(for: other, at: now), state: state(stability: 2))

            try await store.delete(id: card.id)
            #expect(try await store.events(deckID: deck.id).map(\.cardID) == [other.id])
            #expect(Set(try await store.memoryStates().keys) == [other.id])
        }

        @Test("purging a deck deletes the history of its cards only")
        func purgeDeckCascades() async throws {
            let (store, deck, card) = try await storeWithCard()
            let otherDeck = Deck(title: "Other", createdAt: now)
            try await store.save(otherDeck)
            var otherCard = card
            otherCard.id = UUID()
            otherCard.deckID = otherDeck.id
            try await store.save(otherCard)
            try await store.record(event(for: card, at: now), state: state(stability: 1))
            try await store.record(event(for: otherCard, at: now), state: state(stability: 2))

            try await store.purge(id: deck.id)
            #expect(try await store.events(deckID: deck.id).isEmpty)
            #expect(Set(try await store.memoryStates().keys) == [otherCard.id])
            #expect(try await store.events(deckID: otherDeck.id).count == 1)
        }

        private func writtenReview(for card: Card) -> ReviewEvent {
            let grade = Grade(
                score: 0.7, feedback: "Close.", matchedPoints: ["idea"], missingPoints: ["detail"], model: "m",
                promptVersion: 1)
            return ReviewEvent(
                cardID: card.id, deckID: card.deckID, reviewedAt: now, mode: .session, outcome: .correct,
                rating: .good, responseTime: 40, selectedOptionID: nil,
                freeText: FreeTextAnswer(text: "my answer", grade: grade, overridden: true))
        }

        @Test("a written answer and its grade are stored with the review and read back with it")
        func writtenAnswerRoundTrip() async throws {
            let (store, deck, card) = try await storeWithCard()
            let review = writtenReview(for: card)
            let plain = event(for: card, at: now.addingTimeInterval(60))
            try await store.record(review, state: state(stability: 2))
            try await store.record(plain, state: state(stability: 3))
            #expect(try await store.events(deckID: deck.id) == [review, plain])
        }

        @Test("deleting a card also deletes the written answers behind its reviews")
        func deleteCardRemovesWrittenAnswers() async throws {
            let (store, _, card) = try await storeWithCard()
            try await store.record(writtenReview(for: card), state: state(stability: 2))
            #expect(try ModelContext(store.modelContainer).fetchCount(FetchDescriptor<ReviewDetailRecord>()) == 1)
            try await store.delete(id: card.id)
            #expect(try ModelContext(store.modelContainer).fetchCount(FetchDescriptor<ReviewDetailRecord>()) == 0)
        }

        @Test("restoring history keeps written answers")
        func restoreKeepsWrittenAnswers() async throws {
            let (store, deck, card) = try await storeWithCard()
            let review = writtenReview(for: card)
            try await store.restore(events: [review], states: [card.id: state(stability: 2)])
            #expect(try await store.events(deckID: deck.id) == [review])
        }
    }

    @Suite("Schema migration")
    struct MigrationTests {
        /// A copy of `Fixtures/<name>`, or an empty place for a new database, in a folder of its own.
        private func storeURL(copying fixture: String? = nil) throws -> URL {
            let directory = FileManager.default.temporaryDirectory.appending(
                path: "cards-migration-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: "library.store")
            if let fixture {
                let source = try #require(Bundle.module.url(forResource: "Fixtures/\(fixture)", withExtension: nil))
                try FileManager.default.copyItem(at: source, to: url)
            }
            return url
        }

        @Test(
            "a database written by an earlier version upgrades in place, keeping every record",
            arguments: ["library-v4.store", "library-v5.store", "library-v6.store", "library-v7.store"])
        func upgrades(fixture: String) async throws {
            let url = try storeURL(copying: fixture)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
            #expect(try await store.decks() == [V4Fixture.deck])
            #expect(try await store.cards(deckID: V4Fixture.deck.id) == [V4Fixture.choiceCard, V4Fixture.writtenCard])
            #expect(
                try await store.events(deckID: V4Fixture.deck.id) == [V4Fixture.choiceReview, V4Fixture.writtenReview])
            #expect(
                try await store.memoryStates()
                    == [
                        V4Fixture.choiceCard.id: V4Fixture.choiceState,
                        V4Fixture.writtenCard.id: V4Fixture.writtenState,
                    ])
        }

        @Test("a version 1 database upgrades through every version, keeping its decks and cards")
        func upgradesV1() async throws {
            let url = try storeURL()
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let deck = V4Fixture.deck
            let card = V4Fixture.writtenCard

            do {  // Write the database with version 1's records.
                let schema = Schema(versionedSchema: SchemaV1.self)
                let context = ModelContext(
                    try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url)))
                let deckRecord = SchemaV4.DeckRecord(id: deck.id)
                deckRecord.title = deck.title
                deckRecord.tags = deck.tags
                deckRecord.outcomesData = try JSONEncoder().encode(deck.outcomes)
                deckRecord.examDate = deck.examDate
                deckRecord.createdAt = deck.createdAt
                deckRecord.updatedAt = deck.updatedAt
                let cardRecord = SchemaV4.CardRecord(id: card.id)
                cardRecord.deckID = deck.id
                cardRecord.contentData = try JSONEncoder().encode(card.content)
                cardRecord.createdAt = card.createdAt
                cardRecord.updatedAt = card.updatedAt
                context.insert(deckRecord)
                context.insert(cardRecord)
                try context.save()
            }

            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
            #expect(try await store.decks() == [deck])
            #expect(try await store.cards(deckID: deck.id) == [card])
            try await store.record(V4Fixture.writtenReview, state: V4Fixture.writtenState)
            #expect(try await store.events(deckID: deck.id) == [V4Fixture.writtenReview])
        }
    }
}
