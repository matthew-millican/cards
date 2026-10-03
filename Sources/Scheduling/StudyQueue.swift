public import Domain
public import Foundation

/// Chooses which cards to show in a study session.
public enum StudyQueue {
    /// Due cards first, the ones most likely to be forgotten leading, then never-studied cards up to
    /// `newCardLimit`, oldest first. Suspended cards are never included. At most `limit` cards are returned.
    public static func build(
        cards: [Card], states: [UUID: MemoryState], at date: Date, limit: Int, newCardLimit: Int,
        fsrs: FSRS = FSRS()
    ) -> [Card] {
        let studyable = cards.filter { !$0.suspended }

        let due = studyable.compactMap { card in states[card.id].map { (card: card, state: $0) } }
            .filter { $0.state.dueAt <= date }
            .sorted { first, second in
                let firstRecall = fsrs.retrievability(of: first.state, at: date)
                let secondRecall = fsrs.retrievability(of: second.state, at: date)
                return firstRecall == secondRecall ? first.state.dueAt < second.state.dueAt : firstRecall < secondRecall
            }
            .map(\.card)

        let new = studyable.filter { states[$0.id] == nil }.sorted { $0.createdAt < $1.createdAt }

        return Array((due + new.prefix(newCardLimit)).prefix(limit))
    }
}
