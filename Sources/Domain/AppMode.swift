/// The three ways the app can present cards. Owned by a single mode controller.
public enum AppMode: Sendable, Equatable, Codable {
    case off
    case session
    case ambient

    /// Legal transitions: any mode may move to any *different* mode.
    /// Kept explicit so stricter rules can be added without touching callers.
    public func canTransition(to next: AppMode) -> Bool {
        self != next
    }

    /// Only multiple-choice cards may be shown in ambient mode.
    public var allowsFreeTextCards: Bool {
        self == .session
    }
}
