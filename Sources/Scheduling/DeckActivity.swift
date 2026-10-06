public import Domain
public import Foundation

/// A deck's study history by day, and how many reviews are coming up.
public struct DeckActivity: Equatable, Sendable {
    public struct Day: Identifiable, Equatable, Sendable {
        public let date: Date
        public let reviews: Int
        public let correct: Int
        public var id: Date { date }
        /// The share of reviews answered correctly, or nil on a day with none.
        public var accuracy: Double? { reviews == 0 ? nil : Double(correct) / Double(reviews) }
    }

    public struct Forecast: Identifiable, Equatable, Sendable {
        public let date: Date
        /// Cards falling due that day. Cards already overdue are counted today.
        public let due: Int
        public var id: Date { date }
    }

    /// Every day up to and including today, oldest first, including days with no reviews.
    public let history: [Day]
    /// Consecutive days with a review, up to today. A day not yet studied does not break it.
    public let streak: Int
    /// Today and the days after it.
    public let forecast: [Forecast]

    public var hasHistory: Bool { history.contains { $0.reviews > 0 } }

    /// `events` are the deck's reviews and `states` the memory of its cards.
    public static func evaluate(
        cards: [Card], states: [UUID: MemoryState], events: [ReviewEvent], now: Date, historyDays: Int = 84,
        forecastDays: Int = 14, calendar: Calendar = .current
    ) -> DeckActivity {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }

        let eventsByDay = Dictionary(grouping: events) { calendar.startOfDay(for: $0.reviewedAt) }
        let history = (1 - historyDays...0).map { offset in
            let reviews = eventsByDay[day(offset)] ?? []
            return Day(date: day(offset), reviews: reviews.count, correct: reviews.count { $0.outcome == .correct })
        }
        // Counted from every review, not just the days in `history`, so a long streak is not cut short.
        var streakDay = eventsByDay[today] == nil ? day(-1) : today
        var streak = 0
        while eventsByDay[streakDay] != nil {
            streak += 1
            streakDay = calendar.date(byAdding: .day, value: -1, to: streakDay) ?? .distantPast
        }

        var dueCounts = [Int](repeating: 0, count: forecastDays)
        for card in cards where !card.suspended {
            guard let dueAt = states[card.id]?.dueAt else { continue }
            let offset = max(
                0, calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: dueAt)).day ?? 0)
            if offset < forecastDays { dueCounts[offset] += 1 }
        }
        return DeckActivity(
            history: history, streak: streak,
            forecast: dueCounts.enumerated().map { Forecast(date: day($0), due: $1) })
    }
}
