public import Foundation
public import Scheduling

/// The study choices the user can change: how long a session is, and the rules for when a deck looks learnt and when a
/// card is a problem. Kept on this device. `UserDefaults` is documented as thread-safe, which is why this is safe to
/// share.
public struct StudySettings: @unchecked Sendable {
    public static let defaultSessionSize = 20
    public static let defaultNewCardLimit = 10

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var sessionSize: Int {
        get { defaults.object(forKey: "study.sessionSize") as? Int ?? Self.defaultSessionSize }
        nonmutating set { defaults.set(newValue, forKey: "study.sessionSize") }
    }

    public var newCardLimit: Int {
        get { defaults.object(forKey: "study.newCardLimit") as? Int ?? Self.defaultNewCardLimit }
        nonmutating set { defaults.set(newValue, forKey: "study.newCardLimit") }
    }

    public var learnt: LearntThresholds {
        get { decode("study.learnt") ?? LearntThresholds() }
        nonmutating set { encode(newValue, "study.learnt") }
    }

    public var cardHealth: CardHealthThresholds {
        get { decode("study.cardHealth") ?? CardHealthThresholds() }
        nonmutating set { encode(newValue, "study.cardHealth") }
    }

    /// Puts the rules for a deck looking learnt and for problem cards back to their defaults.
    public func resetRules() {
        learnt = LearntThresholds()
        cardHealth = CardHealthThresholds()
    }

    private func decode<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func encode(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
