import Domain
import Testing

@testable import Features

/// A harness holding one active deck with `cardCount` multiple-choice cards.
@MainActor
func harnessWithCards(_ cardCount: Int = 1) async throws -> (harness: Harness, deck: Deck) {
    let harness = Harness()
    let deck = harness.deck("Deck")
    try await harness.store.save(deck)
    for index in 0..<cardCount {
        var card = harness.mcCard(deckID: deck.id, prompt: "Q\(index)")
        card.createdAt = harness.clock.now.addingTimeInterval(Double(index))
        try await harness.store.save(card)
    }
    return (harness, deck)
}

@MainActor
func session(_ harness: Harness) -> StudySessionViewModel {
    StudySessionViewModel(environment: harness.environment())
}

@MainActor
func currentQuestion(_ model: StudySessionViewModel) -> Question? {
    if case .asking(let question) = model.phase { question } else { nil }
}

func correctOption(_ question: Question) throws -> ChoiceOption {
    try #require(question.options.first { $0.id == question.correctOptionID })
}

func wrongOption(_ question: Question) throws -> ChoiceOption {
    try #require(question.options.first { $0.id != question.correctOptionID })
}
