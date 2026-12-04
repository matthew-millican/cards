import Domain
import Foundation
import Grading

@testable import Features

/// A clock the test can move.
final class TestClock: AppClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }

    var now: Date { lock.withLock { current } }

    func advance(days: Double) { advance(seconds: days * 86_400) }

    func advance(seconds: Double) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

/// A repository that can be told to fail, to exercise error paths.
actor FailingDeckRepository: DeckRepository {
    func decks() async throws -> [Deck] { throw AppError.storage("boom") }
    func deletedDecks() async throws -> [Deck] { throw AppError.storage("boom") }
    func deck(id: UUID) async throws -> Deck? { throw AppError.storage("boom") }
    func save(_ deck: Deck) async throws { throw AppError.storage("boom") }
    func softDelete(id: UUID, at date: Date) async throws { throw AppError.storage("boom") }
    func restore(id: UUID, at date: Date) async throws { throw AppError.storage("boom") }
    func purge(id: UUID) async throws { throw AppError.storage("boom") }
    func purgeExpired(now: Date) async throws -> Int { throw AppError.storage("boom") }
    func cardCounts() async throws -> [UUID: Int] { throw AppError.storage("boom") }
}

/// A review repository whose writes fail.
actor FailingReviewRepository: ReviewRepository {
    func record(_ event: ReviewEvent, state: MemoryState) async throws { throw AppError.storage("boom") }
    func memoryStates() async throws -> [UUID: MemoryState] { [:] }
    func events(deckID: UUID) async throws -> [ReviewEvent] { [] }
    func resetSchedule(cardID: UUID) async throws { throw AppError.storage("boom") }
    func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws { throw AppError.storage("boom") }
}

/// A card generator that makes one multiple-choice card per chunk by default, can be told to fail on a chunk, and
/// remembers what it was asked.
actor FakeGenerator: CardGenerator {
    /// The estimate given for each chunk.
    static let chunkEstimate = GenerationEstimate(inputTokens: 40_000, outputTokens: 6_000, cost: 0.15)

    private(set) var requests: [GenerationRequest] = []
    private var failingCall: Int?
    private var action: (call: Int, run: @MainActor @Sendable () -> Void)?

    /// Makes the `call`-th generation (counting from 1) fail as if the network were down.
    func fail(onCall call: Int) { failingCall = call }

    /// Runs `action` while the `call`-th generation (counting from 1) is under way, such as pressing Stop.
    func run(_ action: @escaping @MainActor @Sendable () -> Void, duringCall call: Int) { self.action = (call, action) }

    /// Every generation from now on gives `result`, in place of one card per chunk.
    func respond(with result: GenerationResult) { scripted = result }
    private var scripted: GenerationResult?

    func estimate(_ request: GenerationRequest) async throws -> GenerationEstimate { Self.chunkEstimate }

    func generate(_ request: GenerationRequest) async throws -> GenerationResult {
        requests.append(request)
        if requests.count == failingCall { throw AppError.grading(.offline) }
        if let action, action.call == requests.count { await action.run() }
        if let scripted { return scripted }
        let options = [ChoiceOption(text: "Yes"), ChoiceOption(text: "No")]
        let card = SuggestedCard(
            content: .multipleChoice(
                prompt: "Question about page \(request.pages.lowerBound)?", options: options,
                correctOptionID: options[0].id),
            explanation: "Because.", pages: request.pages.lowerBound...request.pages.lowerBound,
            outcomeIndices: request.learningOutcomes.isEmpty ? [] : [0])
        return GenerationResult(cards: [card], leftOut: ["it had no correct option"])
    }
}

/// A curriculum checker that gives a scripted reply and remembers what it was asked.
actor FakeCurriculumChecker: CurriculumChecker {
    static let estimate = GenerationEstimate(inputTokens: 10_000, outputTokens: 6_000, cost: 0.1)

    private(set) var requests: [CurriculumCheckRequest] = []
    private(set) var estimates: [CurriculumCheckRequest] = []
    private var reply = CurriculumReply(summary: "", topics: [])
    private var inputTokens = 10_000

    func respond(with reply: CurriculumReply) { self.reply = reply }
    /// Makes the request count as this many input tokens.
    func count(_ tokens: Int) { inputTokens = tokens }

    func estimate(_ request: CurriculumCheckRequest) async throws -> GenerationEstimate {
        estimates.append(request)
        return GenerationEstimate(inputTokens: inputTokens, outputTokens: 6_000, cost: Self.estimate.cost)
    }

    func check(_ request: CurriculumCheckRequest) async throws -> CurriculumReply {
        requests.append(request)
        return reply
    }
}

/// An improver that gives a scripted result and remembers what it was asked.
actor FakeImprover: CardImprover {
    private var result: Result<CardRewrite?, AppError>
    private(set) var requests: [RewriteRequest] = []

    /// A nil result means: reword the card by adding "Better: " to its question.
    init(result: Result<CardRewrite?, AppError> = .success(nil)) {
        self.result = result
    }

    func respond(with result: Result<CardRewrite?, AppError>) { self.result = result }

    func suggestRewrite(for request: RewriteRequest) async throws -> CardRewrite {
        requests.append(request)
        if let rewrite = try result.get() { return rewrite }
        var card = request.card
        switch card.content {
        case .multipleChoice(let prompt, let options, let correct):
            card.content = .multipleChoice(prompt: "Better: " + prompt, options: options, correctOptionID: correct)
        case .freeText(let prompt, let reference, let notes):
            card.content = .freeText(prompt: "Better: " + prompt, referenceAnswer: reference, gradingNotes: notes)
        }
        return CardRewrite(card: card, rationale: "Clearer.", changesMeaning: false, model: "fake", promptVersion: 1)
    }
}

/// A grader that gives a scripted result and remembers what it was asked.
actor FakeGrader: AnswerGrader {
    static let defaultGrade = Grade(
        score: 0.8, feedback: "Good.", matchedPoints: ["idea"], missingPoints: ["detail"], model: "fake",
        promptVersion: 1)

    private var result: Result<Grade, AppError>
    private var keyProblem: GradingProblem?
    private(set) var requests: [GradingRequest] = []
    private(set) var verifiedKeys: [String] = []

    init(result: Result<Grade, AppError> = .success(FakeGrader.defaultGrade)) {
        self.result = result
    }

    func respond(with result: Result<Grade, AppError>) { self.result = result }
    func rejectKeys(because problem: GradingProblem?) { keyProblem = problem }

    func grade(_ request: GradingRequest) async throws -> Grade {
        requests.append(request)
        return try result.get()
    }

    func verifyKey(_ key: String) async throws {
        verifiedKeys.append(key)
        if let keyProblem { throw AppError.grading(keyProblem) }
    }
}

/// Holds a call open until the test lets it go, to test what happens while something is in flight.
actor Gate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Releases everyone waiting, and anyone who arrives later.
    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }

    /// Returns once something is waiting at the gate.
    func untilWaiting() async {
        while waiters.isEmpty { await Task.yield() }
    }
}

/// A grader that does not answer until its gate is opened.
struct GatedGrader: AnswerGrader {
    let gate = Gate()
    func grade(_ request: GradingRequest) async throws -> Grade {
        await gate.wait()
        return FakeGrader.defaultGrade
    }

    func verifyKey(_ key: String) async throws {}
}

/// A review repository whose `record` does not finish until its gate is opened.
struct GatedReviewRepository: ReviewRepository {
    let store: InMemoryStore
    let gate = Gate()

    func record(_ event: ReviewEvent, state: MemoryState) async throws {
        await gate.wait()
        try await store.record(event, state: state)
    }

    func memoryStates() async throws -> [UUID: MemoryState] { try await store.memoryStates() }
    func events(deckID: UUID) async throws -> [ReviewEvent] { try await store.events(deckID: deckID) }
    func resetSchedule(cardID: UUID) async throws { try await store.resetSchedule(cardID: cardID) }
    func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws {
        try await store.restore(events: events, states: states)
    }
}

@MainActor
struct Harness {
    let clock = TestClock()
    let store: InMemoryStore
    let changes = ChangeTracker()

    init(decks: [Deck] = [], cards: [Card] = []) {
        store = InMemoryStore(decks: decks, cards: cards)
    }

    func deck(_ title: String = "Deck", tags: [String] = [], outcomes: [String] = [], status: DeckStatus = .active)
        -> Deck
    {
        Deck(
            title: title, tags: tags, outcomes: outcomes.map { LearningOutcome(text: $0) }, status: status,
            createdAt: clock.now)
    }

    func mcCard(deckID: UUID, prompt: String = "Q?", outcomeIDs: [UUID] = []) -> Card {
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        return Card(
            deckID: deckID,
            content: .multipleChoice(prompt: prompt, options: options, correctOptionID: options[0].id),
            outcomeIDs: outcomeIDs, createdAt: clock.now)
    }

    let grader = FakeGrader()
    let improver = FakeImprover()
    let generator = FakeGenerator()
    let curriculumChecker = FakeCurriculumChecker()
    /// Suggestion drafts in a folder of their own, removed by the system with the rest of the temporary files.
    let drafts = SuggestionDrafts(
        directory: FileManager.default.temporaryDirectory.appending(path: "cards-drafts-\(UUID().uuidString)"))
    /// The latest curriculum check, in a folder of its own.
    let curriculumChecks = CurriculumChecks(
        directory: FileManager.default.temporaryDirectory.appending(path: "cards-curriculum-\(UUID().uuidString)"))
    let keys = InMemoryKeyStore()
    /// Settings storage that starts empty and is not shared with other tests or the real app.
    static func freshDefaults() -> UserDefaults {
        let name = "cards-feature-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The choices every environment from this harness keeps, apart from other tests and the real app.
    let preferences = Harness.freshDefaults()
    var gradingSettings: GradingSettings { GradingSettings(defaults: preferences) }
    var ambientSettings: AmbientSettings { AmbientSettings(defaults: preferences) }
    var studySettings: StudySettings { StudySettings(defaults: preferences) }
    var dismissals: Dismissals { Dismissals(defaults: preferences) }

    func ambient(reviews: (any ReviewRepository)? = nil, notifier: (any AmbientNotifier)? = nil) -> AmbientViewModel {
        AmbientViewModel(environment: environment(reviews: reviews, ambientNotifier: notifier), changes: changes)
    }

    func modes(ambient: AmbientViewModel, defaults: UserDefaults = Harness.freshDefaults()) -> ModeController {
        ModeController(ambient: ambient, defaults: defaults)
    }

    func environment(
        reviews: (any ReviewRepository)? = nil, grader: (any AnswerGrader)? = nil,
        improver: (any CardImprover)? = nil, snapshots: BackupSnapshots? = nil,
        ambientNotifier: (any AmbientNotifier)? = nil
    ) -> AppEnvironment {
        AppEnvironment(
            decks: store, cards: store, reviews: reviews ?? store, grader: grader ?? self.grader,
            improver: improver ?? self.improver, generator: generator, curriculumChecker: curriculumChecker,
            apiKeys: keys, preferences: preferences, drafts: drafts, curriculumChecks: curriculumChecks, clock: clock,
            snapshots: snapshots, ambientNotifier: ambientNotifier)
    }

    func freeTextCard(
        deckID: UUID, prompt: String = "Define it.", reference: String = "The definition.", notes: String? = nil,
        outcomeIDs: [UUID] = []
    ) -> Card {
        Card(
            deckID: deckID, content: .freeText(prompt: prompt, referenceAnswer: reference, gradingNotes: notes),
            outcomeIDs: outcomeIDs, createdAt: clock.now)
    }

    func library() -> DeckLibraryViewModel {
        DeckLibraryViewModel(decks: store, changes: changes, clock: clock)
    }
}

extension Harness {
    /// Records one review of `card`, `daysAgo` days before now, with the rating that outcome earns.
    func recordReview(_ card: Card, _ outcome: ReviewOutcome, daysAgo: Double) async throws {
        let reviewedAt = clock.now.addingTimeInterval(-daysAgo * 86_400)
        let rating = outcome.rating(responseTime: 8)
        let event = ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: reviewedAt, mode: .session, outcome: outcome,
            rating: rating, responseTime: 8, selectedOptionID: nil)
        let state = MemoryState(
            stability: 1, difficulty: 5, lastReviewedAt: reviewedAt, dueAt: reviewedAt.addingTimeInterval(86_400))
        try await store.record(event, state: state)
    }

    /// A deck with one card that has been answered wrongly five times in a row, so it needs attention.
    func deckWithProblemCard(_ title: String = "Hard") async throws -> (deck: Deck, card: Card) {
        let deck = self.deck(title)
        var card = mcCard(deckID: deck.id, prompt: "Hard one?")
        card.createdAt = clock.now.addingTimeInterval(-30 * 86_400)
        card.updatedAt = card.createdAt
        try await store.save(deck)
        try await store.save(card)
        for daysAgo in [5.0, 4, 3, 2, 1] { try await recordReview(card, .incorrect, daysAgo: daysAgo) }
        return (deck, card)
    }
}
