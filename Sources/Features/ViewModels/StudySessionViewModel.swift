public import Domain
public import Foundation
public import Observation
import Scheduling

/// A multiple-choice card as shown to the user, with its options in a fresh random order.
public struct Question: Equatable, Sendable {
    public let card: Card
    public let options: [ChoiceOption]
    public let correctOptionID: UUID

    public var prompt: String { card.content.prompt }

    /// Nil unless `card` is multiple choice.
    init?(card: Card) {
        guard case .multipleChoice(_, let options, let correctOptionID) = card.content else { return nil }
        self.card = card
        self.options = options.shuffled()
        self.correctOptionID = correctOptionID
    }
}

@MainActor
@Observable
public final class StudySessionViewModel: ErrorReporting {
    public enum Scope: Hashable, Sendable {
        case allDecks
        case deck(UUID)
        case tag(String)
    }

    public enum Phase: Equatable {
        case setup
        case asking(Question)
        /// The answer is shown. `chosen` is nil when the user chose "I don't know".
        case revealed(Question, chosen: UUID?, outcome: ReviewOutcome)
        case finished
    }

    public struct Results: Equatable {
        public var correct = 0
        public var incorrect = 0
        public var dontKnow = 0
        public var total: Int { correct + incorrect + dontKnow }
    }

    public private(set) var phase = Phase.setup
    public private(set) var results = Results()
    /// When the next card in this session's scope falls due, once the session is over.
    public private(set) var nextDue: Date?
    /// The decks and tags the user can choose to study.
    public private(set) var availableDecks: [Deck] = []
    public var scope = Scope.allDecks
    public var sessionSize = 20
    public var newCardLimit = 10
    public var errorMessage: String?

    /// How many answers have been given, and how many cards this session will need, retries included.
    public private(set) var answered = 0
    public private(set) var totalCards = 0

    private let decks: any DeckRepository
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let clock: any AppClock
    private let fsrs = FSRS()

    private var queue: [Card] = []
    private var states: [UUID: MemoryState] = [:]
    private var cardIDsInScope: Set<UUID> = []
    private var retried: Set<UUID> = []
    private var shownAt = Date.distantPast

    public init(environment: AppEnvironment) {
        decks = environment.decks
        cards = environment.cards
        reviews = environment.reviews
        clock = environment.clock
    }

    public var availableTags: [String] { Set(availableDecks.flatMap(\.tags)).sorted() }

    public func loadChoices() async {
        await attempt { availableDecks = try await activeDecks() }
    }

    /// Builds the queue for the chosen scope and shows the first card.
    public func start() async {
        await attempt {
            let studyable = try await studyableCards()
            states = try await reviews.memoryStates()
            cardIDsInScope = Set(studyable.map(\.id))
            queue = StudyQueue.build(
                cards: studyable, states: states, at: clock.now, limit: sessionSize, newCardLimit: newCardLimit,
                fsrs: fsrs)
            results = Results()
            retried = []
            answered = 0
            totalCards = queue.count
            showNextCard()
        }
    }

    public func choose(_ option: ChoiceOption) async {
        guard case .asking(let question) = phase else { return }
        let outcome: ReviewOutcome = option.id == question.correctOptionID ? .correct : .incorrect
        await submit(question, chosen: option.id, outcome: outcome)
    }

    public func dontKnow() async {
        guard case .asking(let question) = phase else { return }
        await submit(question, chosen: nil, outcome: .dontKnow)
    }

    public func next() {
        guard case .revealed = phase else { return }
        showNextCard()
    }

    public func finish() {
        let now = clock.now
        nextDue = states.filter { cardIDsInScope.contains($0.key) }.values.map(\.dueAt).filter { $0 > now }.min()
        phase = .finished
    }

    public func restart() {
        phase = .setup
    }

    // MARK: Helpers

    private func activeDecks() async throws -> [Deck] {
        try await decks.decks().filter { $0.status == .active }
    }

    /// Multiple-choice cards in the chosen decks. Free-text cards join in once they can be graded.
    private func studyableCards() async throws -> [Card] {
        let inScope = try await activeDecks().filter { deck in
            switch scope {
            case .allDecks: true
            case .deck(let id): deck.id == id
            case .tag(let tag): deck.tags.contains(tag)
            }
        }
        var result: [Card] = []
        for deck in inScope { result += try await cards.cards(deckID: deck.id) }
        return result.filter { $0.content.kind == .multipleChoice }
    }

    private func showNextCard() {
        while !queue.isEmpty {
            if let question = Question(card: queue.removeFirst()) {
                phase = .asking(question)
                shownAt = clock.now
                return
            }
        }
        finish()
    }

    /// Shows the answer straight away, then saves the review. If saving fails the question is shown again.
    private func submit(_ question: Question, chosen: UUID?, outcome: ReviewOutcome) async {
        let card = question.card
        let now = clock.now
        let rating = outcome.rating(responseTime: now.timeIntervalSince(shownAt))
        let newState = fsrs.review(states[card.id], rating: rating, at: now)
        let event = ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: now, mode: .session, outcome: outcome, rating: rating,
            responseTime: now.timeIntervalSince(shownAt), selectedOptionID: chosen)

        phase = .revealed(question, chosen: chosen, outcome: outcome)
        guard await attempt({ try await reviews.record(event, state: newState) }) else {
            phase = .asking(question)
            return
        }

        states[card.id] = newState
        answered += 1
        switch outcome {
        case .correct: results.correct += 1
        case .incorrect: results.incorrect += 1
        case .dontKnow: results.dontKnow += 1
        }
        if rating == .again, retried.insert(card.id).inserted {
            queue.append(card)
            totalCards += 1
        }
    }
}
