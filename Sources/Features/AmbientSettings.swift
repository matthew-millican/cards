public import Domain
public import Foundation

/// The ambient choices the user can change, and how many cards were shown each day. Kept on this device.
/// `UserDefaults` is documented as thread-safe, which is why this is safe to share.
public struct AmbientSettings: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var config: AmbientConfig {
        get {
            defaults.data(forKey: "ambient.config").flatMap { try? JSONDecoder().decode(AmbientConfig.self, from: $0) }
                ?? AmbientConfig()
        }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "ambient.config") }
    }

    /// The times ambient notifications were planned for: today's, which count towards the daily cap once they have
    /// passed, and those still to come.
    public var plannedTimes: [Date] {
        get { defaults.array(forKey: "ambient.plannedTimes") as? [Date] ?? [] }
        nonmutating set { defaults.set(newValue, forKey: "ambient.plannedTimes") }
    }

    /// Only the latest day's count is kept, so nothing builds up over time.
    public func shownCount(on date: Date) -> Int {
        defaults.string(forKey: "ambient.shownDay") == Self.dayName(date)
            ? defaults.integer(forKey: "ambient.shown") : 0
    }

    public func recordShown(on date: Date) {
        let count = shownCount(on: date) + 1
        defaults.set(Self.dayName(date), forKey: "ambient.shownDay")
        defaults.set(count, forKey: "ambient.shown")
    }

    private static func dayName(_ date: Date) -> String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
    }
}
