import Domain
import Foundation
import Testing

@testable import Scheduling

@Suite("AmbientSchedule")
struct AmbientScheduleTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    /// 2026-10-05 at the given hour and minute, UTC.
    private func time(_ hour: Int, _ minute: Int = 0, day: Int = 5) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private func nextCard(
        now: Date, lastShown: Date? = nil, shownToday: Int = 0, config: AmbientConfig = AmbientConfig()
    ) -> NextAmbientCard {
        AmbientSchedule.nextCard(now: now, lastShown: lastShown, shownToday: shownToday, config: config, calendar: utc)
    }

    private func next(
        now: Date, lastShown: Date? = nil, shownToday: Int = 0, config: AmbientConfig = AmbientConfig()
    ) -> Date {
        nextCard(now: now, lastShown: lastShown, shownToday: shownToday, config: config).time
    }

    @Test("the next card says what decided its time")
    func reasons() {
        #expect(nextCard(now: time(10, 5), lastShown: time(10, 0)).reason == .interval)
        #expect(nextCard(now: time(22)).reason == .activeHours)
        var paused = AmbientConfig()
        paused.pausedUntil = time(12)
        #expect(nextCard(now: time(10), config: paused).reason == .pause)
        #expect(nextCard(now: time(10), shownToday: AmbientConfig.defaultDailyCap).reason == .dailyCap)
    }

    @Test("the next card comes one interval after the last, inside active hours")
    func afterInterval() {
        #expect(next(now: time(10, 5), lastShown: time(10, 0)) == time(10, 30))
    }

    @Test("a card that is overdue is shown now")
    func overdue() {
        #expect(next(now: time(12), lastShown: time(10)) == time(12))
    }

    @Test("before the active hours it waits for them to open")
    func beforeOpening() {
        #expect(next(now: time(6)) == time(9))
    }

    @Test("after the active hours it waits for the next morning")
    func afterClosing() {
        #expect(next(now: time(21)) == time(9, day: 6))
        #expect(next(now: time(20, 45), lastShown: time(20, 40)) == time(9, day: 6))
    }

    @Test("the active hours are local clock times, also on the day the clocks go forward")
    func daylightSaving() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        // 29 March 2026: at 01:00 the clocks went forward to 02:00.
        let night = try #require(london.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 0, minute: 30)))
        let opening = try #require(london.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 9)))
        let result = AmbientSchedule.nextCard(
            now: night, lastShown: nil, shownToday: 0, config: AmbientConfig(), calendar: london)
        #expect(result.time == opening)
    }

    @Test("a pause delays the next card until it ends")
    func paused() {
        var config = AmbientConfig()
        config.pausedUntil = time(14)
        #expect(next(now: time(10), config: config) == time(14))
    }

    @Test("reaching the daily cap waits for tomorrow, and a new day starts the count again")
    func dailyCap() {
        var config = AmbientConfig()
        config.dailyCap = 3
        #expect(next(now: time(10), shownToday: 3, config: config) == time(9, day: 6))
        #expect(next(now: time(10), shownToday: 2, config: config) == time(10))
        #expect(next(now: time(22), lastShown: time(21), shownToday: 3, config: config) == time(9, day: 6))
    }

    @Test("cards planned ahead are spaced by the interval, keep to the active hours and each day's cap")
    func upcoming() {
        var config = AmbientConfig()
        config.intervalMinutes = 60
        config.activeFromHour = 9
        config.activeUntilHour = 12
        config.dailyCap = 2
        let times = AmbientSchedule.upcoming(
            5, now: time(10, 30), lastShown: time(10), shownToday: 1, config: config, calendar: utc)
        #expect(times == [time(11), time(9, day: 6), time(10, day: 6), time(9, day: 7), time(10, day: 7)])
    }
}
