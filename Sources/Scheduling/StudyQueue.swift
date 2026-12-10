public import Domain
public import Foundation

/// Chooses which cards to show in a study session.
public enum StudyQueue {
    /// What a session would start with: cards due now, and never-studied cards up to the new-card limit.
    public struct Ready: Equatable, Sendable {
        public let due: Int
        public let new: Int
        public var total: Int { due + new }

        public init(due: Int, new: Int) {
            self.due = due
            self.new = new
        }
    }

    /// Due cards, the ones most likely to be forgotten leading, and never-studied cards up to `newCardLimit`, taken
    /// from each deck in turn (see `newCardsInTurn`). The due cards come first unless `newCardsFirst`, which a study
    /// session asks for so that cards not yet seen are not held back by reviews. Suspended cards are never included.
    /// At most `limit` cards are returned.
    /// A card is due from the start of the day it falls due, so studying a little earlier than yesterday does
    /// not make cards wait an extra day.
    public static func build(
        cards: [Card], states: [UUID: MemoryState], at date: Date, limit: Int, newCardLimit: Int,
        newCardsFirst: Bool = false, fsrs: FSRS = FSRS(), calendar: Calendar = .current
    ) -> [Card] {
        let studyable = cards.filter { !$0.suspended }

        let due = studyable.compactMap { card in states[card.id].map { (card: card, state: $0) } }
            .filter { isDue($0.state, at: date, calendar: calendar) }
            .sorted { first, second in
                let firstRecall = fsrs.retrievability(of: first.state, at: date)
                let secondRecall = fsrs.retrievability(of: second.state, at: date)
                return firstRecall == secondRecall ? first.state.dueAt < second.state.dueAt : firstRecall < secondRecall
            }
            .map(\.card)

        let new = Array(newCardsInTurn(studyable.filter { states[$0.id] == nil }).prefix(newCardLimit))

        return Array((newCardsFirst ? new + due : due + new).prefix(limit))
    }

    /// New cards one from each deck in turn, then a second from each, and so on, so that several decks all get
    /// started rather than the oldest alone. Within a deck the oldest come first, as cards in a deck often build on
    /// each other; the decks take turns in the order of their oldest new cards.
    static func newCardsInTurn(_ cards: [Card]) -> [Card] {
        func isOlder(_ first: Card, _ second: Card) -> Bool {
            first.createdAt == second.createdAt
                ? first.id.uuidString < second.id.uuidString : first.createdAt < second.createdAt
        }
        let decks = Dictionary(grouping: cards, by: \.deckID).values
            .map { $0.sorted(by: isOlder) }
            .sorted { isOlder($0[0], $1[0]) }
        var inTurn: [Card] = []
        for turn in 0..<(decks.map(\.count).max() ?? 0) {
            for deck in decks where turn < deck.count { inTurn.append(deck[turn]) }
        }
        return inTurn
    }

    /// How many cards `build` would choose, before the session's size limit.
    public static func ready(
        cards: [Card], states: [UUID: MemoryState], at date: Date, newCardLimit: Int, calendar: Calendar = .current
    ) -> Ready {
        let studyable = cards.filter { !$0.suspended }
        let due = studyable.count { card in states[card.id].map { isDue($0, at: date, calendar: calendar) } ?? false }
        let new = studyable.count { states[$0.id] == nil }
        return Ready(due: due, new: min(new, newCardLimit))
    }

    /// The most new cards a session should start: the user's limit, or more when decks with an exam need them to
    /// stay on pace.
    public static func newCardLimit(
        _ limit: Int, decks: [Deck], cards: [Card], states: [UUID: MemoryState], at date: Date,
        calendar: Calendar = .current
    ) -> Int {
        max(limit, ExamPlan.newCardsNeeded(decks: decks, cards: cards, states: states, now: date, calendar: calendar))
    }

    private static func isDue(_ state: MemoryState, at date: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: state.dueAt) <= calendar.startOfDay(for: date)
    }
}
