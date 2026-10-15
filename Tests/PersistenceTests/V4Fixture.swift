import Domain
import Foundation

/// The library in `Fixtures/library-v4.store`, `library-v5.store` and `library-v6.store`: databases written while
/// the schema was at version 4 (before iCloud sync), 5 and 6, with every kind of record in them. Migration tests open
/// them and expect exactly this; every card is shown in ambient mode, as cards from before version 7 are.
enum V4Fixture {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let outcome = LearningOutcome(id: id(1), text: "Find a mean")
    static let deck = Deck(
        id: id(2), title: "Statistics", tags: ["maths"], outcomes: [outcome], examDate: now.addingTimeInterval(864_000),
        createdAt: now)
    static let options = [ChoiceOption(id: id(3), text: "3"), ChoiceOption(id: id(4), text: "4")]
    static let choiceCard = Card(
        id: id(5), deckID: deck.id,
        content: .multipleChoice(prompt: "Mean of 2 and 4?", options: options, correctOptionID: options[0].id),
        explanation: "Add, then halve.", outcomeIDs: [outcome.id],
        source: CardSource(document: "Lecture 3", pages: 2...3), createdAt: now)
    static let writtenCard = Card(
        id: id(6), deckID: deck.id,
        content: .freeText(prompt: "Define the mean.", referenceAnswer: "Sum over count.", gradingNotes: nil),
        createdAt: now.addingTimeInterval(1))
    static let choiceReview = ReviewEvent(
        id: id(7), cardID: choiceCard.id, deckID: deck.id, reviewedAt: now.addingTimeInterval(60), mode: .session,
        outcome: .correct, rating: .good, responseTime: 4, selectedOptionID: options[0].id)
    static let writtenReview = ReviewEvent(
        id: id(8), cardID: writtenCard.id, deckID: deck.id, reviewedAt: now.addingTimeInterval(120), mode: .ambient,
        outcome: .incorrect, rating: .again, responseTime: 30, selectedOptionID: nil,
        freeText: FreeTextAnswer(text: "The total divided by how many.", grade: nil))
    static let choiceState = MemoryState(
        stability: 3, difficulty: 5, lastReviewedAt: choiceReview.reviewedAt, dueAt: now.addingTimeInterval(259_200))
    static let writtenState = MemoryState(
        stability: 1, difficulty: 7, lastReviewedAt: writtenReview.reviewedAt, dueAt: now.addingTimeInterval(86_400))

    static func write(into store: some DeckRepository & CardRepository & ReviewRepository) async throws {
        try await store.save(deck)
        try await store.save(choiceCard)
        try await store.save(writtenCard)
        try await store.record(choiceReview, state: choiceState)
        try await store.record(writtenReview, state: writtenState)
    }

    /// A fixed id, so the fixture reads the same every time: 00000000-0000-0000-0000-00000000000n.
    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number)) ?? UUID()
    }
}
