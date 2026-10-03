import Domain
import Foundation
import Testing

@testable import Persistence

extension SwiftDataSuite {
    @Suite("On-disk persistence")
    struct OnDiskPersistenceTests {
        @Test("decks and cards survive closing and reopening the database")
        func survivesReopen() async throws {
            let directory = FileManager.default.temporaryDirectory.appending(path: "cards-test-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appending(path: "library.store")
            let now = Date(timeIntervalSince1970: 1_800_000_000)

            let outcome = LearningOutcome(text: "Understand $\\lambda$")
            let deck = Deck(title: "Persisted", tags: ["keep"], outcomes: [outcome], examDate: now, createdAt: now)
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            let card = Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q $x$", options: options, correctOptionID: options[1].id),
                outcomeIDs: [outcome.id], createdAt: now)

            do {
                let first = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
                try await first.save(deck)
                try await first.save(card)
            }

            let second = CardsStore(modelContainer: try PersistenceController.makeContainer(storeURL: url))
            #expect(try await second.decks() == [deck])
            #expect(try await second.cards(deckID: deck.id) == [card])
        }
    }
}
