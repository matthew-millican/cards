import Domain
import Foundation
import Scheduling
import Testing

@Suite("StudyQueue")
struct StudyQueueTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let deckID = UUID()

    private func card(_ name: String, createdDaysAgo: Double = 0, suspended: Bool = false) -> Card {
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        return Card(
            deckID: deckID,
            content: .multipleChoice(prompt: name, options: options, correctOptionID: options[0].id),
            suspended: suspended, createdAt: now.addingTimeInterval(-createdDaysAgo * 86_400))
    }

    /// A card last reviewed `reviewedDaysAgo` days ago that is due `dueInDays` days from now.
    private func state(stability: Double = 10, reviewedDaysAgo: Double, dueInDays: Double) -> MemoryState {
        MemoryState(
            stability: stability, difficulty: 5, lastReviewedAt: now.addingTimeInterval(-reviewedDaysAgo * 86_400),
            dueAt: now.addingTimeInterval(dueInDays * 86_400))
    }

    private typealias States = [UUID: MemoryState]

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func build(_ cards: [Card], _ states: States, limit: Int = 50, newLimit: Int = 50) -> [String] {
        StudyQueue.build(cards: cards, states: states, at: now, limit: limit, newCardLimit: newLimit, calendar: utc)
            .map { $0.content.prompt }
    }

    @Test("cards that are not yet due are left out")
    func skipsCardsNotDue() {
        let due = card("due")
        let later = card("later")
        let states = [
            due.id: state(reviewedDaysAgo: 5, dueInDays: -1),
            later.id: state(reviewedDaysAgo: 1, dueInDays: 4),
        ]
        #expect(build([due, later], states) == ["due"])
    }

    @Test("a card due later today is studied today, and one due tomorrow is not")
    func dueByDay() {
        let laterToday = card("later today")
        let tomorrow = card("tomorrow")
        // `now` is 08:00 UTC: three hours on is still today, twenty hours on is tomorrow.
        let states = [
            laterToday.id: state(reviewedDaysAgo: 1, dueInDays: 3.0 / 24),
            tomorrow.id: state(reviewedDaysAgo: 1, dueInDays: 20.0 / 24),
        ]
        #expect(build([laterToday, tomorrow], states) == ["later today"])
    }

    @Test("due cards come lowest recall first")
    func mostForgottenFirst() {
        let recent = card("recent")
        let forgotten = card("forgotten")
        let states = [
            recent.id: state(reviewedDaysAgo: 5, dueInDays: -0.1),
            forgotten.id: state(reviewedDaysAgo: 50, dueInDays: -40),
        ]
        #expect(build([recent, forgotten], states) == ["forgotten", "recent"])
    }

    @Test("equal recall is broken by the earlier due date")
    func tieBreakByDueDate() {
        let later = card("later")
        let earlier = card("earlier")
        let states = [
            later.id: state(reviewedDaysAgo: 10, dueInDays: -1),
            earlier.id: state(reviewedDaysAgo: 10, dueInDays: -2),
        ]
        #expect(build([later, earlier], states) == ["earlier", "later"])
    }

    @Test("new cards follow due cards, oldest first, up to the new-card limit")
    func newCardsAfterDue() {
        let due = card("due")
        let oldest = card("oldest", createdDaysAgo: 3)
        let middle = card("middle", createdDaysAgo: 2)
        let newest = card("newest", createdDaysAgo: 1)
        let states = [due.id: state(reviewedDaysAgo: 5, dueInDays: -1)]
        #expect(build([newest, due, oldest, middle], states, newLimit: 2) == ["due", "oldest", "middle"])
    }

    @Test("suspended cards are never included")
    func skipsSuspended() {
        let suspendedDue = card("suspended due", suspended: true)
        let suspendedNew = card("suspended new", suspended: true)
        let states = [suspendedDue.id: state(reviewedDaysAgo: 5, dueInDays: -1)]
        #expect(build([suspendedDue, suspendedNew], states).isEmpty)
    }

    @Test("the session size limit applies to the whole queue")
    func limitApplies() {
        let first = card("first")
        let second = card("second")
        let fresh = card("fresh")
        let states = [
            first.id: state(reviewedDaysAgo: 30, dueInDays: -20),
            second.id: state(reviewedDaysAgo: 10, dueInDays: -1),
        ]
        #expect(build([first, second, fresh], states, limit: 2) == ["first", "second"])
    }

    @Test("with nothing due and no new cards the queue is empty")
    func emptyQueue() {
        #expect(build([], [:]).isEmpty)
        let later = card("later")
        #expect(build([later], [later.id: state(reviewedDaysAgo: 1, dueInDays: 5)]).isEmpty)
    }

    @Test("ready counts due cards and new cards up to the limit, and leaves out suspended and later cards")
    func ready() {
        let due = card("due")
        let later = card("later")
        let new = (1...3).map { card("new \($0)") }
        let suspended = card("suspended", suspended: true)
        let states = [
            due.id: state(reviewedDaysAgo: 5, dueInDays: -1),
            later.id: state(reviewedDaysAgo: 1, dueInDays: 4),
        ]
        let ready = StudyQueue.ready(
            cards: [due, later, suspended] + new, states: states, at: now, newCardLimit: 2, calendar: utc)
        #expect(ready == StudyQueue.Ready(due: 1, new: 2))
        #expect(ready.total == 3)
        #expect(build([due, later, suspended] + new, states, newLimit: 2).count == ready.total)
    }
}
