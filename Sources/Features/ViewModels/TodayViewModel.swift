public import Domain
public import Foundation
public import Observation
public import Scheduling

/// The overview shown when no deck is open: what is ready to study across every active deck, the study streak, and
/// the exams coming up.
@MainActor
@Observable
public final class TodayViewModel: ErrorReporting {
    public struct DeckLine: Identifiable, Equatable {
        public let deck: Deck
        /// What a session of this deck alone would start with.
        public let ready: StudyQueue.Ready
        public var id: UUID { deck.id }
    }

    public struct Exam: Identifiable, Equatable {
        public let deck: Deck
        /// Whole days to go: 0 on the day.
        public let daysLeft: Int
        public var id: UUID { deck.id }
    }

    /// The day the overview is for.
    public private(set) var date = Date.distantPast
    /// What a session of every active deck would start with.
    public private(set) var ready = StudyQueue.Ready(due: 0, new: 0)
    /// The decks with cards ready, the most first.
    public private(set) var decksWithCards: [DeckLine] = []
    /// What a session of each active deck would start with, by deck id, for the sidebar.
    public private(set) var readyByDeck: [UUID: StudyQueue.Ready] = [:]
    /// Exams still to come, the soonest first.
    public private(set) var exams: [Exam] = []
    /// Consecutive days with a review in any deck.
    public private(set) var streak = 0
    public private(set) var hasActiveDecks = false
    public private(set) var hasLoaded = false
    public var errorMessage: String?

    private let decks: any DeckRepository
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let settings: StudySettings
    private let clock: any AppClock

    public init(environment: AppEnvironment) {
        decks = environment.decks
        cards = environment.cards
        reviews = environment.reviews
        settings = environment.studySettings
        clock = environment.clock
    }

    public func load() async {
        await attempt {
            let now = clock.now
            date = now
            let active = try await decks.decks().filter { $0.status == .active }
            let states = try await reviews.memoryStates()
            var allCards: [Card] = []
            var events: [ReviewEvent] = []
            var lines: [DeckLine] = []
            for deck in active {
                let deckCards = try await cards.cards(deckID: deck.id)
                allCards += deckCards
                events += try await reviews.events(deckID: deck.id)
                lines.append(DeckLine(deck: deck, ready: ready(of: deckCards, in: [deck], states: states, at: now)))
            }
            ready = ready(of: allCards, in: active, states: states, at: now)
            readyByDeck = Dictionary(uniqueKeysWithValues: lines.map { ($0.deck.id, $0.ready) })
            decksWithCards = lines.filter { $0.ready.total > 0 }.sorted { $0.ready.total > $1.ready.total }
            exams = active.compactMap { deck in
                deck.daysUntilExam(now: now).flatMap { $0 >= 0 ? Exam(deck: deck, daysLeft: $0) : nil }
            }
            .sorted { $0.daysLeft < $1.daysLeft }
            streak = DeckActivity.evaluate(cards: [], states: [:], events: events, now: now).streak
            hasActiveDecks = !active.isEmpty
            hasLoaded = true
        }
    }

    private func ready(of cards: [Card], in decks: [Deck], states: [UUID: MemoryState], at now: Date)
        -> StudyQueue.Ready
    {
        let newCardLimit = StudyQueue.newCardLimit(
            settings.newCardLimit, decks: decks, cards: cards, states: states, at: now)
        return StudyQueue.ready(cards: cards, states: states, at: now, newCardLimit: newCardLimit)
    }
}
