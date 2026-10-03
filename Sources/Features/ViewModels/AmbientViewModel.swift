public import Domain
public import Foundation
public import Observation
import Scheduling

/// Ambient mode: every so often a multiple-choice card appears, and a quick answer updates its schedule.
@MainActor
@Observable
public final class AmbientViewModel: ViewModel {
    public enum Phase: Equatable {
        case idle
        case asking(Question)
        /// The answer is shown. `chosen` is nil when the user chose "I don't know".
        case revealed(Question, chosen: UUID?, outcome: ReviewOutcome)
    }

    public private(set) var phase = Phase.idle
    /// When the next card is due to appear. Nil while ambient mode is off.
    public private(set) var nextCardAt: Date?
    public var errorMessage: String?
    /// The decks the user can limit ambient mode to.
    public private(set) var availableDecks: [Deck] = []
    public let changes: ChangeTracker

    public var config: AmbientConfig {
        didSet {
            settings.config = config
            if schedule != nil { setRunning(true) }
        }
    }

    private let decks: any DeckRepository
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let clock: any AppClock
    private let settings: AmbientSettings
    private let fsrs = FSRS()

    private var schedule: Task<Void, Never>?
    private var lastShown: Date?
    private var shownAt = Date.distantPast
    private var states: [UUID: MemoryState] = [:]
    /// Cards already shown since every card in scope last had a turn, so a card the user ignores is not repeated.
    private var alreadyShown: Set<UUID> = []

    public init(environment: AppEnvironment, changes: ChangeTracker, settings: AmbientSettings = AmbientSettings()) {
        decks = environment.decks
        cards = environment.cards
        reviews = environment.reviews
        clock = environment.clock
        self.changes = changes
        self.settings = settings
        config = settings.config
    }

    public func loadChoices() async {
        await attempt { availableDecks = try await decks.decks().filter { $0.status == .active } }
    }

    public var isPaused: Bool { config.pausedUntil.map { $0 > clock.now } ?? false }

    // MARK: Schedule

    /// Starts showing cards on schedule, or stops and hides any card on screen. Starting again restarts the interval.
    public func setRunning(_ running: Bool) {
        schedule?.cancel()
        schedule = nil
        phase = .idle
        nextCardAt = nil
        guard running else { return }
        lastShown = clock.now
        schedule = Task { await run() }
    }

    public func pause(hours: Int) {
        config.pausedUntil = clock.now.addingTimeInterval(TimeInterval(hours * 3600))
    }

    public func resume() {
        config.pausedUntil = nil
    }

    /// Waits for each card's time on the system clock, which keeps counting while the Mac sleeps, so after a wake
    /// the next card is shown straight away if it has become due.
    private func run() async {
        while !Task.isCancelled {
            let next = AmbientSchedule.nextCardTime(
                now: clock.now, lastShown: lastShown, shownToday: settings.shownCount(on: clock.now), config: config)
            nextCardAt = next
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSince(clock.now))))
            if Task.isCancelled { return }
            await showNextCard()
        }
    }

    // MARK: Cards

    /// Shows the most worthwhile multiple-choice card, if there is one.
    func showNextCard() async {
        lastShown = clock.now
        await attempt {
            var candidates: [Card] = []
            for deck in try await decks.decks() where deck.status == .active && config.scope.includes(deck) {
                candidates += try await cards.cards(deckID: deck.id).filter { $0.content.kind == .multipleChoice }
            }
            states = try await reviews.memoryStates()
            let unseen = candidates.filter { !alreadyShown.contains($0.id) }
            guard
                let card = StudyQueue.build(
                    cards: unseen, states: states, at: clock.now, limit: 1, newCardLimit: 1, fsrs: fsrs
                ).first
            else {
                alreadyShown = []
                return
            }
            alreadyShown.insert(card.id)
            settings.recordShown(on: clock.now)
            shownAt = clock.now
            phase = .asking(Question(card: card))
        }
    }

    public func choose(_ option: ChoiceOption) async {
        guard case .asking(let question) = phase, let correctOptionID = question.correctOptionID else { return }
        await answer(question, chosen: option.id, outcome: option.id == correctOptionID ? .correct : .incorrect)
    }

    public func dontKnow() async {
        guard case .asking(let question) = phase else { return }
        await answer(question, chosen: nil, outcome: .dontKnow)
    }

    public func dismiss() {
        phase = .idle
    }

    /// Shows the answer straight away, then saves the review. If saving fails the question is shown again.
    private func answer(_ question: Question, chosen: UUID?, outcome: ReviewOutcome) async {
        let now = clock.now
        let seconds = now.timeIntervalSince(shownAt)
        let rating = outcome.rating(responseTime: seconds, mode: .ambient)
        let state = fsrs.review(states[question.card.id], rating: rating, at: now)
        let event = ReviewEvent(
            cardID: question.card.id, deckID: question.card.deckID, reviewedAt: now, mode: .ambient, outcome: outcome,
            rating: rating, responseTime: seconds, selectedOptionID: chosen)
        let revealed = Phase.revealed(question, chosen: chosen, outcome: outcome)
        phase = revealed
        let saved = await mutate { try await reviews.record(event, state: state) }
        if !saved, phase == revealed { phase = .asking(question) }
    }
}
