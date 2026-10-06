import Domain
import Foundation
import Testing

@testable import Scheduling

@Suite("DeckActivity")
struct DeckActivityTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func review(daysAgo: Double, outcome: ReviewOutcome = .correct) -> ReviewEvent {
        ReviewEvent(
            cardID: UUID(), deckID: UUID(), reviewedAt: now.addingTimeInterval(-daysAgo * 86_400), mode: .session,
            outcome: outcome, rating: outcome == .correct ? .good : .again, responseTime: 5, selectedOptionID: nil)
    }

    private func activity(
        events: [ReviewEvent] = [], cards: [Card] = [], states: [UUID: MemoryState] = [:]
    ) -> DeckActivity {
        DeckActivity.evaluate(
            cards: cards, states: states, events: events, now: now, historyDays: 10, forecastDays: 5, calendar: utc)
    }

    private func card(suspended: Bool = false) -> Card {
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        return Card(
            deckID: UUID(), content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
            suspended: suspended, createdAt: now)
    }

    private func due(inDays days: Double) -> MemoryState {
        MemoryState(stability: 5, difficulty: 5, lastReviewedAt: now, dueAt: now.addingTimeInterval(days * 86_400))
    }

    @Test("history covers every day up to today, with days without reviews counted as empty")
    func history() {
        let result = activity(events: [review(daysAgo: 0), review(daysAgo: 0, outcome: .incorrect), review(daysAgo: 3)])
        #expect(result.history.count == 10)
        #expect(result.history.last?.reviews == 2)
        #expect(result.history.last?.accuracy == 0.5)
        #expect(result.history[6].reviews == 1)
        #expect(result.history[5].reviews == 0)
        #expect(result.history[5].accuracy == nil)
    }

    @Test("the streak counts consecutive days, and a day not yet studied does not break it")
    func streak() {
        #expect(activity().streak == 0)
        #expect(
            activity(events: [review(daysAgo: 0), review(daysAgo: 1), review(daysAgo: 2), review(daysAgo: 4)]).streak
                == 3)
        #expect(activity(events: [review(daysAgo: 1), review(daysAgo: 2)]).streak == 2)
        #expect(activity(events: [review(daysAgo: 2), review(daysAgo: 3)]).streak == 0)
        let longer = (0..<120).map { review(daysAgo: Double($0)) }
        #expect(activity(events: longer).streak == 120, "longer than the calendar's history")
    }

    @Test("the forecast counts cards by due day, with overdue cards today and suspended cards left out")
    func forecast() {
        let cards = [card(), card(), card(), card(), card(suspended: true), card()]
        let states = [
            cards[0].id: due(inDays: -3), cards[1].id: due(inDays: 0), cards[2].id: due(inDays: 2),
            cards[3].id: due(inDays: 30), cards[4].id: due(inDays: 1),
        ]
        let result = activity(cards: cards, states: states)
        #expect(result.forecast.map(\.due) == [2, 0, 1, 0, 0])
    }
}
