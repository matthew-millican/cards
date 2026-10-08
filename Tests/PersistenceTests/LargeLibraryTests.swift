import Domain
import Foundation
import Testing

@testable import Persistence

extension SwiftDataSuite {
    /// A deck of 5,000 cards with a year of history must still load quickly from the database. The limits are
    /// generous, so these fail only if something becomes far slower, not because of a busy machine.
    @Suite("Large library")
    struct LargeLibraryTests {
        private static let cardCount = 5_000
        private static let reviewsPerCard = 12
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        private func seconds(_ work: () async throws -> Void) async throws -> Double {
            let elapsed = try await ContinuousClock().measure(work)
            return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        }

        /// Measured on a development Mac: saving the cards 3 s, restoring 60,000 reviews 8 s, loading them 3 s,
        /// purging the deck 6 s, repairing after a sync 5 s (on its own context, so the store stays free), and
        /// everything else well under a second.
        @Test("saving, loading, counting and clearing thousands of cards and their history stays fast")
        func largeLibrary() async throws {
            let store = try SwiftDataSuite.makeStore()
            let deck = Deck(title: "Big", createdAt: now)
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            let cards = (0..<Self.cardCount).map { index in
                Card(
                    deckID: deck.id,
                    content: .multipleChoice(prompt: "Q\(index)", options: options, correctOptionID: options[0].id),
                    createdAt: now)
            }
            var events: [ReviewEvent] = []
            var states: [UUID: MemoryState] = [:]
            for card in cards {
                for review in 0..<Self.reviewsPerCard {
                    let reviewedAt = now.addingTimeInterval(-Double(Self.reviewsPerCard - review) * 20 * 86_400)
                    events.append(
                        ReviewEvent(
                            cardID: card.id, deckID: deck.id, reviewedAt: reviewedAt, mode: .session,
                            outcome: .correct, rating: .good, responseTime: 8, selectedOptionID: options[0].id))
                }
                states[card.id] = MemoryState(stability: 10, difficulty: 5, lastReviewedAt: now, dueAt: now)
            }

            try await store.save(deck)
            var timings: [String: Double] = [:]
            timings["save cards"] = try await seconds { for card in cards { try await store.save(card) } }
            timings["restore history"] = try await seconds { try await store.restore(events: events, states: states) }
            var loadedCards = 0
            var counted = 0
            var loadedStates = 0
            var loadedEvents = 0
            timings["load cards"] = try await seconds { loadedCards = try await store.cards(deckID: deck.id).count }
            timings["card counts"] = try await seconds { counted = try await store.cardCounts()[deck.id] ?? 0 }
            timings["load states"] = try await seconds { loadedStates = try await store.memoryStates().count }
            timings["load events"] = try await seconds { loadedEvents = try await store.events(deckID: deck.id).count }
            #expect([loadedCards, counted, loadedStates] == Array(repeating: Self.cardCount, count: 3))
            #expect(loadedEvents == Self.cardCount * Self.reviewsPerCard)
            var repair = SyncRepair()
            timings["repair after sync"] = try await seconds {
                repair = try await SyncRepairer(modelContainer: store.modelContainer).repair()
            }
            #expect(repair == SyncRepair())
            timings["purge deck"] = try await seconds { try await store.purge(id: deck.id) }

            for (name, time) in timings { #expect(time < 20, "\(name) took \(time) seconds") }
        }
    }
}
