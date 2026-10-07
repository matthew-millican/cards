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
        @Test("a version 1 database upgrades in place, keeping its decks and cards, and accepts reviews")
        func upgradesV1() async throws {
            let directory = FileManager.default.temporaryDirectory.appending(
                path: "cards-migration-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appending(path: "library.store")
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let deck = Deck(title: "From v1", createdAt: now)
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            let card = Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
                createdAt: now)

            do {  // Write the database exactly as version 1 of the app did.
                let oldContainer = try ModelContainer(
                    for: Schema(versionedSchema: SchemaV1.self),
                    configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), url: url))
                let deckRecord = DeckRecord(id: deck.id)
                try deckRecord.update(from: deck)
                let cardRecord = CardRecord(id: card.id)
                try cardRecord.update(from: card)
                let context = ModelContext(oldContainer)
                context.insert(deckRecord)
                context.insert(cardRecord)
                try context.save()
            }

            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
            #expect(try await store.decks() == [deck])
            #expect(try await store.cards(deckID: deck.id) == [card])

            let review = ReviewEvent(
                cardID: card.id, deckID: deck.id, reviewedAt: now, mode: .session, outcome: .correct, rating: .good,
                responseTime: 5, selectedOptionID: options[0].id)
            let state = MemoryState(
                stability: 2, difficulty: 5, lastReviewedAt: now, dueAt: now.addingTimeInterval(86_400))
            try await store.record(review, state: state)
            #expect(try await store.memoryStates() == [card.id: state])
        }

        @Test("a version 3 database upgrades in place, keeping its cards, and accepts card sources")
        func upgradesV3() async throws {
            let directory = FileManager.default.temporaryDirectory.appending(
                path: "cards-migration-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appending(path: "library.store")
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let deck = Deck(title: "From v3", createdAt: now)
            let card = Card(
                deckID: deck.id, content: .freeText(prompt: "Define it.", referenceAnswer: "This.", gradingNotes: nil),
                createdAt: now)

            do {  // Write the database exactly as version 3 of the app did.
                let oldContainer = try ModelContainer(
                    for: Schema(versionedSchema: SchemaV3.self),
                    configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV3.self), url: url))
                let context = ModelContext(oldContainer)
                let deckRecord = DeckRecord(id: deck.id)
                try deckRecord.update(from: deck)
                let cardRecord = CardRecord(id: card.id)
                try cardRecord.update(from: card)
                context.insert(deckRecord)
                context.insert(cardRecord)
                try context.save()
            }

            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
            #expect(try await store.cards(deckID: deck.id) == [card])

            var sourced = card
            sourced.source = CardSource(document: "Notes.pdf", pages: 2...3)
            try await store.save(sourced)
            #expect(try await store.card(id: card.id)?.source == sourced.source)
        }

        @Test("a version 2 database upgrades in place, keeping its reviews, and accepts written answers")
        func upgradesV2() async throws {
            let directory = FileManager.default.temporaryDirectory.appending(
                path: "cards-migration-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appending(path: "library.store")
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let deck = Deck(title: "From v2", createdAt: now)
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            let card = Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
                createdAt: now)
            let review = ReviewEvent(
                cardID: card.id, deckID: deck.id, reviewedAt: now, mode: .session, outcome: .correct, rating: .good,
                responseTime: 5, selectedOptionID: options[0].id)

            do {  // Write the database exactly as version 2 of the app did.
                let oldContainer = try ModelContainer(
                    for: Schema(versionedSchema: SchemaV2.self),
                    configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV2.self), url: url))
                let context = ModelContext(oldContainer)
                let deckRecord = DeckRecord(id: deck.id)
                try deckRecord.update(from: deck)
                let cardRecord = CardRecord(id: card.id)
                try cardRecord.update(from: card)
                context.insert(deckRecord)
                context.insert(cardRecord)
                context.insert(ReviewEventRecord(review))
                try context.save()
            }

            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
            #expect(try await store.events(deckID: deck.id) == [review])

            let written = ReviewEvent(
                cardID: card.id, deckID: deck.id, reviewedAt: now.addingTimeInterval(60), mode: .session,
                outcome: .correct, rating: .good, responseTime: 30, selectedOptionID: nil,
                freeText: FreeTextAnswer(text: "answer", grade: nil))
            let state = MemoryState(
                stability: 2, difficulty: 5, lastReviewedAt: now, dueAt: now.addingTimeInterval(86_400))
            try await store.record(written, state: state)
            #expect(try await store.events(deckID: deck.id) == [review, written])
        }
    }
}
