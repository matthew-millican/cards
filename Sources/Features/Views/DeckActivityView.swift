import Charts
import Scheduling
import SwiftUI

/// How a deck has been studied: a streak, a calendar of reviews, accuracy over time and the reviews coming up.
struct DeckActivityView: View {
    let activity: DeckActivity

    private static let chartHeight: CGFloat = 120
    /// A day with this many reviews is drawn at full strength in the calendar.
    private static let busyDay = 20.0
    private static let quietDayStrength = 0.25
    private static let squareSize: CGFloat = 14
    private static let squareGap: CGFloat = 2
    private static let squareCorner: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Label(streakText, systemImage: "flame.fill").foregroundStyle(activity.streak > 0 ? .orange : .secondary)
            chart(
                "Reviews",
                caption: "Each square is a day over the last 12 weeks. Darker means more cards reviewed."
            ) { reviewCalendar }
            chart(
                "Accuracy",
                caption: "The share of answers you got right each day. Days without reviews are left out."
            ) { accuracy }
            chart(
                "Coming up",
                caption: "Cards due for review each day over the next two weeks. Overdue cards count as today."
            ) { forecast }
        }
        .padding(.vertical, 8)
    }

    private var streakText: String {
        switch activity.streak {
        case 0: "No streak yet. Study today to start one."
        case 1: "1 day streak"
        default: "\(activity.streak) day streak"
        }
    }

    private func chart(_ title: String, caption: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            content().frame(height: Self.chartHeight)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// One square per day, a column per week, darker the more was reviewed.
    private var reviewCalendar: some View {
        let calendar = Calendar.current
        // Empty squares before the first day, so the columns line up with real weeks.
        let leadingDays = (calendar.component(.weekday, from: activity.history[0].date) - calendar.firstWeekday + 7) % 7
        return LazyHGrid(
            rows: Array(repeating: GridItem(.fixed(Self.squareSize), spacing: Self.squareGap), count: 7),
            spacing: Self.squareGap
        ) {
            ForEach(0..<leadingDays, id: \.self) { _ in Color.clear }
            ForEach(activity.history) { day in
                RoundedRectangle(cornerRadius: Self.squareCorner)
                    .fill(Color.accentColor.opacity(strength(of: day)))
                    .accessibilityLabel(day.date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue("\(day.reviews) reviews")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func strength(of day: DeckActivity.Day) -> Double {
        day.reviews == 0 ? 0.1 : min(1, Self.quietDayStrength + Double(day.reviews) / Self.busyDay)
    }

    private var accuracy: some View {
        Chart(activity.history.filter { $0.accuracy != nil }) { day in
            LineMark(x: .value("Day", day.date, unit: .day), y: .value("Correct", day.accuracy ?? 0))
            PointMark(x: .value("Day", day.date, unit: .day), y: .value("Correct", day.accuracy ?? 0))
        }
        .chartYScale(domain: 0...1)
        .chartYAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent()) }
    }

    private var forecast: some View {
        Chart(activity.forecast) { day in
            BarMark(x: .value("Day", day.date, unit: .day), y: .value("Cards due", day.due))
        }
    }
}
