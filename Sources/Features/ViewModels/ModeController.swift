public import Domain
public import Foundation
public import Observation

/// Holds the app's current mode and remembers it between launches.
@MainActor
@Observable
public final class ModeController {
    /// The modes that can be switched to so far.
    public static let available: [AppMode] = [.off, .session]

    public private(set) var mode: AppMode

    private let defaults: UserDefaults
    private let defaultsKey = "appMode"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.string(forKey: defaultsKey).flatMap(AppMode.init(rawValue:))
        mode = saved.flatMap { Self.available.contains($0) ? $0 : nil } ?? .off
    }

    /// Switches mode. Modes that are not available yet are ignored.
    public func select(_ newMode: AppMode) {
        guard Self.available.contains(newMode) else { return }
        mode = newMode
        defaults.set(newMode.rawValue, forKey: defaultsKey)
    }
}
