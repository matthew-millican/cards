public import Foundation

/// How often, when and from where ambient mode shows cards.
public struct AmbientConfig: Equatable, Sendable, Codable {
    public static let defaultIntervalMinutes = 30
    public static let defaultDailyCap = 20

    public var intervalMinutes = defaultIntervalMinutes
    /// Cards appear from `activeFromHour` up to, but not including, `activeUntilHour` (0 to 24, local time).
    public var activeFromHour = 9
    public var activeUntilHour = 21
    public var dailyCap = defaultDailyCap
    public var scope = StudyScope.allDecks
    /// No cards are shown before this moment. Nil when not paused.
    public var pausedUntil: Date?

    public init() {}
}
