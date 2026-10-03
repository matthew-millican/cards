public import Domain
public import Foundation
public import Observation

/// Holds the app's current mode and remembers it between launches.
@MainActor
@Observable
public final class ModeController {
    /// The modes that can be switched to. Ambient mode is on the Mac only until the iPad version is built.
    #if os(macOS)
        public static let available: [AppMode] = [.off, .session, .ambient]
    #else
        public static let available: [AppMode] = [.off, .session]
    #endif

    public private(set) var mode: AppMode

    private let ambient: AmbientViewModel
    private let defaults: UserDefaults
    private let defaultsKey = "appMode"

    public init(ambient: AmbientViewModel, defaults: UserDefaults = .standard) {
        self.ambient = ambient
        self.defaults = defaults
        let saved = defaults.string(forKey: defaultsKey).flatMap(AppMode.init(rawValue:))
        mode = saved.flatMap { Self.available.contains($0) ? $0 : nil } ?? .off
        ambient.setRunning(mode == .ambient)
    }

    /// Switches mode, starting or stopping ambient cards as needed. Modes that are not available are ignored.
    public func select(_ newMode: AppMode) {
        guard Self.available.contains(newMode) else { return }
        mode = newMode
        ambient.setRunning(newMode == .ambient)
        defaults.set(newMode.rawValue, forKey: defaultsKey)
    }
}
