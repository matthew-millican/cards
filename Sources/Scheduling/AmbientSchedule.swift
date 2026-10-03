public import Domain
public import Foundation

/// Works out when ambient mode should show its next card.
public enum AmbientSchedule {
    /// One interval after the last card, but not before `now`, the end of any pause, or the start of the active
    /// hours. Once the daily cap is reached, the next card waits for the next day's active hours.
    public static func nextCardTime(
        now: Date, lastShown: Date?, shownToday: Int, config: AmbientConfig, calendar: Calendar = .current
    ) -> Date {
        var time = now
        if let lastShown { time = max(time, lastShown.addingTimeInterval(TimeInterval(config.intervalMinutes * 60))) }
        if let pausedUntil = config.pausedUntil { time = max(time, pausedUntil) }
        if shownToday >= config.dailyCap, calendar.isDate(time, inSameDayAs: now) {
            time = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? time
        }
        return withinActiveHours(time, config: config, calendar: calendar)
    }

    private static func withinActiveHours(_ time: Date, config: AmbientConfig, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: time)
        let opens = calendar.date(byAdding: .hour, value: config.activeFromHour, to: day) ?? time
        let closes = calendar.date(byAdding: .hour, value: config.activeUntilHour, to: day) ?? time
        if time < opens { return opens }
        if time < closes { return time }
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return calendar.date(byAdding: .hour, value: config.activeFromHour, to: nextDay) ?? time
    }
}
