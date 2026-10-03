import Domain
import Foundation
import Testing

@testable import Persistence

extension SwiftDataSuite {
    @Suite("Backup with the real database")
    struct BackupRoundTripTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        private func service(_ store: CardsStore) -> BackupService {
            BackupService(decks: store, cards: store, reviews: store, clock: SystemClock())
        }

        @Test("a library with history exported from one database restores identically into another")
        func roundTrip() async throws {
            let source = try SwiftDataSuite.makeStore()
            let outcome = LearningOutcome(text: "Know it")
            let deck = Deck(title: "Maths", tags: ["algebra"], outcomes: [outcome], createdAt: now)
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            let card = Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
                outcomeIDs: [outcome.id], createdAt: now)
            let state = MemoryState(
                stability: 4, difficulty: 6, lastReviewedAt: now, dueAt: now.addingTimeInterval(345_600))
            let review = ReviewEvent(
                cardID: card.id, deckID: deck.id, reviewedAt: now, mode: .session, outcome: .dontKnow, rating: .again,
                responseTime: 9, selectedOptionID: nil)
            try await source.save(deck)
            try await source.save(card)
            try await source.record(review, state: state)

            let data = try await service(source).export(includingHistory: true)
            let target = try SwiftDataSuite.makeStore()
            let result = try await service(target).restore(from: data)

            #expect(result.imported == ["Maths"])
            #expect(try await target.decks() == [deck])
            #expect(try await target.cards(deckID: deck.id) == [card])
            #expect(try await target.events(deckID: deck.id) == [review])
            #expect(try await target.memoryStates() == [card.id: state])
        }
    }
}
