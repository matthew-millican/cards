public import Foundation

/// Abstraction over "now" so scheduling and ambient logic are testable.
public protocol AppClock: Sendable {
    var now: Date { get }
}

public struct SystemClock: AppClock {
    public init() {}
    public var now: Date { Date() }
}
