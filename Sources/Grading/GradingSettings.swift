public import Foundation

/// The grading choices the user can change, and what has been spent so far this month. Kept on this device.
/// `UserDefaults` is documented as thread-safe, which is why this is safe to share.
public struct GradingSettings: @unchecked Sendable {
    public static let defaultMonthlyCap = 5.0

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var model: GradingModel {
        get { defaults.string(forKey: "grading.model").flatMap(GradingModel.init(rawValue:)) ?? .haiku }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "grading.model") }
    }

    /// The most to spend on grading in a calendar month, in US dollars.
    public var monthlyCap: Double {
        get { defaults.object(forKey: "grading.monthlyCap") as? Double ?? Self.defaultMonthlyCap }
        nonmutating set { defaults.set(newValue, forKey: "grading.monthlyCap") }
    }

    /// US dollars spent in the calendar month containing `date`.
    public func spent(inMonthOf date: Date) -> Double {
        defaults.double(forKey: spendKey(for: date))
    }

    public func addSpend(_ dollars: Double, at date: Date) {
        defaults.set(spent(inMonthOf: date) + dollars, forKey: spendKey(for: date))
    }

    private func spendKey(for date: Date) -> String {
        let month = Calendar.current.dateComponents([.year, .month], from: date)
        return "grading.spent.\(month.year ?? 0)-\(month.month ?? 0)"
    }
}
