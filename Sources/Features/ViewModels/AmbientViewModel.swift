public import Domain
public import Foundation
public import Observation
public import Scheduling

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

    public internal(set) var phase = Phase.idle
    /// When the next card is due to appear, and why then. Nil while ambient mode is off.
    public internal(set) var nextCard: NextAmbientCard?
    public var nextCardAt: Date? { nextCard?.time }
    public var errorMessage: String?
    /// The decks the user can limit ambient mode to.
    public private(set) var availableDecks: [Deck] = []
    public let changes: ChangeTracker

    public var config: AmbientConfig {
        didSet {
            settings.config = config
            if isRunning { startSchedule() }
        }
    }

    let decks: any DeckRepository
    let cards: any CardRepository
    let reviews: any ReviewRepository
    let clock: any AppClock
    let settings: AmbientSettings
    let notifier: (any AmbientNotifier)?
    let fsrs = FSRS()

    private var schedule: Task<Void, Never>?
    /// Whether ambient mode is on, so a change of setting plans the cards again only then.
    private(set) var isRunning = false
    private var lastShown: Date?
    var shownAt = Date.distantPast
    /// The notification whose card is open, until it is answered or closed.
    var openedNotificationID: String?
    var states: [UUID: MemoryState] = [:]
    var examDates: [UUID: Date] = [:]
    /// Cards already shown since every card in scope last had a turn, so a card the user ignores is not repeated.
    private var alreadyShown: Set<UUID> = []

    public init(environment: AppEnvironment, changes: ChangeTracker) {
        decks = environment.decks
        cards = environment.cards
        reviews = environment.reviews
        clock = environment.clock
        self.changes = changes
        settings = environment.ambientSettings
        notifier = environment.ambientNotifier
        config = settings.config
    }

    public func loadChoices() async {
        await attempt { availableDecks = try await decks.decks().filter { $0.status == .active } }
    }

    public var isPaused: Bool { config.pausedUntil.map { $0 > clock.now } ?? false }

    /// False once the user has said no to notifications, which ambient cards need on the iPad and iPhone.
    public internal(set) var notificationsAllowed = true
    /// A tapped notification's card has been deleted since. The screen says so, and calls `acknowledgeGoneCard`.
    public internal(set) var cardIsGone = false

    public func acknowledgeGoneCard() {
        cardIsGone = false
    }

    // MARK: Schedule

    /// Starts showing cards on schedule, or stops. Starting again restarts the interval. On the Mac it hides any card
    /// on screen; on the iPad and iPhone, the only card on screen is one a notification opened, which stays to be
    /// answered: this is called whenever the app becomes active, which tapping the notification makes it.
    public func setRunning(_ running: Bool) {
        schedule?.cancel()
        schedule = nil
        nextCard = nil
        isRunning = running
        if notifier != nil {
            schedule = Task { await planNotifications(isOn: running) }
            return
        }
        phase = .idle
        guard running else { return }
        lastShown = clock.now
        startSchedule()
    }

    /// Plans the next card again, for example after a setting changed. The interval carries on from the last card.
    private func startSchedule() {
        schedule?.cancel()
        schedule = Task { notifier == nil ? await run() : await planNotifications(isOn: true) }
    }

    public func pause(hours: Int) {
        config.pausedUntil = clock.now.addingTimeInterval(TimeInterval(hours * 3600))
    }

    public func resume() {
        config.pausedUntil = nil
    }

    /// Waits for each card's time on the system clock, which keeps counting while the Mac sleeps. The time is worked
    /// out again after every wait, so a card that fell due while asleep is shown only if it is still allowed.
    private func run() async {
        while !Task.isCancelled {
            let next = plannedCard()
            nextCard = next
            try? await Task.sleep(for: .seconds(max(0, next.time.timeIntervalSince(clock.now))))
            if !Task.isCancelled, plannedCard().time <= clock.now { await showNextCard() }
        }
    }

    private func plannedCard() -> NextAmbientCard {
        let now = clock.now
        return AmbientSchedule.nextCard(
            now: now, lastShown: lastShown, shownToday: settings.shownCount(on: now), config: config)
    }

    // MARK: Cards

    /// Shows the most worthwhile multiple-choice card, if there is one.
    func showNextCard() async {
        lastShown = clock.now
        await attempt {
            let candidates = try await ambientCards().map(\.card)
            var card = mostWorthwhile(of: candidates.filter { !alreadyShown.contains($0.id) })
            if card == nil {
                alreadyShown = []
                card = mostWorthwhile(of: candidates)
            }
            // Ambient mode may have been turned off while the cards were loading.
            guard let card, !Task.isCancelled else { return }
            alreadyShown.insert(card.id)
            settings.recordShown(on: clock.now)
            shownAt = clock.now
            errorMessage = nil
            phase = .asking(Question(card: card))
        }
    }

    /// The multiple-choice cards ambient mode can ask, with their decks' titles, leaving out those the user left out.
    /// Also brings the cards' schedules and exam dates up to date.
    func ambientCards() async throws -> [(card: Card, deckTitle: String)] {
        var candidates: [(card: Card, deckTitle: String)] = []
        for deck in try await decks.decks() where deck.status == .active && config.scope.includes(deck) {
            examDates[deck.id] = deck.examDate
            candidates += try await cards.cards(deckID: deck.id)
                .filter { $0.content.kind == .multipleChoice && $0.showsInAmbient }
                .map { (card: $0, deckTitle: deck.title) }
        }
        states = try await reviews.memoryStates()
        return candidates
    }

    private func mostWorthwhile(of cards: [Card]) -> Card? {
        StudyQueue.build(cards: cards, states: states, at: clock.now, limit: 1, newCardLimit: 1, fsrs: fsrs).first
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
        openedNotificationID = nil
    }

    /// Hides the card without an answer. It goes to the back, as if it had been answered; put off often, it suggests
    /// leaving it out of ambient mode (`suggestsLeavingOut`).
    public func later() {
        if case .asking(let question) = phase { settings.recordPutOff(question.card.id) }
        phase = .idle
    }

    /// The card on screen has been put off often enough to suggest leaving it out of ambient mode.
    public var suggestsLeavingOut: Bool {
        guard case .asking(let question) = phase else { return false }
        return settings.suggestsLeavingOut(question.card.id)
    }

    /// Leaves the card on screen out of ambient mode on every device, and hides it. Not a review. It can be put back
    /// in the card editor.
    public func leaveOutOfAmbient() async {
        guard case .asking(let question) = phase else { return }
        var card = question.card
        card.showsInAmbient = false
        card.updatedAt = clock.now
        guard await mutate({ try await cards.save(card) }) else { return }
        settings.clearPutOffs(card.id)
        // On the iPad and iPhone, takes its notification away and plans the others without it.
        await finishNotification()
        dismiss()
    }

    /// Shows the answer straight away, then saves the review. If saving fails the question is shown again.
    private func answer(_ question: Question, chosen: UUID?, outcome: ReviewOutcome) async {
        errorMessage = nil
        let now = clock.now
        let seconds = now.timeIntervalSince(shownAt)
        let rating = outcome.rating(responseTime: seconds, mode: .ambient)
        let state = fsrs.review(
            states[question.card.id], rating: rating, at: now, examDate: examDates[question.card.deckID])
        let event = ReviewEvent(
            cardID: question.card.id, deckID: question.card.deckID, reviewedAt: now, mode: .ambient, outcome: outcome,
            rating: rating, responseTime: seconds, selectedOptionID: chosen)
        let revealed = Phase.revealed(question, chosen: chosen, outcome: outcome)
        phase = revealed
        let saved = await mutate { try await reviews.record(event, state: state) }
        if !saved, phase == revealed { phase = .asking(question) }
        if saved {
            settings.clearPutOffs(question.card.id)
            await finishNotification()
        }
    }
}
