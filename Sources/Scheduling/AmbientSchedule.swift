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
