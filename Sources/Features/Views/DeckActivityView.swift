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

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Label(streakText, systemImage: "flame.fill").foregroundStyle(activity.streak > 0 ? .orange : .secondary)
            chart("Reviews") { calendar }
            chart("Accuracy") { accuracy }
            chart("Coming up") { forecast }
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

    private func chart(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            content().frame(height: Self.chartHeight)
        }
    }

    /// One square per day, in weeks, darker the more was reviewed.
    private var calendar: some View {
        Chart(activity.history) { day in
            RectangleMark(
                x: .value("Week", day.date, unit: .weekOfYear), y: .value("Day", day.date, unit: .weekday)
            )
            .foregroundStyle(Color.accentColor.opacity(strength(of: day)))
            .accessibilityLabel(day.date.formatted(date: .abbreviated, time: .omitted))
            .accessibilityValue("\(day.reviews) reviews")
        }
        .chartYScale(domain: .automatic(reversed: true))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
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
