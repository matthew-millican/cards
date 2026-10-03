import Domain
import Foundation
import Testing

@testable import Scheduling

@Suite("Exam scheduling")
struct ExamPlanTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func exam(inDays days: Int) -> Date { now.addingTimeInterval(Double(days) * 86_400) }

    private func plan(inDays days: Int) -> ExamPlan? { ExamPlan(examDate: exam(inDays: days), now: now, calendar: utc) }

    @Test("there is no plan without an exam date, or once the exam has passed")
    func noPlan() {
        #expect(ExamPlan(examDate: nil, now: now, calendar: utc) == nil)
        #expect(plan(inDays: -1) == nil)
        #expect(plan(inDays: 0)?.daysRemaining == 0)
    }

    @Test("the target recall rises from the normal level to 95% over the last 30 days")
    func retentionNudge() throws {
        #expect(try #require(plan(inDays: 90)).desiredRetention(base: 0.9) == 0.9)
        #expect(try #require(plan(inDays: 0)).desiredRetention(base: 0.9) == ExamPlan.examRetention)
        let half = try #require(plan(inDays: 15)).desiredRetention(base: 0.9)
        #expect(abs(half - 0.925) < 1e-9)
    }

    @Test("a review is never put off for more than 70% of the time left, and at least a day")
    func intervalCap() throws {
        #expect(try #require(plan(inDays: 100)).maxIntervalDays == 70)
        #expect(try #require(plan(inDays: 10)).maxIntervalDays == 7)
        #expect(try #require(plan(inDays: 1)).maxIntervalDays == 1)
        #expect(try #require(plan(inDays: 0)).maxIntervalDays == 1)
    }

    @Test("new cards are paced to be started early enough to be reviewed three times")
    func pacing() throws {
        #expect(try #require(plan(inDays: 20)).newCardsPerDay(notStarted: 40) == 4)
        #expect(try #require(plan(inDays: 20)).newCardsPerDay(notStarted: 0) == 0)
        #expect(try #require(plan(inDays: 5)).newCardsPerDay(notStarted: 40) == 40)
    }

    @Test("a session's new cards add up the pace of each deck with an exam")
    func newCardsNeeded() {
        let withExam = Deck(title: "Exam", examDate: exam(inDays: 20), createdAt: now)
        let without = Deck(title: "No exam", createdAt: now)
        func card(_ deck: Deck, suspended: Bool = false) -> Card {
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            return Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
                suspended: suspended, createdAt: now)
        }
        let cards =
            (0..<40).map { _ in card(withExam) } + [card(withExam, suspended: true)]
            + (0..<30).map { _ in card(without) }
        let needed = ExamPlan.newCardsNeeded(
            decks: [withExam, without], cards: cards, states: [:], now: now, calendar: utc)
        #expect(needed == 4)
    }

    @Test("FSRS holds a review back before the exam, and is unchanged without an upcoming exam")
    func fsrsWithExam() {
        let fsrs = FSRS()
        let settled = MemoryState(stability: 200, difficulty: 5, lastReviewedAt: now, dueAt: now)
        let normal = fsrs.review(settled, rating: .good, at: now.addingTimeInterval(86_400))
        let capped = fsrs.review(
            settled, rating: .good, at: now.addingTimeInterval(86_400), examDate: exam(inDays: 20), calendar: utc)
        let passed = fsrs.review(
            settled, rating: .good, at: now.addingTimeInterval(86_400), examDate: exam(inDays: -5), calendar: utc)

        #expect(capped.dueAt.timeIntervalSince(capped.lastReviewedAt) <= 14 * 86_400)
        #expect(normal.dueAt.timeIntervalSince(normal.lastReviewedAt) > 30 * 86_400)
        #expect(passed == normal)
    }

    @Test("a deck falls behind when too many cards remain unstarted for the time left")
    func outlook() throws {
        let deck = Deck(title: "Exam", examDate: exam(inDays: 30), createdAt: now)
        func card() -> Card {
            let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
            return Card(
                deckID: deck.id,
                content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
                createdAt: now)
        }
        let few = (0..<20).map { _ in card() }
        let many = (0..<400).map { _ in card() }
        let onTrack = try #require(ExamOutlook.evaluate(deck: deck, cards: few, states: [:], now: now, calendar: utc))
        let behind = try #require(ExamOutlook.evaluate(deck: deck, cards: many, states: [:], now: now, calendar: utc))
        #expect(onTrack.isOnTrack)
        #expect(onTrack.predictedRecall == nil)
        #expect(onTrack.newCardsPerDay == 1)
        #expect(!behind.isOnTrack)
        #expect(
            ExamOutlook.evaluate(deck: Deck(title: "None", createdAt: now), cards: few, states: [:], now: now) == nil)
    }

    @Test("with reviews done on time the expected recall on exam day is high")
    func predictedRecall() throws {
        let deck = Deck(title: "Exam", examDate: exam(inDays: 30), createdAt: now)
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        let card = Card(
            deckID: deck.id, content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
            createdAt: now)
        let state = MemoryState(stability: 5, difficulty: 5, lastReviewedAt: now, dueAt: exam(inDays: 3))
        let outlook = try #require(
            ExamOutlook.evaluate(deck: deck, cards: [card], states: [card.id: state], now: now, calendar: utc))
        let recall = try #require(outlook.predictedRecall)
        #expect(recall > 0.85 && recall <= 1)
        #expect(outlook.notStarted == 0)
    }
}
