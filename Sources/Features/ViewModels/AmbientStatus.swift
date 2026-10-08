import Domain
public import Foundation

extension ModeController {
    /// What ambient mode is doing, in one line for the sidebar and the menu bar, such as "Next card in 12 minutes"
    /// or "Next card tomorrow at 9:00 AM. Cards come between 9 AM and 9 PM."
    public func ambientStatus(now: Date, calendar: Calendar = .current) -> String {
        guard isAmbientOn else { return "A quick card now and then while you work" }
        guard mode != .session else { return "Resumes after this session" }
        guard ambient.notificationsAllowed else {
            return "Notifications are off for Cadence. Turn them on in Settings."
        }
        guard let next = ambient.nextCard else { return "On" }
        let config = ambient.config
        let when = Self.when(next.time, now: now, calendar: calendar)
        switch next.reason {
        case .interval:
            let relative = RelativeDateTimeFormatter()
            relative.unitsStyle = .full
            return "Next card \(relative.localizedString(for: next.time, relativeTo: now))"
        case .pause:
            return "Paused until \(when)"
        case .dailyCap:
            let done = config.dailyCap == 1 ? "Today's card is done" : "Today's \(config.dailyCap) cards are done"
            return "\(done). Next card \(when)."
        case .activeHours:
            let from = AmbientConfig.hourName(config.activeFromHour)
            let until = AmbientConfig.hourName(config.activeUntilHour)
            return "Next card \(when). Cards come between \(from) and \(until)."
        }
    }

    /// "at 3:00 PM", "tomorrow at 9:00 AM", or the day and time when it is further off.
    private static func when(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "at \(time)" }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        if calendar.isDate(date, inSameDayAs: tomorrow) { return "tomorrow at \(time)" }
        return "on \(date.formatted(.dateTime.weekday(.wide))) at \(time)"
    }
}

extension AmbientConfig {
    /// "9 AM", "9 PM" and so on, in the user's own hour format. 24 is the midnight that ends the day.
    static func hourName(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour % 24, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(.dateTime.hour())
    }
}
