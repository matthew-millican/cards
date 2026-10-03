public import Domain
public import Grading
public import Observation

/// Bumped after every mutation so screens showing the same data reload together.
@MainActor
@Observable
public final class ChangeTracker {
    public private(set) var revision = 0
    public init() {}
    public func didChange() { revision += 1 }
}

/// Everything the screens need from the outside world, injected at the app's edge.
public struct AppEnvironment: Sendable {
    public let decks: any DeckRepository
    public let cards: any CardRepository
    public let reviews: any ReviewRepository
    public let grader: any AnswerGrader
    public let apiKeys: any APIKeyStore
    public let gradingSettings: GradingSettings
    public let clock: any AppClock

    public init(
        decks: any DeckRepository, cards: any CardRepository, reviews: any ReviewRepository,
        grader: any AnswerGrader, apiKeys: any APIKeyStore, gradingSettings: GradingSettings,
        clock: any AppClock = SystemClock()
    ) {
        self.decks = decks
        self.cards = cards
        self.reviews = reviews
        self.grader = grader
        self.apiKeys = apiKeys
        self.gradingSettings = gradingSettings
        self.clock = clock
    }
}
