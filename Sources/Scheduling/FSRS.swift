public import Domain
public import Foundation

/// The Free Spaced Repetition Scheduler (FSRS-6) with its default parameters.
///
/// Ported from the open-source reference implementation (py-fsrs) and checked against its output
/// (see `FSRSTests`). Like Anki without learning steps, a card is rescheduled by whole days, at least
/// one day ahead, and there is no interval fuzzing.
public struct FSRS: Sendable {
    // Default parameters, named for what they control (py-fsrs calls them w[0] ... w[20]).
    private static let initialStability = [0.212, 1.2931, 2.3065, 8.2956]  // for again, hard, good, easy
    private static let initialDifficultyBase = 6.4133
    private static let initialDifficultyGrowth = 0.8334
    private static let difficultyChangePerRating = 3.0194
    private static let difficultyReversion = 0.001
    private static let recallGain = 1.8722
    private static let recallStabilityDamping = 0.1666
    private static let recallRetrievabilityEffect = 0.796
    private static let forgetGain = 1.4835
    private static let forgetDifficultyDamping = 0.0614
    private static let forgetStabilityEffect = 0.2629
    private static let forgetRetrievabilityEffect = 1.6483
    private static let hardPenalty = 0.6014
    private static let easyBonus = 1.8729
    private static let sameDayRatingEffect = 0.5425
    private static let sameDayRatingOffset = 0.0912
    private static let sameDayStabilityDamping = 0.0658
    private static let decay = -0.1542

    private static let minStability = 0.001
    private static let maxInterval = 36_500

    /// Scales elapsed time so that retrievability is 90% when elapsed time equals stability.
    private static let factor = pow(0.9, 1 / decay) - 1

    /// The recall probability the next review should aim for.
    private let desiredRetention: Double

    public init(desiredRetention: Double = 0.9) {
        self.desiredRetention = desiredRetention
    }

    /// The probability of recalling the card at `date`, from 0 to 1.
    public func retrievability(of state: MemoryState, at date: Date) -> Double {
        guard state.isValid else { return 0 }
        return retrievability(
            stability: state.stability, elapsedDays: Self.wholeDays(from: state.lastReviewedAt, to: date))
    }

    /// The card's state after being reviewed at `date`. `previous` is nil for a card's first review; an invalid
    /// one is treated the same way, so a damaged state cannot crash the scheduler.
    public func review(
        _ previous: MemoryState?, rating: Rating, at date: Date, maxIntervalDays: Int? = nil
    ) -> MemoryState {
        let stability: Double
        let difficulty: Double

        if let previous, previous.isValid {
            let elapsedDays = Self.wholeDays(from: previous.lastReviewedAt, to: date)
            difficulty = nextDifficulty(previous.difficulty, rating: rating)
            if elapsedDays < 1 {
                stability = sameDayStability(previous.stability, rating: rating)
            } else {
                let recall = retrievability(stability: previous.stability, elapsedDays: elapsedDays)
                stability = nextStability(previous, retrievability: recall, rating: rating)
            }
        } else {
            stability = max(Self.initialStability[rating.rawValue - 1], Self.minStability)
            difficulty = min(max(initialDifficulty(for: rating), 1), 10)
        }

        let days = Double(min(interval(forStability: stability), maxIntervalDays ?? Self.maxInterval))
        return MemoryState(
            stability: stability, difficulty: difficulty, lastReviewedAt: date,
            dueAt: date.addingTimeInterval(days * 86_400))
    }

    /// Like `review`, for a card in a deck with an exam on `examDate`: the next review is held back no more than a
    /// share of the time left, and the target recall rises as the exam nears. Without an upcoming exam it is the same.
    public func review(
        _ previous: MemoryState?, rating: Rating, at date: Date, examDate: Date?, calendar: Calendar = .current
    ) -> MemoryState {
        guard let plan = ExamPlan(examDate: examDate, now: date, calendar: calendar) else {
            return review(previous, rating: rating, at: date)
        }
        return FSRS(desiredRetention: plan.desiredRetention(base: desiredRetention))
            .review(previous, rating: rating, at: date, maxIntervalDays: plan.maxIntervalDays)
    }

    /// The card's state rebuilt from its reviews, as if each had been made in time order: the same state reviewing
    /// them one by one gives. Nil when there are none. `examDate` is the deck's exam date now, which may not be the
    /// one each review was made with.
    public func replay(_ reviews: [ReviewEvent], examDate: Date?, calendar: Calendar = .current) -> MemoryState? {
        reviews.sorted { $0.reviewedAt < $1.reviewedAt }.reduce(nil) { state, event in
            review(state, rating: event.rating, at: event.reviewedAt, examDate: examDate, calendar: calendar)
        }
    }

    // MARK: Formulas

    private func retrievability(stability: Double, elapsedDays: Int) -> Double {
        pow(1 + Self.factor * Double(elapsedDays) / stability, Self.decay)
    }

    /// Whole days, rounded to at least 1 and at most `maxInterval`, until retrievability falls to `desiredRetention`.
    private func interval(forStability stability: Double) -> Int {
        let days = stability / Self.factor * (pow(desiredRetention, 1 / Self.decay) - 1)
        return Int(min(max(days.rounded(), 1), Double(Self.maxInterval)))
    }

    /// Unclamped, because mean reversion pulls towards the "easy" value.
    private func initialDifficulty(for rating: Rating) -> Double {
        Self.initialDifficultyBase - exp(Self.initialDifficultyGrowth * Double(rating.rawValue - 1)) + 1
    }

    private func nextDifficulty(_ difficulty: Double, rating: Rating) -> Double {
        let change = -Self.difficultyChangePerRating * Double(rating.rawValue - 3)
        let damped = difficulty + (10 - difficulty) * change / 9
        let easyDifficulty = initialDifficulty(for: .easy)
        let reverted = Self.difficultyReversion * easyDifficulty + (1 - Self.difficultyReversion) * damped
        return min(max(reverted, 1), 10)
    }

    private func nextStability(_ state: MemoryState, retrievability: Double, rating: Rating) -> Double {
        let next =
            rating == .again
            ? stabilityAfterForgetting(state, retrievability: retrievability)
            : stabilityAfterRecalling(state, retrievability: retrievability, rating: rating)
        return max(next, Self.minStability)
    }

    private func stabilityAfterRecalling(_ state: MemoryState, retrievability: Double, rating: Rating) -> Double {
        let penalty = rating == .hard ? Self.hardPenalty : 1
        let bonus = rating == .easy ? Self.easyBonus : 1
        let growth =
            exp(Self.recallGain)
            * (11 - state.difficulty)
            * pow(state.stability, -Self.recallStabilityDamping)
            * (exp((1 - retrievability) * Self.recallRetrievabilityEffect) - 1)
            * penalty * bonus
        return state.stability * (1 + growth)
    }

    private func stabilityAfterForgetting(_ state: MemoryState, retrievability: Double) -> Double {
        let afterLongTerm =
            Self.forgetGain
            * pow(state.difficulty, -Self.forgetDifficultyDamping)
            * (pow(state.stability + 1, Self.forgetStabilityEffect) - 1)
            * exp((1 - retrievability) * Self.forgetRetrievabilityEffect)
        let sameDayFloor = state.stability / exp(Self.sameDayRatingEffect * Self.sameDayRatingOffset)
        return min(afterLongTerm, sameDayFloor)
    }

    /// For a review less than a day after the previous one, which says little about long-term memory.
    private func sameDayStability(_ stability: Double, rating: Rating) -> Double {
        let ratingEffect = exp(Self.sameDayRatingEffect * (Double(rating.rawValue - 3) + Self.sameDayRatingOffset))
        var increase = ratingEffect * pow(stability, -Self.sameDayStabilityDamping)
        if rating != .again { increase = max(increase, 1) }
        return max(stability * increase, Self.minStability)
    }

    /// Whole days from `start` to `end`, never negative.
    private static func wholeDays(from start: Date, to end: Date) -> Int {
        max(0, Int(end.timeIntervalSince(start) / 86_400))
    }
}
