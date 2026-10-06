public import Domain
public import Foundation
public import Observation

/// Holds the app's current mode and remembers it between launches. A session is entered from a Study or Practise
/// button and, when it ends, the app goes back to the mode it was in, so ambient cards resume if they were on.
@MainActor
@Observable
public final class ModeController {
    /// Ambient mode is on the Mac only until the iPad version is built.
    #if os(macOS)
        public static let hasAmbient = true
    #else
        public static let hasAmbient = false
    #endif

    public private(set) var mode: AppMode

    /// Whether ambient cards are wanted: running now, or waiting for the session in progress to end.
    public var isAmbientOn: Bool { (mode == .session ? modeBeforeSession : mode) == .ambient }

    private let ambient: AmbientViewModel
    private let defaults: UserDefaults
    private let defaultsKey = "appMode"
    /// The mode to return to when the session in progress ends.
    private var modeBeforeSession = AppMode.off

    public init(ambient: AmbientViewModel, defaults: UserDefaults = .standard) {
        self.ambient = ambient
        self.defaults = defaults
        // A session is never resumed at launch: it starts from a button.
        let saved = defaults.string(forKey: defaultsKey).flatMap(AppMode.init(rawValue:))
        mode = saved == .ambient && Self.hasAmbient ? .ambient : .off
        ambient.setRunning(mode == .ambient)
    }

    /// Turns ambient cards on or off. During a session the change takes effect when the session ends.
    public func setAmbient(_ isOn: Bool) {
        guard Self.hasAmbient else { return }
        let wanted: AppMode = isOn ? .ambient : .off
        if mode == .session {
            modeBeforeSession = wanted
            defaults.set(wanted.rawValue, forKey: defaultsKey)
        } else {
            change(to: wanted)
        }
    }

    /// Ambient cards stop while studying, so they do not interrupt the session.
    public func startSession() {
        if mode != .session { modeBeforeSession = mode }
        change(to: .session)
    }

    public func endSession() {
        guard mode == .session else { return }
        change(to: modeBeforeSession)
    }

    private func change(to newMode: AppMode) {
        mode = newMode
        ambient.setRunning(newMode == .ambient)
        if newMode != .session { defaults.set(newMode.rawValue, forKey: defaultsKey) }
    }
}
