public import Domain
public import Foundation

/// When ambient mode's next card comes, and what decided that.
public struct NextAmbientCard: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// One interval after the last card, or now.
        case interval
        case pause
        /// Today's limit is reached, so the next card waits for tomorrow's active hours.
        case dailyCap
        /// The time falls outside the active hours, so the card waits for them to start.
        case activeHours
    }

    public let time: Date
    public let reason: Reason
}

/// Works out when ambient mode should show its next card.
public enum AmbientSchedule {
    /// One interval after the last card, but not before `now`, the end of any pause, or the start of the active
    /// hours. Once the daily cap is reached, the next card waits for the next day's active hours.
    public static func nextCard(
        now: Date, lastShown: Date?, shownToday: Int, config: AmbientConfig, calendar: Calendar = .current
    ) -> NextAmbientCard {
        var time = now
        var reason = NextAmbientCard.Reason.interval
        if let lastShown { time = max(time, lastShown.addingTimeInterval(TimeInterval(config.intervalMinutes * 60))) }
        if let pausedUntil = config.pausedUntil, pausedUntil > time {
            time = pausedUntil
            reason = .pause
        }
        if shownToday >= config.dailyCap, calendar.isDate(time, inSameDayAs: now) {
            time = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? time
            reason = .dailyCap
        }
        let allowed = withinActiveHours(time, config: config, calendar: calendar)
        if allowed != time, reason != .dailyCap { reason = .activeHours }
        return NextAmbientCard(time: allowed, reason: reason)
    }

    /// The times of the next `count` cards, one after another, by the same rules as `nextCard`: for planning cards
    /// ahead, as notifications on the iPad and iPhone. Each day's count starts again at zero.
    public static func upcoming(
        _ count: Int, now: Date, lastShown: Date?, shownToday: Int, config: AmbientConfig,
        calendar: Calendar = .current
    ) -> [Date] {
        var times: [Date] = []
        var from = now
        var last = lastShown
        var shown = shownToday
        while times.count < count {
            let time = nextCard(now: from, lastShown: last, shownToday: shown, config: config, calendar: calendar).time
            if !calendar.isDate(time, inSameDayAs: from) { shown = 0 }
            times.append(time)
            from = time
            last = time
            shown += 1
        }
        return times
    }

    private static func withinActiveHours(_ time: Date, config: AmbientConfig, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: time)
        let opens = hour(config.activeFromHour, on: day, calendar: calendar)
        let closes = hour(config.activeUntilHour, on: day, calendar: calendar)
        if time < opens { return opens }
        if time < closes { return time }
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return hour(config.activeFromHour, on: nextDay, calendar: calendar)
    }

    /// `hour` o'clock local time on the day starting at `day`, where 24 means the midnight that ends the day.
    private static func hour(_ hour: Int, on day: Date, calendar: Calendar) -> Date {
        let base = calendar.date(byAdding: .day, value: hour / 24, to: day) ?? day
        return calendar.date(bySettingHour: hour % 24, minute: 0, second: 0, of: base) ?? base
    }
}
