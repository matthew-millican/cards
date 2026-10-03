public import Domain
public import Foundation

/// How scheduling adapts to a deck's exam date (guideline §4.3a): reviews are held to a fixed share of the time
/// left, aim higher as the exam nears, and new cards are introduced early enough to be reviewed several times.
public struct ExamPlan: Equatable, Sendable {
    /// Within this many days of the exam, the target recall rises from the normal level towards `examRetention`.
    public static let nudgeWindowDays = 30
    public static let examRetention = 0.95
    /// No review is put off for more than this share of the time left.
    public static let intervalShareOfTimeLeft = 0.7
    /// A card needs about this long, from first sight, to be reviewed three times.
    public static let daysNeededForThreeReviews = 10
    public static let comfortableNewCardsPerDay = 10

    /// Whole days left, 0 on the day of the exam.
    public let daysRemaining: Int

    /// Nil when there is no exam date, or it has passed: scheduling is then normal.
    public init?(examDate: Date?, now: Date, calendar: Calendar = .current) {
        guard let examDate,
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: examDate)
            ).day, days >= 0
        else { return nil }
        daysRemaining = days
    }

    /// The target recall for the next review: `base` far from the exam, rising to `examRetention` on the day.
    public func desiredRetention(base: Double) -> Double {
        let closeness = 1 - min(Double(daysRemaining) / Double(Self.nudgeWindowDays), 1)
        return base + (Self.examRetention - base) * closeness
    }

    public var maxIntervalDays: Int {
        max(1, Int(Double(daysRemaining) * Self.intervalShareOfTimeLeft))
    }

    /// New cards to start each day for all `notStarted` cards to be started with time to review them.
    public func newCardsPerDay(notStarted: Int) -> Int {
        let daysToIntroduce = max(1, daysRemaining - Self.daysNeededForThreeReviews)
        return (notStarted + daysToIntroduce - 1) / daysToIntroduce
    }

    /// How many new cards a session should introduce for the decks with exams to stay on pace.
    public static func newCardsNeeded(
        decks: [Deck], cards: [Card], states: [UUID: MemoryState], now: Date, calendar: Calendar = .current
    ) -> Int {
        decks.reduce(0) { total, deck in
            guard let plan = ExamPlan(examDate: deck.examDate, now: now, calendar: calendar) else { return total }
            let notStarted = cards.count { $0.deckID == deck.id && !$0.suspended && states[$0.id] == nil }
            return total + plan.newCardsPerDay(notStarted: notStarted)
        }
    }
}

/// Whether a deck is on course for its exam.
public struct ExamOutlook: Equatable, Sendable {
    /// Below this expected recall on exam day, the deck counts as behind.
    public static let onTrackRecall = 0.85

    public let daysRemaining: Int
    public let notStarted: Int
    public let newCardsPerDay: Int
    /// The average chance of recalling the cards already started on exam day, if every review before then is done on
    /// the day it falls due and answered well. Nil when no card has been started.
    public let predictedRecall: Double?

    public var isOnTrack: Bool {
        newCardsPerDay <= ExamPlan.comfortableNewCardsPerDay && (predictedRecall ?? 1) >= Self.onTrackRecall
    }

    /// Nil when the deck has no exam date, or it has passed.
    public static func evaluate(
        deck: Deck, cards: [Card], states: [UUID: MemoryState], now: Date, fsrs: FSRS = FSRS(),
        calendar: Calendar = .current
    ) -> ExamOutlook? {
        guard let plan = ExamPlan(examDate: deck.examDate, now: now, calendar: calendar), let examDate = deck.examDate
        else { return nil }
        let active = cards.filter { !$0.suspended }
        let started = active.compactMap { states[$0.id] }
        let examDay = calendar.startOfDay(for: examDate)

        func recallOnExamDay(_ start: MemoryState) -> Double {
            var state = start
            while calendar.startOfDay(for: state.dueAt) < examDay {
                state = fsrs.review(
                    state, rating: .good, at: max(state.dueAt, now), examDate: examDate, calendar: calendar)
            }
            return fsrs.retrievability(of: state, at: examDate)
        }

        let notStarted = active.count - started.count
        return ExamOutlook(
            daysRemaining: plan.daysRemaining, notStarted: notStarted,
            newCardsPerDay: plan.newCardsPerDay(notStarted: notStarted),
            predictedRecall: started.isEmpty ? nil : started.map(recallOnExamDay).reduce(0, +) / Double(started.count))
    }
}
