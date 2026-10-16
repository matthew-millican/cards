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

    /// When ambient mode was turned on, on the iPad and iPhone: the first card comes one interval after it, as on the
    /// Mac. Nil while it is off.
    public var turnedOnAt: Date? {
        get { defaults.object(forKey: "ambient.turnedOnAt") as? Date }
        nonmutating set { defaults.set(newValue, forKey: "ambient.turnedOnAt") }
    }

    /// A card put off with Later this many times suggests leaving it out of ambient mode.
    public static let putOffsBeforeSuggesting = 3

    /// Whether the card has been put off often enough to suggest leaving it out of ambient mode.
    public func suggestsLeavingOut(_ cardID: UUID) -> Bool {
        putOffCounts[cardID.uuidString, default: 0] >= Self.putOffsBeforeSuggesting
    }

    public func recordPutOff(_ cardID: UUID) {
        var counts = putOffCounts
        counts[cardID.uuidString, default: 0] += 1
        putOffCounts = counts
    }

    /// The card was answered, so the count starts again.
    public func clearPutOffs(_ cardID: UUID) {
        guard putOffCounts[cardID.uuidString] != nil else { return }
        var counts = putOffCounts
        counts[cardID.uuidString] = nil
        putOffCounts = counts
    }

    /// How many times each card has been put off with Later, by card id.
    private var putOffCounts: [String: Int] {
        get { defaults.dictionary(forKey: "ambient.putOffs") as? [String: Int] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: "ambient.putOffs") }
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
