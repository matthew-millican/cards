import Domain
import Foundation
import Testing

@testable import Scheduling

@Suite("DeckProgress")
struct DeckProgressTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private let first = LearningOutcome(text: "First")
    private let second = LearningOutcome(text: "Second")

    private func deck(_ outcomes: [LearningOutcome]) -> Deck {
        Deck(title: "Deck", outcomes: outcomes, createdAt: .now)
    }

    private func card(_ deck: Deck, outcomes: [LearningOutcome], suspended: Bool = false) -> Card {
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        return Card(
            deckID: deck.id, content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
            outcomeIDs: outcomes.map(\.id), suspended: suspended, createdAt: now)
    }

    /// A card last reviewed `daysAgo` days ago.
    private func state(stability: Double = 60, daysAgo: Double = 1) -> MemoryState {
        let reviewed = now.addingTimeInterval(-daysAgo * 86_400)
        return MemoryState(stability: stability, difficulty: 5, lastReviewedAt: reviewed, dueAt: now)
    }

    private func review(
        _ card: Card, daysAgo: Double, rating: Rating = .good, mode: ReviewMode = .session
    ) -> ReviewEvent {
        ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: now.addingTimeInterval(-daysAgo * 86_400), mode: mode,
            outcome: rating == .again ? .incorrect : .correct, rating: rating, responseTime: 5, selectedOptionID: nil)
    }

    /// A deck that meets every limit: three well-known cards for each of two outcomes.
    private struct Learnt {
        let deck: Deck
        var cards: [Card]
        var states: [UUID: MemoryState]
        var events: [ReviewEvent]
    }

    private func learntDeck() -> Learnt {
        let deck = deck([first, second])
        let cards = [first, first, first, second, second, second].map { card(deck, outcomes: [$0]) }
        let states = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, state()) })
        let events = cards.flatMap { [review($0, daysAgo: 9), review($0, daysAgo: 5), review($0, daysAgo: 1)] }
        return Learnt(deck: deck, cards: cards, states: states, events: events)
    }

    private func progress(_ setup: Learnt) -> DeckProgress {
        DeckProgress.evaluate(
            deck: setup.deck, cards: setup.cards, states: setup.states, events: setup.events, now: now, calendar: utc)
    }

    @Test("a deck that meets every limit is learnt")
    func learnt() {
        let result = progress(learntDeck())
        #expect(result.isLearnt)
        #expect(result.outcomes.map(\.cardCount) == [3, 3])
        #expect(result.outcomes.allSatisfy { ($0.recall ?? 0) > 0.9 })
    }

    @Test("an outcome with too few cards stops the deck being learnt")
    func tooFewCards() {
        var setup = learntDeck()
        setup.cards.removeLast()
        let result = progress(setup)
        #expect(!result.hasEnoughCards)
        #expect(!result.isLearnt)
        #expect(result.outcomes.map(\.cardCount) == [3, 2])
    }

    @Test("cards that are no longer likely to be recalled fail the retention limit")
    func forgotten() {
        var setup = learntDeck()
        for id in setup.states.keys { setup.states[id] = state(stability: 30, daysAgo: 60) }
        let result = progress(setup)
        #expect(!result.isRemembered)
        #expect(!result.isLearnt)
    }

    @Test("cards that have not survived long gaps fail the durability limit")
    func notDurable() {
        var setup = learntDeck()
        for id in setup.states.keys { setup.states[id] = state(stability: 10) }
        #expect(!progress(setup).isDurable)
    }

    @Test("a card never reviewed counts as zero for its outcome")
    func unreviewedCard() throws {
        var setup = learntDeck()
        setup.states[setup.cards[0].id] = nil
        let outcome = try #require(progress(setup).outcomes.first)
        #expect(try #require(outcome.recall) < 0.7)
    }

    @Test("evidence needs enough session reviews, on different days, with no recent lapse")
    func evidence() {
        let setup = learntDeck()
        let target = setup.cards[0]

        func evidence(replacing reviews: [ReviewEvent]) -> Bool {
            var changed = setup
            changed.events = setup.events.filter { $0.cardID != target.id } + reviews
            return progress(changed).hasEvidence
        }

        #expect(!evidence(replacing: [review(target, daysAgo: 5), review(target, daysAgo: 1)]))
        #expect(
            !evidence(replacing: [review(target, daysAgo: 1), review(target, daysAgo: 1), review(target, daysAgo: 1)]))
        #expect(
            !evidence(replacing: [
                review(target, daysAgo: 9), review(target, daysAgo: 5), review(target, daysAgo: 1, rating: .again),
            ]))
        #expect(
            !evidence(replacing: [
                review(target, daysAgo: 9, mode: .ambient), review(target, daysAgo: 5, mode: .ambient),
                review(target, daysAgo: 1, mode: .ambient),
            ]))
        #expect(
            evidence(replacing: [
                review(target, daysAgo: 9, rating: .again), review(target, daysAgo: 5), review(target, daysAgo: 1),
            ]))
    }

    @Test("suspended cards are ignored")
    func suspended() {
        var setup = learntDeck()
        let extra = card(setup.deck, outcomes: [first], suspended: true)
        setup.cards.append(extra)
        #expect(progress(setup).isLearnt)
        #expect(progress(setup).outcomes.map(\.cardCount) == [3, 3])
    }

    @Test("a deck with no outcomes is judged as a whole")
    func noOutcomes() {
        let deck = deck([])
        let cards = (0..<3).map { _ in card(deck, outcomes: []) }
        let states = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, state()) })
        let events = cards.flatMap { [review($0, daysAgo: 9), review($0, daysAgo: 5), review($0, daysAgo: 1)] }
        let result = DeckProgress.evaluate(
            deck: deck, cards: cards, states: states, events: events, now: now, calendar: utc)
        #expect(result.isLearnt)
        #expect(result.outcomes.isEmpty)
    }

    @Test("an empty deck is not learnt")
    func empty() {
        let deck = deck([])
        let result = DeckProgress.evaluate(deck: deck, cards: [], states: [:], events: [], now: now, calendar: utc)
        #expect(!result.isLearnt)
    }

    // MARK: A failed card does not count as remembered

    private func review(_ card: Card, daysAgo: Double, outcome: ReviewOutcome, mode: ReviewMode = .session)
        -> ReviewEvent
    {
        ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: now.addingTimeInterval(-daysAgo * 86_400), mode: mode,
            outcome: outcome, rating: outcome == .correct ? .good : .again, responseTime: 5, selectedOptionID: nil)
    }

    /// One outcome with two cards, each last reviewed an hour ago, the first with `events`.
    private func recall(_ events: (Card) -> [ReviewEvent]) -> Double {
        let deck = deck([first])
        let cards = [card(deck, outcomes: [first]), card(deck, outcomes: [first])]
        let states = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, state(daysAgo: 0.04)) })
        let result = DeckProgress.evaluate(
            deck: deck, cards: cards, states: states, events: events(cards[0]), now: now, calendar: utc)
        return result.outcomes[0].recall ?? -1
    }

    @Test("a card whose only review was wrong, or \"I don't know\", counts as 0%")
    func failedCardCountsAsNothing() {
        let remembered = recall { [review($0, daysAgo: 0.04, outcome: .correct)] }
        #expect(recall { [review($0, daysAgo: 0.04, outcome: .incorrect)] } < remembered / 2 + 0.01)
        #expect(recall { [review($0, daysAgo: 0.04, outcome: .dontKnow)] } < remembered / 2 + 0.01)
    }

    @Test("the latest review decides: a correct one after a wrong one counts again, and the reverse")
    func latestReviewDecides() {
        let allRemembered = recall { [review($0, daysAgo: 0.04, outcome: .correct)] }
        let recovered = recall {
            [review($0, daysAgo: 2, outcome: .dontKnow), review($0, daysAgo: 0.04, outcome: .correct)]
        }
        let lapsed = recall {
            [review($0, daysAgo: 2, outcome: .correct), review($0, daysAgo: 0.04, outcome: .incorrect)]
        }
        #expect(recovered == allRemembered)
        #expect(lapsed < allRemembered)
    }

    @Test("an ambient review decides in the same way as a session's")
    func ambientReviewDecides() {
        let session = recall { [review($0, daysAgo: 0.04, outcome: .incorrect)] }
        #expect(recall { [review($0, daysAgo: 0.04, outcome: .incorrect, mode: .ambient)] } == session)
    }

    @Test("a card with a schedule but no reviews counts as before, and one never reviewed as 0%")
    func noReviews() {
        let deck = deck([first])
        let scheduled = card(deck, outcomes: [first])
        let never = card(deck, outcomes: [first])
        let result = DeckProgress.evaluate(
            deck: deck, cards: [scheduled, never], states: [scheduled.id: state(daysAgo: 0.04)], events: [], now: now,
            calendar: utc)
        let bothScheduled = recall { _ in [] }
        #expect(bothScheduled > 0.9)
        #expect(result.outcomes[0].recall == bothScheduled / 2)
    }

    @Test("a deck whose only unremembered card was failed is not remembered, so not learnt")
    func failedCardBlocksLearnt() {
        var setup = learntDeck()
        let failed = setup.cards[0]
        setup.events.append(review(failed, daysAgo: 0.5, outcome: .incorrect))
        let result = progress(setup)
        #expect(!result.isRemembered)
        #expect(!result.isLearnt)
    }
}
