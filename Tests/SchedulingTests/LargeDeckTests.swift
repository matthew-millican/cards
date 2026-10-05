import Domain
import Foundation
import Testing

@testable import Scheduling

/// A deck of 5,000 cards with a year of history (60,000 reviews) must still be quick to work with. Each of these
/// took under a quarter of a second on a development Mac. The limits are generous, so these
/// fail only if something becomes far slower, not because of a busy machine.
@Suite("Large deck performance")
struct LargeDeckTests {
    private static let cardCount = 5_000
    private static let reviewsPerCard = 12
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Library {
        let deck: Deck
        let cards: [Card]
        let states: [UUID: MemoryState]
        let events: [ReviewEvent]
    }

    private func makeLibrary() -> Library {
        let outcomes = (0..<20).map { LearningOutcome(text: "Outcome \($0)") }
        let deck = Deck(title: "Big", outcomes: outcomes, examDate: now.addingTimeInterval(30 * 86_400), createdAt: now)
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        var cards: [Card] = []
        var states: [UUID: MemoryState] = [:]
        var events: [ReviewEvent] = []
        for index in 0..<Self.cardCount {
            let card = Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q\(index)", options: options, correctOptionID: options[0].id),
                outcomeIDs: [outcomes[index % outcomes.count].id], createdAt: now.addingTimeInterval(-400 * 86_400))
            cards.append(card)
            for review in 0..<Self.reviewsPerCard {
                let daysAgo = Double(Self.reviewsPerCard - review) * 20
                let outcome: ReviewOutcome = (index + review) % 4 == 0 ? .incorrect : .correct
                events.append(
                    ReviewEvent(
                        cardID: card.id, deckID: deck.id, reviewedAt: now.addingTimeInterval(-daysAgo * 86_400),
                        mode: .session, outcome: outcome, rating: outcome.rating(responseTime: 8), responseTime: 8,
                        selectedOptionID: outcome == .incorrect ? options[1].id : options[0].id))
            }
            states[card.id] = MemoryState(
                stability: Double(5 + index % 60), difficulty: 5, lastReviewedAt: now.addingTimeInterval(-10 * 86_400),
                dueAt: now.addingTimeInterval(Double(index % 30 - 10) * 86_400))
        }
        return Library(deck: deck, cards: cards, states: states, events: events)
    }

    private func seconds(_ work: () -> Void) -> Double {
        let elapsed = ContinuousClock().measure(work)
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }

    @Test("building a session queue, judging progress, finding problem cards and the activity charts are all quick")
    func analyses() {
        let library = makeLibrary()
        let queue = seconds {
            _ = StudyQueue.build(
                cards: library.cards, states: library.states, at: now, limit: 50, newCardLimit: 10)
        }
        let progress = seconds {
            _ = DeckProgress.evaluate(
                deck: library.deck, cards: library.cards, states: library.states, events: library.events, now: now)
        }
        let health = seconds { _ = CardHealth.flagged(cards: library.cards, events: library.events) }
        let activity = seconds {
            _ = DeckActivity.evaluate(
                cards: library.cards, states: library.states, events: library.events, now: now)
        }
        let outlook = seconds {
            _ = ExamOutlook.evaluate(deck: library.deck, cards: library.cards, states: library.states, now: now)
        }
        for time in [queue, progress, health, activity, outlook] { #expect(time < 2) }
    }
}
