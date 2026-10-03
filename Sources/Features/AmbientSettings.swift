public import Domain
public import Foundation

/// The ambient choices the user can change, and how many cards were shown each day. Kept on this device.
public struct AmbientSettings {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var config: AmbientConfig {
        get {
            defaults.data(forKey: "ambient.config").flatMap { try? JSONDecoder().decode(AmbientConfig.self, from: $0) }
                ?? AmbientConfig()
        }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "ambient.config") }
    }

    public func shownCount(on date: Date) -> Int {
        defaults.integer(forKey: shownKey(for: date))
    }

    public func recordShown(on date: Date) {
        defaults.set(shownCount(on: date) + 1, forKey: shownKey(for: date))
    }

    private func shownKey(for date: Date) -> String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "ambient.shown.\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
    }
}
