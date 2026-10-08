import Domain
import Foundation
import Scheduling
import Testing

/// Expected values were produced by the reference implementation, py-fsrs (FSRS-6, commit 9446cb0),
/// with learning steps and fuzzing disabled and every other setting at its default.
@Suite("FSRS")
struct FSRSTests {
    struct Step: Sendable {
        let rating: Rating
        let atHours: Double
        let stability: Double
        let difficulty: Double
        let intervalDays: Int

        init(_ rating: Rating, atHours: Double, stability: Double, difficulty: Double, intervalDays: Int) {
            self.rating = rating
            self.atHours = atHours
            self.stability = stability
            self.difficulty = difficulty
            self.intervalDays = intervalDays
        }
    }

    struct Scenario: Sendable, CustomTestStringConvertible {
        let name: String
        let steps: [Step]
        var testDescription: String { name }
    }

    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static let scenarios = [
        Scenario(
            name: "first review again",
            steps: [
                .init(.again, atHours: 0.0, stability: 0.212, difficulty: 6.4133, intervalDays: 1)
            ]
        ),
        Scenario(
            name: "first review hard",
            steps: [
                .init(.hard, atHours: 0.0, stability: 1.2931, difficulty: 5.1121707056, intervalDays: 1)
            ]
        ),
        Scenario(
            name: "first review good",
            steps: [
                .init(.good, atHours: 0.0, stability: 2.3065, difficulty: 2.11810397046, intervalDays: 2)
            ]
        ),
        Scenario(
            name: "first review easy",
            steps: [
                .init(.easy, atHours: 0.0, stability: 8.2956, difficulty: 1.0, intervalDays: 8)
            ]
        ),
        Scenario(
            name: "on-time good streak",
            steps: [
                .init(.good, atHours: 0.0, stability: 2.3065, difficulty: 2.11810397046, intervalDays: 2),
                .init(
                    .good, atHours: 48.0, stability: 10.9643323358, difficulty: 2.11121423579, intervalDays: 11
                ),
                .init(
                    .good, atHours: 312.0, stability: 46.2802172876, difficulty: 2.10433139085,
                    intervalDays: 46),
                .init(
                    .good, atHours: 1416.0, stability: 162.862201639, difficulty: 2.09745542875,
                    intervalDays: 163),
                .init(
                    .good, atHours: 5328.0, stability: 497.4471936, difficulty: 2.09058634262,
                    intervalDays: 497),
                .init(
                    .good, atHours: 17256.0, stability: 1345.52877754259, difficulty: 2.08372412557,
                    intervalDays: 1346),
            ]
        ),
        Scenario(
            name: "lapse and recovery",
            steps: [
                .init(.good, atHours: 0.0, stability: 2.3065, difficulty: 2.11810397046, intervalDays: 2),
                .init(
                    .good, atHours: 48.0, stability: 10.9643323358, difficulty: 2.11121423579, intervalDays: 11
                ),
                .init(
                    .again, atHours: 312.0, stability: 1.53833723588, difficulty: 7.39223813234,
                    intervalDays: 2),
                .init(
                    .good, atHours: 360.0, stability: 4.87626013407, difficulty: 7.38007426351, intervalDays: 5),
                .init(
                    .hard, atHours: 480.0, stability: 9.34792499113, difficulty: 8.24599957687, intervalDays: 9),
                .init(
                    .easy, atHours: 696.0, stability: 26.7678596803, difficulty: 7.64512274118, intervalDays: 27),
            ]
        ),
        Scenario(
            name: "late review (10 days after due)",
            steps: [
                .init(.good, atHours: 0, stability: 2.3065, difficulty: 2.11810397046, intervalDays: 2),
                .init(
                    .good, atHours: 288.0, stability: 27.0781758521, difficulty: 2.11121423579, intervalDays: 27
                ),
            ]
        ),
        Scenario(
            name: "same-day reviews",
            steps: [
                .init(.good, atHours: 0.0, stability: 2.3065, difficulty: 2.11810397046, intervalDays: 2),
                .init(.good, atHours: 2.0, stability: 2.3065, difficulty: 2.11121423579, intervalDays: 2),
                .init(
                    .again, atHours: 3.0, stability: 0.775083982856, difficulty: 7.39223813234, intervalDays: 1),
                .init(
                    .hard, atHours: 6.0, stability: 0.775083982856, difficulty: 8.25407451984, intervalDays: 1),
                .init(
                    .good, atHours: 11.0, stability: 0.828164800047, difficulty: 8.24104881462, intervalDays: 1),
            ]
        ),
    ]

    @Test("matches the reference implementation review by review", arguments: scenarios)
    func matchesReference(scenario: Scenario) {
        let fsrs = FSRS()
        var state: MemoryState?
        for step in scenario.steps {
            let reviewedAt = Self.start.addingTimeInterval(step.atHours * 3600)
            let next = fsrs.review(state, rating: step.rating, at: reviewedAt)
            #expect(abs(next.stability - step.stability) < 1e-9)
            #expect(abs(next.difficulty - step.difficulty) < 1e-9)
            #expect(Int(next.dueAt.timeIntervalSince(reviewedAt) / 86_400) == step.intervalDays)
            #expect(next.lastReviewedAt == reviewedAt)
            state = next
        }
    }

    @Test(
        "retrievability matches the reference implementation",
        arguments: [
            (2.3065, 0, 1.0),
            (2.3065, 1, 0.946847499383),
            (2.3065, 5, 0.838861426815),
            (2.3065, 10, 0.774366916761),
            (2.3065, 30, 0.667526333873),
            (10.0, 0, 1.0),
            (10.0, 1, 0.985682408778),
            (10.0, 5, 0.940344288893),
            (10.0, 10, 0.9),
            (10.0, 30, 0.809388103573),
        ])
    func retrievabilityMatchesReference(stability: Double, elapsedDays: Int, expected: Double) {
        let state = MemoryState(
            stability: stability, difficulty: 5, lastReviewedAt: Self.start, dueAt: Self.start)
        let date = Self.start.addingTimeInterval(Double(elapsedDays) * 86_400 + 7 * 3600)
        #expect(abs(FSRS().retrievability(of: state, at: date) - expected) < 1e-9)
    }

    @Test("retrievability is 90% when elapsed days equal stability")
    func ninetyPercentAtStability() {
        let state = MemoryState(stability: 10, difficulty: 5, lastReviewedAt: Self.start, dueAt: Self.start)
        let date = Self.start.addingTimeInterval(10 * 86_400)
        #expect(abs(FSRS().retrievability(of: state, at: date) - 0.9) < 1e-9)
    }

    @Test("a review made before the previous review date is treated as same-day, not as time travel")
    func reviewBeforeLastReview() {
        let fsrs = FSRS()
        let first = fsrs.review(nil, rating: .good, at: Self.start)
        let earlier = fsrs.review(first, rating: .good, at: Self.start.addingTimeInterval(-3600))
        #expect(earlier.stability == first.stability)
    }

    @Test("a damaged previous state is treated as a first review instead of crashing")
    func damagedStateIsFirstReview() {
        let fsrs = FSRS()
        let later = Self.start.addingTimeInterval(3 * 86_400)
        for stability in [0, -1, .infinity, .nan] as [Double] {
            let damaged = MemoryState(
                stability: stability, difficulty: 5, lastReviewedAt: Self.start, dueAt: Self.start)
            #expect(fsrs.review(damaged, rating: .good, at: later) == fsrs.review(nil, rating: .good, at: later))
            #expect(fsrs.retrievability(of: damaged, at: later) == 0)
        }
    }

    @Test("an enormous but valid stability gives the longest interval instead of overflowing")
    func hugeStability() {
        let huge = MemoryState(stability: 1e300, difficulty: 5, lastReviewedAt: Self.start, dueAt: Self.start)
        let next = FSRS().review(huge, rating: .good, at: Self.start.addingTimeInterval(86_400))
        #expect(Int(next.dueAt.timeIntervalSince(Self.start.addingTimeInterval(86_400)) / 86_400) == 36_500)
    }

    @Test("a higher desired retention gives shorter intervals")
    func retentionShortensIntervals() {
        let relaxed = FSRS(desiredRetention: 0.8).review(nil, rating: .easy, at: Self.start)
        let strict = FSRS(desiredRetention: 0.95).review(nil, rating: .easy, at: Self.start)
        #expect(strict.dueAt < relaxed.dueAt)
    }

    @Test("replaying the same reviews always rebuilds the same state")
    func replayIsDeterministic() {
        let fsrs = FSRS()
        let ratings: [Rating] = [.good, .good, .again, .good, .hard, .easy]
        func replay() -> MemoryState? {
            var state: MemoryState?
            var date = Self.start
            for rating in ratings {
                state = fsrs.review(state, rating: rating, at: date)
                date = state?.dueAt ?? date
            }
            return state
        }
        #expect(replay() == replay())
    }

    @Test("replaying a card's reviews, in any order, gives the state reviewing them one by one gave")
    func replayMatchesReviewByReview() throws {
        let fsrs = FSRS()
        let calendar = Calendar(identifier: .gregorian)
        let examDate = Self.start.addingTimeInterval(30 * 86_400)
        let cardID = UUID()
        var state: MemoryState?
        var reviews: [ReviewEvent] = []
        var date = Self.start
        for rating in [Rating.good, .again, .good, .easy] {
            state = fsrs.review(state, rating: rating, at: date, examDate: examDate, calendar: calendar)
            reviews.append(
                ReviewEvent(
                    cardID: cardID, deckID: UUID(), reviewedAt: date, mode: .session, outcome: .correct,
                    rating: rating, responseTime: 5, selectedOptionID: nil))
            date = try #require(state).dueAt
        }

        #expect(fsrs.replay(reviews.reversed(), examDate: examDate, calendar: calendar) == state)
        #expect(fsrs.replay([], examDate: nil) == nil)
    }
}
