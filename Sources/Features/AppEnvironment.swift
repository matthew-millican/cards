public import Domain
public import Foundation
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
    public let improver: any CardImprover
    public let generator: any CardGenerator
    public let curriculumChecker: any CurriculumChecker
    public let apiKeys: any APIKeyStore
    public let clock: any AppClock
    /// Daily copies of the library. Nil where none are kept, such as in UI tests.
    public let snapshots: BackupSnapshots?
    /// Shows ambient cards as notifications, on the iPad and iPhone. Nil on the Mac, which shows its own card.
    public let ambientNotifier: (any AmbientNotifier)?
    /// Suggested cards waiting for review.
    public let drafts: SuggestionDrafts
    /// Curriculum checks and their guides.
    public let curriculumChecks: any CurriculumCheckRepository
    /// The user's choices, all kept in the same `preferences`.
    public let gradingSettings: GradingSettings
    public let studySettings: StudySettings
    public let ambientSettings: AmbientSettings
    public let dismissals: Dismissals

    /// `preferences` is where the user's choices are kept: the standard ones, or a separate set for UI tests, so a
    /// test run never changes the user's own.
    public init(
        decks: any DeckRepository, cards: any CardRepository, reviews: any ReviewRepository,
        grader: any AnswerGrader, improver: any CardImprover, generator: any CardGenerator,
        curriculumChecker: any CurriculumChecker, apiKeys: any APIKeyStore, preferences: UserDefaults,
        drafts: SuggestionDrafts, curriculumChecks: any CurriculumCheckRepository, clock: any AppClock = SystemClock(),
        snapshots: BackupSnapshots? = nil, ambientNotifier: (any AmbientNotifier)? = nil
    ) {
        self.decks = decks
        self.cards = cards
        self.reviews = reviews
        self.grader = grader
        self.improver = improver
        self.generator = generator
        self.curriculumChecker = curriculumChecker
        self.drafts = drafts
        self.curriculumChecks = curriculumChecks
        self.apiKeys = apiKeys
        self.clock = clock
        self.snapshots = snapshots
        self.ambientNotifier = ambientNotifier
        gradingSettings = GradingSettings(defaults: preferences)
        studySettings = StudySettings(defaults: preferences)
        ambientSettings = AmbientSettings(defaults: preferences)
        dismissals = Dismissals(defaults: preferences)
    }
}
