import Domain
import Testing

@testable import Features

@MainActor
@Suite("Practice")
struct PracticeSessionTests {
    @Test("practice goes through every card, due or not, and leaves out suspended ones")
    func everyCard() async throws {
        let (harness, deck) = try await harnessWithCards(3)
        let cards = try await harness.store.cards(deckID: deck.id)
        try await harness.recordReview(cards[0], .correct, daysAgo: 0)
        var suspended = cards[1]
        suspended.suspended = true
        try await harness.store.save(suspended)

        let model = session(harness)
        model.isPractice = true
        await model.start()
        #expect(model.totalCards == 2)
    }

    @Test("answers in practice change no schedule or history, and a wrong answer comes back once")
    func savesNothing() async throws {
        let (harness, deck) = try await harnessWithCards(1)
        let model = session(harness)
        model.isPractice = true
        await model.start()

        await model.choose(try wrongOption(try #require(currentQuestion(model))))
        model.next()
        await model.choose(try correctOption(try #require(currentQuestion(model))))
        model.next()

        #expect(model.phase == .finished)
        #expect(model.results.incorrect == 1 && model.results.correct == 1)
        #expect(model.nextDue == nil)
        #expect(try await harness.store.events(deckID: deck.id).isEmpty)
        #expect(try await harness.store.memoryStates().isEmpty)
    }
}
