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
        ScaledVStack(alignment: .leading, spacing: 24) {
            Label(streakText, systemImage: "flame.fill").foregroundStyle(
                activity.streak > 0 ? ThemeStyle.highlight : ThemeStyle.secondaryText)
            chart(
                "Reviews",
                caption: "Each block is a day over the last 12 weeks. Darker means more cards reviewed."
            ) { reviewCalendar.accessibilityValue(calendarSummary) }
            chart(
                "Accuracy",
                caption: "The share of answers you got right each day. Days without reviews are left out."
            ) { accuracy.accessibilityValue(accuracySummary) }
            chart(
                "Coming up",
                caption: "Cards due for review each day over the next two weeks. Overdue cards count as today."
            ) { forecast.accessibilityValue(forecastSummary) }
        }
        .scaledPadding(.vertical, 8)
    }

    private var streakText: String {
        switch activity.streak {
        case 0: "No streak yet. Study today to start one."
        case 1: "1 day streak"
        default: "\(activity.streak) day streak"
        }
    }

    private var calendarSummary: String {
        let studied = activity.history.count { $0.reviews > 0 }
        return "Reviewed on \(studied) of the last \(activity.history.count) days"
    }

    private var accuracySummary: String {
        let values = activity.history.compactMap(\.accuracy)
        guard !values.isEmpty else { return "No reviews yet" }
        let average = values.reduce(0, +) / Double(values.count)
        let percent = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        return "Right \(average.formatted(percent)) of the time, on average, over \(values.count) days of study"
    }

    private var forecastSummary: String {
        let today = activity.forecast.first?.due ?? 0
        let thisWeek = activity.forecast.prefix(7).map(\.due).reduce(0, +)
        return "\(today) cards due today, \(thisWeek) in the next 7 days"
    }

    private func chart(_ title: String, caption: String, @ViewBuilder content: () -> some View) -> some View {
        ScaledVStack(alignment: .leading, spacing: 8) {
            Text(title).scaledFont(.subheadline).foregroundStyle(.secondaryText).accessibilityAddTraits(.isHeader)
            content().frame(height: Self.chartHeight)
            Text(caption).scaledFont(.caption).foregroundStyle(.secondaryText)
        }
    }

    /// One cell per day, a column per week, darker the more was reviewed. The columns share the full width.
    private var reviewCalendar: some View {
        let calendar = Calendar.current
        // Empty cells before the first day, so the columns line up with real weeks.
        let leadingDays = (calendar.component(.weekday, from: activity.history[0].date) - calendar.firstWeekday + 7) % 7
        let weeks = (leadingDays + activity.history.count + 6) / 7
        return Grid(horizontalSpacing: Self.squareGap, verticalSpacing: Self.squareGap) {
            ForEach(0..<7, id: \.self) { weekday in
                GridRow {
                    ForEach(0..<weeks, id: \.self) { week in
                        cell(for: week * 7 + weekday - leadingDays)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(for index: Int) -> some View {
        if activity.history.indices.contains(index) {
            let day = activity.history[index]
            RoundedRectangle(cornerRadius: Self.squareCorner)
                .fill(.chip)
                .overlay(RoundedRectangle(cornerRadius: Self.squareCorner).fill(.accentFill.opacity(strength(of: day))))
                .frame(maxWidth: .infinity, minHeight: Self.squareSize, maxHeight: Self.squareSize)
                .accessibilityLabel(day.date.formatted(date: .abbreviated, time: .omitted))
                .accessibilityValue("\(day.reviews) reviews")
        } else {
            Color.clear.frame(height: Self.squareSize)
        }
    }

    private func strength(of day: DeckActivity.Day) -> Double {
        day.reviews == 0 ? 0 : min(1, Self.quietDayStrength + Double(day.reviews) / Self.busyDay)
    }

    private var accuracy: some View {
        Chart(activity.history.filter { $0.accuracy != nil }) { day in
            LineMark(x: .value("Day", day.date, unit: .day), y: .value("Correct", day.accuracy ?? 0))
            PointMark(x: .value("Day", day.date, unit: .day), y: .value("Correct", day.accuracy ?? 0))
        }
        .foregroundStyle(.accentFill)
        .chartYScale(domain: 0...1)
        .chartXAxis { themedAxis }
        .chartYAxis { themedAxis(format: FloatingPointFormatStyle<Double>.Percent()) }
        .scaledFont(.caption2)
    }

    private var forecast: some View {
        Chart(activity.forecast) { day in
            BarMark(x: .value("Day", day.date, unit: .day), y: .value("Cards due", day.due))
        }
        .foregroundStyle(.accentFill)
        .chartXAxis { themedAxis }
        .chartYAxis { themedAxis }
        .scaledFont(.caption2)
    }

    /// Axis lines and labels in the theme's colours, in place of the system's greys.
    private var themedAxis: some AxisContent {
        AxisMarks { _ in
            AxisGridLine().foregroundStyle(.divider)
            AxisTick().foregroundStyle(.divider)
            AxisValueLabel().foregroundStyle(.secondaryText)
        }
    }

    private func themedAxis(format: FloatingPointFormatStyle<Double>.Percent) -> some AxisContent {
        AxisMarks { _ in
            AxisGridLine().foregroundStyle(.divider)
            AxisTick().foregroundStyle(.divider)
            AxisValueLabel(format: format).foregroundStyle(.secondaryText)
        }
    }
}
